local _, ns = ...
local ammo = ns.ammo
local Data = ammo.Data
local Scan = {}
ammo.Scan = Scan

-- The refill engine: one merchant visit, one order. The window
-- opens, the stock is read, the best known projectile is bought to
-- fill the free capacity (whole stacks while they fit, a partial
-- stack for the remainder), and the visit is announced. Nothing
-- polls, and nothing repeats while the window stays open.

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

-- The merchant info reader: the namespaced table form first (the
-- only read Forever's own merchant frame uses), the bare positional
-- form where a client lacks the namespace. True when at least one
-- form answers, so a client with either one scans. The row reads
-- themselves live in the core inventory service, shared with the
-- crafting vendor memory (Principles #11).
local function infoReadable()
  if type(C_MerchantFrame) == "table" and type(C_MerchantFrame.GetItemInfo) == "function" then
    return true
  end
  return type(GetMerchantItemInfo) == "function"
end

-- The merchant globals the scan stands on, each named when it is
-- not a function. The info counts when either form answers; a
-- missing entry degrades the scan instead of erroring, and naming
-- it tells a broken client from an empty vendor.
function Scan.missingMerchantAPI()
  local missing = {}
  if type(GetMerchantNumItems) ~= "function" then
    missing[#missing + 1] = "GetMerchantNumItems"
  end
  if type(GetMerchantItemID) ~= "function" then
    missing[#missing + 1] = "GetMerchantItemID"
  end
  if not infoReadable() then
    missing[#missing + 1] = "GetMerchantItemInfo"
  end
  return missing
end

-- The survey: one line per merchant index naming what the scan
-- sees (id, wanted family, and the raw usability fields), so a "no
-- arrows or bullets" report names the failing gate instead of
-- guessing. Unlisted ids still show: a wanted-looking id reading
-- unlisted means the game runs a list without it. Ids read without
-- their info still list (info unreadable), so a client missing one
-- global still shows the stock. Pure readout, never buys.
function Scan.survey()
  local lines = {}
  if type(GetMerchantNumItems) ~= "function" then
    return lines
  end
  if type(GetMerchantItemID) ~= "function" then
    return lines
  end
  local okNum, num = pcall(GetMerchantNumItems)
  if not okNum or type(num) ~= "number" or num <= 0 then
    return lines
  end
  for index = 1, num do
    local okID, id = pcall(GetMerchantItemID, index)
    if not okID or type(id) ~= "number" then
      lines[#lines + 1] = index .. ": unreadable id"
    else
      local family = Data.WANTED[id]
      if not family then
        lines[#lines + 1] = index .. ": id " .. id .. " unlisted"
      else
        local info = ns.inventory.MerchantInfo(index)
        if type(info) ~= "table" then
          lines[#lines + 1] = index .. ": id " .. id .. " " .. family .. " unreadable info"
        else
          lines[#lines + 1] = index
            .. ": id "
            .. id
            .. " "
            .. family
            .. " price "
            .. tostring(info.price)
            .. " stack "
            .. tostring(info.stackCount)
            .. " avail "
            .. tostring(info.numAvailable)
            .. " buyable "
            .. tostring(info.isPurchasable)
            .. " ext "
            .. tostring(info.extendedCost)
            .. " cur "
            .. tostring(info.currencyID)
        end
      end
    end
  end
  return lines
end

-- One pass over the merchant's list: every wanted id with its
-- spendable entry, keyed by id.
function Scan.scanMerchant()
  local stock = {}
  if type(GetMerchantNumItems) ~= "function" then
    return stock
  end
  if type(GetMerchantItemID) ~= "function" then
    return stock
  end
  if not infoReadable() then
    return stock
  end
  local okNum, num = pcall(GetMerchantNumItems)
  if not okNum or type(num) ~= "number" or num <= 0 then
    return stock
  end
  for index = 1, num do
    local okID, id = pcall(GetMerchantItemID, index)
    if okID and type(id) == "number" and Data.WANTED[id] and stock[id] == nil then
      local entry = ns.inventory.MerchantGold(index, id)
      if entry then
        stock[id] = entry
      end
    end
  end
  return stock
end

-- The character's level, or nil when unreadable. A secret or
-- missing read is not a decision, so the caller buys ungated
-- instead of guessing.
function Scan.playerLevel()
  if type(UnitLevel) ~= "function" then
    return nil
  end
  local ok, level = pcall(UnitLevel, "player")
  if not ok or type(level) ~= "number" or level < 1 then
    return nil
  end
  if canaccessvalue and not canaccessvalue(level) then
    return nil
  end
  return level
end

-- The floor one family must meet at a level: the highest required
-- level the character can use among its regular-vendor tiers.
-- Thorium never sets it (see Data.NON_VENDOR), so a level-52
-- hunter still buys jagged arrows at a regular vendor.
local function vendorFloor(family, level)
  local floor = nil
  local list = Data[family]
  if type(list) ~= "table" then
    return nil
  end
  for _, id in ipairs(list) do
    local req = Data.REQ_LEVEL[id]
    if not Data.NON_VENDOR[id] and type(req) == "number" and req <= level then
      if floor == nil or req > floor then
        floor = req
      end
    end
  end
  return floor
end

-- The purchase: the best known id of the winning family. Weapon
-- match first, owned stock second, arrows when nothing decides.
-- At a known level, an id the character cannot use yet never
-- buys, and a family whose best stocked tier sits below the best
-- vendor tier the level can use buys nothing at all: a vendor
-- that only sells rough arrows does not fill a quiver that could
-- hold jagged. Pure: the caller gathers stock, ownership, the
-- weapon hint, and the level.
function Scan.choose(stock, ownedArrows, ownedBullets, subtype, playerLevel)
  local gated = type(playerLevel) == "number" and playerLevel >= 1
  local best = {}
  for _, family in ipairs({ "arrows", "bullets" }) do
    local list = Data[family]
    if type(list) == "table" then
      for _, id in ipairs(list) do
        local req = Data.REQ_LEVEL[id]
        local usable = not gated or type(req) ~= "number" or req <= playerLevel
        if stock[id] and usable then
          best[family] = id
          break
        end
      end
      if gated and best[family] ~= nil then
        local floor = vendorFloor(family, playerLevel)
        local req = Data.REQ_LEVEL[best[family]]
        if floor ~= nil and type(req) == "number" and req < floor then
          best[family] = nil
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

-- Worn quiver containers of one family only: quivers for arrows,
-- ammo pouches for bullets. The worn container of each bag decides;
-- a general bag or the backpack never counts, so the purchase can
-- never spill ammo into them. Unknown containers fail closed: an
-- unreadable bag contributes nothing.
local function pouchBags(family)
  local bags = {}
  local wantSubclass = nil
  if family == "arrows" then
    wantSubclass = Data.QUIVER_SUBCLASS
  elseif family == "bullets" then
    wantSubclass = Data.AMMOPOUCH_SUBCLASS
  end
  if wantSubclass == nil then
    return bags
  end
  if type(C_Container) ~= "table" then
    return bags
  end
  local toInvFn = C_Container.ContainerIDToInventoryID
  if type(toInvFn) ~= "function" then
    return bags
  end
  if type(GetInventoryItemID) ~= "function" then
    return bags
  end
  if type(C_Item) ~= "table" or type(C_Item.GetItemInfo) ~= "function" then
    return bags
  end
  if type(NUM_BAG_SLOTS) ~= "number" then
    return bags
  end
  for bag = 1, NUM_BAG_SLOTS do
    local okInv, invSlot = pcall(toInvFn, bag)
    if okInv and type(invSlot) == "number" then
      local okItem, bagItem = pcall(GetInventoryItemID, "player", invSlot)
      if okItem and type(bagItem) == "number" then
        local okInfo, _, _, _, _, _, _, _, _, _, _, _, classID, subclassID = pcall(C_Item.GetItemInfo, bagItem)
        if okInfo and classID == Data.QUIVER_CLASS and subclassID == wantSubclass then
          bags[#bags + 1] = bag
        end
      end
    end
  end
  return bags
end

-- Free units for one projectile id in its family containers: empty
-- slots take a full stack, partial stacks of the same id top up to
-- it, anything else holds. Only quiver or pouch bags count, so the
-- order can never spill into general bags. Slots the client cannot
-- read contribute nothing. Without the slot reads, empty slots take
-- a full stack each from the free count, the same shape as before.
function Scan.roomFor(id, family, stackMax)
  if type(id) ~= "number" then
    return 0
  end
  if type(stackMax) ~= "number" or stackMax < 1 then
    return 0
  end
  local bags = pouchBags(family)
  if #bags == 0 then
    return 0
  end
  local detailed = type(C_Container) == "table"
    and type(C_Container.GetContainerNumSlots) == "function"
    and type(C_Container.GetContainerItemInfo) == "function"
  local freeFn = type(C_Container) == "table" and C_Container.GetContainerNumFreeSlots or nil
  local free = 0
  for _, bag in ipairs(bags) do
    if detailed then
      local okSlots, slots = pcall(C_Container.GetContainerNumSlots, bag)
      if okSlots and type(slots) == "number" then
        for slot = 1, slots do
          local okInfo, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
          if okInfo and info == nil then
            free = free + stackMax
          elseif okInfo and type(info) == "table" and type(info.hyperlink) == "string" then
            local slotID = tonumber(string.match(info.hyperlink, "item:(%d+)"))
            if slotID == id then
              local count = tonumber(info.stackCount) or 0
              if count < stackMax then
                free = free + (stackMax - count)
              end
            end
          end
        end
      end
    elseif type(freeFn) == "function" then
      local okFree, slots = pcall(freeFn, bag)
      if okFree and type(slots) == "number" and slots > 0 then
        free = free + slots * stackMax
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

-- Units to buy: every unit of free capacity filled, bounded by
-- the purse (past the gold floor) and by limited vendor stock (the
-- shelf counts stacks, so it scales by the stack size). Pure.
function Scan.quantity(entry, need, money)
  if type(entry) ~= "table" then
    return 0
  end
  if type(need) ~= "number" or need < 1 then
    return 0
  end
  if type(money) ~= "number" then
    return 0
  end
  if type(entry.price) ~= "number" or type(entry.stackCount) ~= "number" then
    return 0
  end
  if entry.stackCount < 1 then
    return 0
  end
  local unit = entry.price / entry.stackCount
  if unit <= 0 then
    return 0
  end
  local affordable = math.floor((money - Data.GOLD_FLOOR) / unit)
  local buy = math.min(need, affordable)
  if type(entry.numAvailable) == "number" and entry.numAvailable > 0 then
    buy = math.min(buy, entry.numAvailable * entry.stackCount)
  end
  if buy < 1 then
    return 0
  end
  return math.floor(buy)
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
  local pick = Scan.choose(
    stock,
    Scan.ownedFamily("arrows"),
    Scan.ownedFamily("bullets"),
    Scan.weaponSubtype(),
    Scan.playerLevel()
  )
  if pick == nil then
    if manual then
      local missing = Scan.missingMerchantAPI()
      if #missing > 0 then
        ns.say("missing merchant API: " .. table.concat(missing, ", "))
      elseif next(stock) ~= nil then
        ns.say("no level-appropriate arrows or bullets at this vendor")
      else
        ns.say("no arrows or bullets at this vendor")
      end
    end
    return false
  end
  local free = Scan.roomFor(pick.id, pick.family, pick.entry.stackCount)
  local money = funds()
  if money == nil then
    return false
  end
  local units = Scan.quantity(pick.entry, free, money)
  if units < 1 then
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
  local bought, remaining = 0, units
  while remaining > 0 do
    local qty = math.min(pick.entry.stackCount, remaining)
    local okBuy
    if qty == pick.entry.stackCount then
      okBuy = pcall(BuyMerchantItem, pick.entry.index)
    else
      okBuy = pcall(BuyMerchantItem, pick.entry.index, qty)
    end
    if not okBuy then
      break
    end
    bought, remaining = bought + qty, remaining - qty
  end
  if bought < 1 then
    if manual then
      if pick.family == "arrows" then
        ns.say("could not buy arrows")
      else
        ns.say("could not buy bullets")
      end
    end
    return false
  end
  if pick.family == "arrows" then
    ns.say("bought " .. bought .. " arrows")
  else
    ns.say("bought " .. bought .. " bullets")
  end
  return true
end

function Scan.setEnabled(on)
  if ammo.Button then
    ammo.Button.setEnabled(on)
  end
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
    if ammo.Button then
      ammo.Button.init()
    end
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
