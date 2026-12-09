local _, ns = ...
local ammo = ns.ammo
local Data = ammo.Data
local Scan = {}
ammo.Scan = Scan

-- The refill engine: one merchant visit, one purchase. The window
-- opens, the stock is read, the best known projectile is bought to
-- fill the free slots, and the visit is announced. Nothing polls,
-- and nothing repeats while the window stays open.

local frame = nil

local function combat()
  return type(InCombatLockdown) == "function" and InCombatLockdown()
end

-- Guarded registration: event names only fire where the client knows
-- them, so an unknown name never errors at boot.
local function validEvent(event)
  if type(C_EventUtils) == "table" and type(C_EventUtils.IsEventValid) == "function" then
    local ok, valid = pcall(C_EventUtils.IsEventValid, event)
    if ok then
      return valid == true
    end
  end
  return true
end

-- The equipped ranged weapon's subtype ("Bows", "Guns",
-- "Crossbows"), or nil when unknown. Already-verified reads only;
-- anything unreadable falls through to owned stock.
function Scan.weaponSubtype()
  if type(GetInventoryItemID) ~= "function" then
    return nil
  end
  if type(C_Item) ~= "table" or type(C_Item.GetItemInfo) ~= "function" then
    return nil
  end
  local okID, weaponID = pcall(GetInventoryItemID, "player", Data.RANGED_SLOT)
  if not okID or type(weaponID) ~= "number" then
    return nil
  end
  local okInfo, _, _, _, _, _, _, subtype = pcall(C_Item.GetItemInfo, weaponID)
  if not okInfo or type(subtype) ~= "string" then
    return nil
  end
  return subtype
end

-- The family a weapon subtype takes, or nil when it takes neither.
-- Narrow on purpose: an unknown subtype is not a decision.
function Scan.familyForSubtype(subtype)
  if type(subtype) ~= "string" then
    return nil
  end
  if Data.ARROW_SUBTYPES[subtype] then
    return "arrows"
  end
  if Data.BULLET_SUBTYPES[subtype] then
    return "bullets"
  end
  return nil
end

-- Owned stock of one family, summed over its whole list so a lower
-- tier in the bags still counts as carrying that family.
function Scan.ownedFamily(family)
  if type(C_Item) ~= "table" or type(C_Item.GetItemCount) ~= "function" then
    return 0
  end
  local list = Data[family]
  if type(list) ~= "table" then
    return 0
  end
  local owned = 0
  for _, id in ipairs(list) do
    local ok, count = pcall(C_Item.GetItemCount, id)
    if ok and type(count) == "number" and count > 0 then
      owned = owned + count
    end
  end
  return owned
end

-- One vendor's spendable stock for a single list entry, or nil when
-- the entry is absent, sold out, unusable, or costs anything but
-- gold. Position-sensitive: price, stack size, availability, and
-- the extended-cost flags ride where Blizzard puts them.
local function usableEntry(index, id)
  local okInfo, _, _, price, stackCount, numAvailable, isPurchasable, _, extendedCost, currencyID =
    pcall(GetMerchantItemInfo, index)
  if not okInfo then
    return nil
  end
  if type(price) ~= "number" or price <= 0 then
    return nil
  end
  if type(stackCount) ~= "number" or stackCount <= 0 then
    return nil
  end
  if isPurchasable ~= true then
    return nil
  end
  if extendedCost then
    return nil
  end
  if currencyID ~= nil then
    return nil
  end
  if numAvailable == 0 then
    return nil
  end
  return { index = index, id = id, price = price, stackCount = stackCount, numAvailable = numAvailable }
end

-- One pass over the merchant's list: every wanted id with its
-- spendable entry, keyed by id.
function Scan.scanMerchant()
  local stock = {}
  if type(GetMerchantNumItems) ~= "function" then
    return stock
  end
  if type(GetMerchantItemID) ~= "function" or type(GetMerchantItemInfo) ~= "function" then
    return stock
  end
  local okNum, num = pcall(GetMerchantNumItems)
  if not okNum or type(num) ~= "number" or num <= 0 then
    return stock
  end
  for index = 1, num do
    local okID, id = pcall(GetMerchantItemID, index)
    if okID and type(id) == "number" and Data.WANTED[id] and stock[id] == nil then
      local entry = usableEntry(index, id)
      if entry then
        stock[id] = entry
      end
    end
  end
  return stock
end

-- The purchase: the best known id of the winning family. Weapon
-- match first, owned stock second, arrows when nothing decides.
-- Pure: the caller gathers stock, ownership, and the weapon hint.
function Scan.choose(stock, ownedArrows, ownedBullets, subtype)
  local best = {}
  for _, family in ipairs({ "arrows", "bullets" }) do
    local list = Data[family]
    if type(list) == "table" then
      for _, id in ipairs(list) do
        if stock[id] then
          best[family] = id
          break
        end
      end
    end
  end
  if best.arrows == nil and best.bullets == nil then
    return nil
  end
  local weaponFamily = Scan.familyForSubtype(subtype)
  if weaponFamily and best[weaponFamily] then
    return { id = best[weaponFamily], family = weaponFamily, entry = stock[best[weaponFamily]] }
  end
  if (ownedArrows or 0) > 0 and (ownedBullets or 0) <= 0 and best.arrows then
    return { id = best.arrows, family = "arrows", entry = stock[best.arrows] }
  end
  if (ownedBullets or 0) > 0 and (ownedArrows or 0) <= 0 and best.bullets then
    return { id = best.bullets, family = "bullets", entry = stock[best.bullets] }
  end
  if best.arrows then
    return { id = best.arrows, family = "arrows", entry = stock[best.arrows] }
  end
  return { id = best.bullets, family = "bullets", entry = stock[best.bullets] }
end

-- Free slots in quiver containers of one family only: quivers
-- for arrows, ammo pouches for bullets. The worn container of each
-- bag decides; a general bag or the backpack never counts, so the
-- purchase can never spill ammo into them. Unknown containers fail
-- closed: an unreadable bag contributes nothing.
function Scan.pouchSlots(family)
  local wantSubclass = nil
  if family == "arrows" then
    wantSubclass = Data.QUIVER_SUBCLASS
  elseif family == "bullets" then
    wantSubclass = Data.AMMOPOUCH_SUBCLASS
  end
  if wantSubclass == nil then
    return 0
  end
  if type(C_Container) ~= "table" then
    return 0
  end
  local freeFn = C_Container.GetContainerNumFreeSlots
  local toInvFn = C_Container.ContainerIDToInventoryID
  if type(freeFn) ~= "function" or type(toInvFn) ~= "function" then
    return 0
  end
  if type(GetInventoryItemID) ~= "function" then
    return 0
  end
  if type(C_Item) ~= "table" or type(C_Item.GetItemInfo) ~= "function" then
    return 0
  end
  if type(NUM_BAG_SLOTS) ~= "number" then
    return 0
  end
  local free = 0
  for bag = 1, NUM_BAG_SLOTS do
    local okInv, invSlot = pcall(toInvFn, bag)
    if okInv and type(invSlot) == "number" then
      local okItem, bagItem = pcall(GetInventoryItemID, "player", invSlot)
      if okItem and type(bagItem) == "number" then
        local okInfo, _, _, _, _, _, _, _, _, _, _, _, classID, subclassID = pcall(C_Item.GetItemInfo, bagItem)
        if okInfo and classID == Data.QUIVER_CLASS and subclassID == wantSubclass then
          local okFree, slots = pcall(freeFn, bag)
          if okFree and type(slots) == "number" and slots > 0 then
            free = free + slots
          end
        end
      end
    end
  end
  return free
end

local function funds()
  if type(GetMoney) ~= "function" then
    return nil
  end
  local ok, copper = pcall(GetMoney)
  if ok and type(copper) == "number" then
    return copper
  end
  return nil
end

-- Stacks to buy: every free slot filled, bounded by the purse
-- (past the gold floor) and by limited vendor stock. Pure.
function Scan.quantity(entry, freeSlots, money)
  if type(entry) ~= "table" then
    return 0
  end
  if type(freeSlots) ~= "number" or freeSlots < 1 then
    return 0
  end
  if type(money) ~= "number" then
    return 0
  end
  if type(entry.price) ~= "number" or type(entry.stackCount) ~= "number" then
    return 0
  end
  local unit = entry.price / entry.stackCount
  if unit <= 0 then
    return 0
  end
  local affordable = math.floor((money - Data.GOLD_FLOOR) / unit)
  local stacks = math.min(freeSlots, affordable)
  if type(entry.numAvailable) == "number" and entry.numAvailable >= 0 then
    stacks = math.min(stacks, entry.numAvailable)
  end
  if stacks < 1 then
    return 0
  end
  return stacks
end

-- One refill attempt. Manual (the slash line) reports why nothing
-- happened; the merchant event stays quiet unless gold moves.
function Scan.refresh(manual)
  local opts = ammo.opts()
  if not opts.enabled then
    if manual then
      ns.say("ammo module off")
    end
    return false
  end
  if not ammo.isHunter() then
    if manual then
      ns.say("ammo needs a hunter")
    end
    return false
  end
  if combat() then
    return false
  end
  local stock = Scan.scanMerchant()
  local pick = Scan.choose(stock, Scan.ownedFamily("arrows"), Scan.ownedFamily("bullets"), Scan.weaponSubtype())
  if pick == nil then
    if manual then
      ns.say("no arrows or bullets at this vendor")
    end
    return false
  end
  local free = Scan.pouchSlots(pick.family)
  local money = funds()
  if money == nil then
    return false
  end
  local stacks = Scan.quantity(pick.entry, free, money)
  if stacks < 1 then
    if manual then
      if free < 1 then
        ns.say("no quiver or ammo pouch space")
      else
        ns.say("keeping the last 1g")
      end
    end
    return false
  end
  if type(BuyMerchantItem) ~= "function" then
    return false
  end
  if stacks > 1 then
    pcall(BuyMerchantItem, pick.entry.index, stacks)
  else
    pcall(BuyMerchantItem, pick.entry.index)
  end
  local total = stacks * pick.entry.stackCount
  if pick.family == "arrows" then
    ns.say("bought " .. total .. " arrows")
  else
    ns.say("bought " .. total .. " bullets")
  end
  return true
end

function Scan.setEnabled(on)
  if frame == nil then
    return
  end
  if on then
    if validEvent("MERCHANT_SHOW") then
      frame:RegisterEvent("MERCHANT_SHOW")
    end
  else
    if validEvent("MERCHANT_SHOW") then
      frame:UnregisterEvent("MERCHANT_SHOW")
    end
  end
end

local function onEvent(_, event)
  if event == "MERCHANT_SHOW" then
    Scan.refresh(false)
  end
end

function Scan.init()
  if frame ~= nil then
    return
  end
  if type(CreateFrame) ~= "function" then
    return
  end
  frame = CreateFrame("Frame")
  Scan.frame = frame
  frame:SetScript("OnEvent", onEvent)
  Scan.setEnabled(ammo.opts().enabled)
end
