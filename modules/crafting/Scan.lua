local _, ns = ...
local crafting = ns.crafting
local Logic = crafting.Logic
local Scan = {}
crafting.Scan = Scan

-- The live adapter: learns gold-price merchant rows into the
-- persisted vendor memory, reads each learned recipe's schematic and
-- bag counts, and annotates the professions recipe list where a
-- vendor trip would unlock more crafts. Row text only, never frames
-- of its own; every Blizzard read is presence-gated and pcall-bound,
-- so a missing API reads as no annotation, never an error. Nothing
-- acts in combat beyond paint: no buying, no secure calls.

local frame = nil
local hooked = false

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

local function reg(event)
  if frame ~= nil and validEvent(event) then
    frame:RegisterEvent(event)
  end
end

local function unreg(event)
  if frame ~= nil and validEvent(event) then
    frame:UnregisterEvent(event)
  end
end

-- Bag count for one item, or nil when the API cannot answer.
local function countItem(id)
  if type(C_Item) ~= "table" or type(C_Item.GetItemCount) ~= "function" then
    return nil
  end
  local ok, count = pcall(C_Item.GetItemCount, id)
  if ok and type(count) == "number" and count > 0 then
    return count
  end
  return nil
end

-- The persisted vendor memory: every gold-price merchant row seen.
function Scan.vendorSet()
  local state = crafting.opts()
  if type(state) == "table" and type(state.vendor) == "table" then
    return state.vendor
  end
  return {}
end

-- The row decision for one recipe: nil when the row stays
-- Blizzard's own, otherwise { text, count, extra, buy }. The base
-- count comes from Blizzard's own call (the number the row would
-- show), so the annotation never disagrees with it.
function Scan.decideFor(recipeID)
  if type(recipeID) ~= "number" then
    return nil
  end
  if type(C_TradeSkillUI) ~= "table" then
    return nil
  end
  if type(C_TradeSkillUI.GetCraftableCount) ~= "function" then
    return nil
  end
  if type(C_TradeSkillUI.GetRecipeSchematic) ~= "function" then
    return nil
  end
  local okBase, base = pcall(C_TradeSkillUI.GetCraftableCount, recipeID)
  if not okBase or type(base) ~= "number" then
    return nil
  end
  local okSch, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
  if not okSch or type(schematic) ~= "table" then
    return nil
  end
  local list = schematic.reagentSlotSchematics
  if type(list) ~= "table" then
    return nil
  end
  local slots = {}
  local memory = Scan.vendorSet()
  for _, entry in ipairs(list) do
    local slot = Logic.toSlot(entry, countItem, memory)
    if slot ~= nil then
      slots[#slots + 1] = slot
    end
  end
  if #slots == 0 then
    return nil
  end
  return Logic.decide(base, Logic.vendorCraftable(slots), slots)
end

-- Applies one decision to a recipe row. Returns true when the row
-- carries the annotation. Never errors: a recycled or half-built
-- row simply keeps Blizzard's text.
function Scan.annotate(button, hide)
  if hide then
    return false
  end
  if not crafting.opts().enabled then
    return false
  end
  if type(button) ~= "table" or type(button.GetElementData) ~= "function" then
    return false
  end
  local okData, elementData = pcall(button.GetElementData, button)
  if not okData or type(elementData) ~= "table" then
    return false
  end
  local data = elementData.data
  local info = type(data) == "table" and data.recipeInfo or nil
  if type(info) ~= "table" or type(info.recipeID) ~= "number" then
    return false
  end
  if button.learned == false then
    return false
  end
  local decision = Scan.decideFor(info.recipeID)
  if decision == nil then
    return false
  end
  local count = button.Count
  if type(count) ~= "table" then
    return false
  end
  if type(count.SetText) ~= "function" or type(count.Show) ~= "function" then
    return false
  end
  if not pcall(count.SetText, count, decision.text) then
    return false
  end
  pcall(count.Show, count)
  return true
end

-- The display name for a shopping-list item, or a bare id label when
-- the client has not cached it yet. Never errors.
function Scan.itemName(id)
  if type(C_Item) == "table" and type(C_Item.GetItemNameByID) == "function" then
    local ok, name = pcall(C_Item.GetItemNameByID, id)
    if ok and type(name) == "string" and name ~= "" then
      return name
    end
  end
  return string.format("item %d", id)
end

-- The hover detail for one recipe: nil when there is nothing to
-- buy, otherwise plain strings, header first.
function Scan.tipFor(recipeID)
  local decision = Scan.decideFor(recipeID)
  if decision == nil then
    return nil
  end
  local lines = {}
  lines[#lines + 1] = string.format("Vendor: craft %d", decision.count)
  for _, item in ipairs(decision.buy) do
    lines[#lines + 1] = string.format("Buy %dx %s", item.need, Scan.itemName(item.id))
    -- Guest price beside the buy line, only when Auctionator has
    -- one: an absent or unscanned guest adds nothing at all.
    if type(ns.inventory) == "table" and type(ns.inventory.AuctionPriceByItemID) == "function" then
      local okPrice, price = pcall(ns.inventory.AuctionPriceByItemID, item.id)
      local text = okPrice and ns.inventory.PriceLine(price) or nil
      if text ~= nil then
        lines[#lines + 1] = string.format("AH: %s each (Auctionator)", text)
      end
    end
  end
  return lines
end

-- The row hook bodies. Wrapped in pcall at the hook site, so a
-- hostile row shape stays silent instead of breaking the list.
function Scan.onCount(button, hide)
  pcall(Scan.annotate, button, hide)
end

function Scan.onEnter(button)
  if not crafting.opts().enabled then
    return
  end
  if type(button) ~= "table" or type(button.GetElementData) ~= "function" then
    return
  end
  local okData, elementData = pcall(button.GetElementData, button)
  if not okData or type(elementData) ~= "table" then
    return
  end
  local data = elementData.data
  local info = type(data) == "table" and data.recipeInfo or nil
  if type(info) ~= "table" or type(info.recipeID) ~= "number" then
    return
  end
  if button.learned == false then
    return
  end
  local lines = Scan.tipFor(info.recipeID)
  if type(lines) ~= "table" or #lines == 0 then
    return
  end
  if type(GameTooltip) ~= "table" then
    return
  end
  if type(GameTooltip.AddLine) ~= "function" or type(GameTooltip.Show) ~= "function" then
    return
  end
  local shown = false
  if type(GameTooltip.IsShown) == "function" then
    local okShown, isShown = pcall(GameTooltip.IsShown, GameTooltip)
    shown = okShown and isShown == true
  end
  if not shown then
    if type(GameTooltip.SetOwner) ~= "function" then
      return
    end
    if not pcall(GameTooltip.SetOwner, GameTooltip, button, "ANCHOR_RIGHT") then
      return
    end
  end
  pcall(GameTooltip.AddLine, GameTooltip, lines[1], 1, 0.82, 0, true)
  for i = 2, #lines do
    pcall(GameTooltip.AddLine, GameTooltip, lines[i], 1, 1, 1, true)
  end
  pcall(GameTooltip.Show, GameTooltip)
end

-- Hooks the professions recipe list once it exists (a load-on-demand
-- addon, so presence is checked, never assumed). Idempotent: later
-- calls cost nothing.
function Scan.hookRecipeList()
  if hooked then
    return true
  end
  if type(hooksecurefunc) ~= "function" then
    return false
  end
  if type(ProfessionsRecipeListRecipeMixin) ~= "table" then
    return false
  end
  local mixin = ProfessionsRecipeListRecipeMixin
  -- Defined on the mixin in Blizzard's own source
  -- (Blizzard_ProfessionsRecipeList.lua:356); the analyzer's forever
  -- data lacks the field. The type check below is the real guard.
  ---@diagnostic disable-next-line: undefined-field
  if type(mixin.SetCraftableCount) ~= "function" then
    return false
  end
  if not pcall(hooksecurefunc, mixin, "SetCraftableCount", Scan.onCount) then
    return false
  end
  if type(mixin.OnEnter) == "function" then
    pcall(hooksecurefunc, mixin, "OnEnter", Scan.onEnter)
  end
  hooked = true
  return true
end

-- Repaints the visible recipe rows through Blizzard's own refresh
-- event. Silent without the registry; never an error.
function Scan.refreshRows()
  if type(EventRegistry) ~= "table" or type(EventRegistry.TriggerEvent) ~= "function" then
    return false
  end
  local ok = pcall(EventRegistry.TriggerEvent, EventRegistry, "ProfessionsRecipeListMixin.Event.RefreshCraftableCount")
  return ok == true
end

-- Remembers every gold-price merchant row by item id, so later
-- recipe checks know what a vendor trip can cover. Returns how many
-- rows were learned. Read-only: never buys.
function Scan.snapshotVendor()
  local state = crafting.opts()
  if type(state.vendor) ~= "table" then
    state.vendor = {}
  end
  if type(GetMerchantNumItems) ~= "function" or type(GetMerchantItemID) ~= "function" then
    return 0
  end
  if type(ns.inventory) ~= "table" or type(ns.inventory.MerchantGold) ~= "function" then
    return 0
  end
  local okNum, num = pcall(GetMerchantNumItems)
  if not okNum or type(num) ~= "number" or num <= 0 then
    return 0
  end
  local learned = 0
  for index = 1, num do
    local okID, id = pcall(GetMerchantItemID, index)
    if okID and type(id) == "number" and state.vendor[id] ~= true then
      local okEntry, entry = pcall(ns.inventory.MerchantGold, index, id)
      if okEntry and entry ~= nil then
        state.vendor[id] = true
        learned = learned + 1
      end
    end
  end
  return learned
end

local function onEvent(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 == "Blizzard_Professions" then
      Scan.hookRecipeList()
      Scan.refreshRows()
    end
  elseif event == "MERCHANT_SHOW" then
    if Scan.snapshotVendor() > 0 then
      Scan.refreshRows()
    end
  end
end

-- The enable toggle, live: off unregisters the merchant watch and
-- repaints Blizzard's own text; on relearns the hooks (the
-- professions addon may have loaded while off) and repaints.
function Scan.setEnabled(on)
  if frame == nil then
    return
  end
  if on then
    Scan.hookRecipeList()
    reg("MERCHANT_SHOW")
  else
    unreg("MERCHANT_SHOW")
  end
  Scan.refreshRows()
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
  reg("ADDON_LOADED")
  Scan.hookRecipeList()
  Scan.setEnabled(crafting.opts().enabled)
end
