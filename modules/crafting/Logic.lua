local _, ns = ...
local crafting = ns.crafting
local Logic = {}
crafting.Logic = Logic

-- The evaluator behind the recipe-list annotation. One slot is one
-- required reagent row: { need, owned, vendorID }. need counts the
-- units one craft consumes; owned counts the units in the bags;
-- vendorID (when set) names the merchant-sold item covering the
-- shortfall. Pure: counters and memory arrive as arguments, so the
-- headless suite drives every path without a client.

-- Crafts completable from bags alone: the tightest reagent binds.
-- Slots without a positive need never gate, so they read as zero
-- demand instead of breaking the minimum.
function Logic.craftable(slots)
  local best = nil
  for _, slot in ipairs(slots or {}) do
    if type(slot) == "table" and type(slot.need) == "number" and slot.need > 0 then
      local owned = 0
      if type(slot.owned) == "number" and slot.owned > 0 then
        owned = slot.owned
      end
      local n = math.floor(owned / slot.need)
      if best == nil or n < best then
        best = n
      end
    end
  end
  if best == nil then
    return 0
  end
  return best
end

-- Crafts completable when vendor reagents refill without limit:
-- slots naming a vendorID never bind. Nil when nothing binds (every
-- reagent is vendor-bought: unbounded, never annotated).
function Logic.vendorCraftable(slots)
  local best = nil
  for _, slot in ipairs(slots or {}) do
    if type(slot) == "table" and type(slot.need) == "number" and slot.need > 0 then
      if slot.vendorID == nil then
        local owned = 0
        if type(slot.owned) == "number" and slot.owned > 0 then
          owned = slot.owned
        end
        local n = math.floor(owned / slot.need)
        if best == nil or n < best then
          best = n
        end
      end
    end
  end
  return best
end

-- The shopping list for `target` crafts: { { id, need } }. Only
-- vendor slots short of the target list what to buy.
function Logic.shopping(slots, target)
  local buy = {}
  if type(target) ~= "number" or target < 1 then
    return buy
  end
  for _, slot in ipairs(slots or {}) do
    if type(slot) == "table" and slot.vendorID ~= nil then
      if type(slot.need) == "number" and slot.need > 0 then
        local owned = 0
        if type(slot.owned) == "number" and slot.owned > 0 then
          owned = slot.owned
        end
        local short = target * slot.need - owned
        if short > 0 then
          buy[#buy + 1] = { id = slot.vendorID, need = short }
        end
      end
    end
  end
  return buy
end

-- The row decision: nil when the row stays Blizzard's own (nothing
-- to gain, unbounded, or no shopping list to show); otherwise the
-- annotation text with its count, gain, and list.
function Logic.decide(base, vendor, slots)
  if type(base) ~= "number" or type(vendor) ~= "number" then
    return nil
  end
  if vendor <= base then
    return nil
  end
  local buy = Logic.shopping(slots, vendor)
  if #buy == 0 then
    return nil
  end
  local text
  if base > 0 then
    text = string.format(" [%d+%d] ", base, vendor - base)
  else
    text = string.format(" [+%d] ", vendor)
  end
  return { text = text, count = vendor, extra = vendor - base, buy = buy }
end

-- One schematic reagent slot plus bag counts plus vendor memory
-- becomes an evaluator slot, or nil when the slot never gates a
-- craft (optional reagents, currency-only costs, unreadable rows).
-- Quality variants sum: the slot accepts any listed item, so every
-- option counts, and the first merchant-sold option covers the
-- shortfall.
function Logic.toSlot(schematic, counter, vendorSet)
  if type(schematic) ~= "table" then
    return nil
  end
  if schematic.required == false then
    return nil
  end
  local reagents = schematic.reagents
  if type(reagents) ~= "table" or #reagents == 0 then
    return nil
  end
  local need = schematic.quantityRequired
  if type(need) ~= "number" or need <= 0 then
    return nil
  end
  local options = {}
  for _, reagent in ipairs(reagents) do
    if type(reagent) == "table" and type(reagent.itemID) == "number" then
      options[#options + 1] = reagent.itemID
    end
  end
  if #options == 0 then
    return nil
  end
  local owned = 0
  if type(counter) == "function" then
    for _, id in ipairs(options) do
      local ok, count = pcall(counter, id)
      if ok and type(count) == "number" and count > 0 then
        owned = owned + count
      end
    end
  end
  local vendorID = nil
  if type(vendorSet) == "table" then
    for _, id in ipairs(options) do
      if vendorSet[id] == true then
        vendorID = id
        break
      end
    end
  end
  return { need = need, owned = owned, vendorID = vendorID }
end
