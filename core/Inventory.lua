local _, ns = ...
local inventory = {}
ns.inventory = inventory

-- Guest bag data from Syndicator (Baganator's data backend): it already
-- scans and caches every bag item, so when it is present and settled the
-- modules read its cache instead of re-querying per item. A guest, never
-- a dependency: every read is presence-gated and pcall-guarded, and a
-- missing, loading, or broken Syndicator answers nil so the caller uses
-- Blizzard's own APIs. Nothing here writes to Syndicator. Shapes verified
-- live in game (IsBagEventPending, GetCurrentCharacter,
-- GetByCharacterFullName on the installed Syndicator); IsReady and the
-- bags/slot shape per the earlier source record, re-checked defensively
-- at every read.

local function api()
  if type(Syndicator) ~= "table" then
    return nil
  end
  if type(Syndicator.API) ~= "table" then
    return nil
  end
  return Syndicator.API
end

-- True when Syndicator's tracking data is ready. A missing IsReady
-- answers not-ready: the caller falls back to Blizzard.
function inventory.Available()
  local a = api()
  if not a or type(a.IsReady) ~= "function" then
    return false
  end
  local ok, ready = pcall(a.IsReady)
  return ok and ready == true
end

-- True while Syndicator is still applying a bag update: the cache may be
-- stale, so callers fall back to Blizzard until it settles.
function inventory.Pending()
  local a = api()
  if not a or type(a.IsBagEventPending) ~= "function" then
    return false
  end
  local ok, pending = pcall(a.IsBagEventPending)
  return ok and pending == true
end

-- Item links in this character's bags (backpack plus the four bag
-- slots), or nil when Syndicator cannot answer. Each bag is an array of
-- slot tables carrying itemLink; empty slots and odd shapes are skipped,
-- never an error.
function inventory.BagLinks()
  local a = api()
  if not a then
    return nil
  end
  if not inventory.Available() or inventory.Pending() then
    return nil
  end
  if type(a.GetCurrentCharacter) ~= "function" then
    return nil
  end
  if type(a.GetByCharacterFullName) ~= "function" then
    return nil
  end
  local okName, character = pcall(a.GetCurrentCharacter)
  if not okName or type(character) ~= "string" then
    return nil
  end
  local okData, data = pcall(a.GetByCharacterFullName, character)
  if not okData or type(data) ~= "table" or type(data.bags) ~= "table" then
    return nil
  end
  local links = {}
  -- Syndicator bags[1..5] are Backpack, Bag_1 .. Bag_4; later indexes
  -- (reagent bag, keyring) stay outside the modules' bag reads.
  for index = 1, 5 do
    local bag = data.bags[index]
    if type(bag) == "table" then
      for _, slot in ipairs(bag) do
        if type(slot) == "table" and type(slot.itemLink) == "string" then
          links[#links + 1] = slot.itemLink
        end
      end
    end
  end
  return links
end

-- {[itemID] = bags count} parsed from the cache, or nil when the cache
-- cannot answer. A link that is not an item counts nowhere; the caller
-- falls back to Blizzard on nil.
function inventory.Counts()
  local links = inventory.BagLinks()
  if links == nil then
    return nil
  end
  local counts = {}
  for _, link in ipairs(links) do
    local id = tonumber(string.match(link, "item:(%d+)"))
    if id ~= nil then
      counts[id] = (counts[id] or 0) + 1
    end
  end
  return counts
end

-- One merchant row's spendable facts, either API shape: the
-- namespaced MerchantItemInfo table first (the only read Forever's
-- own merchant frame uses), the bare positional returns where a
-- client lacks the namespace. Nil when unreadable; the caller gates
-- on the fields, never on the shape. Shared by the ammo buy engine
-- and the crafting vendor memory (Principles #11).
function inventory.MerchantInfo(index)
  if type(C_MerchantFrame) == "table" and type(C_MerchantFrame.GetItemInfo) == "function" then
    local ok, info = pcall(C_MerchantFrame.GetItemInfo, index)
    if ok and type(info) == "table" then
      return {
        price = info.price,
        stackCount = info.stackCount,
        numAvailable = info.numAvailable,
        isPurchasable = info.isPurchasable,
        extendedCost = info.hasExtendedCost,
        currencyID = info.currencyID,
      }
    end
  end
  if type(GetMerchantItemInfo) == "function" then
    local okInfo, _, _, price, stackCount, numAvailable, isPurchasable, _, extendedCost, currencyID =
      pcall(GetMerchantItemInfo, index)
    if okInfo then
      return {
        price = price,
        stackCount = stackCount,
        numAvailable = numAvailable,
        isPurchasable = isPurchasable,
        extendedCost = extendedCost,
        currencyID = currencyID,
      }
    end
  end
  return nil
end

-- One merchant row's gold-only spendable entry, or nil when the row
-- is absent, sold out, unusable, or costs anything but gold. The
-- bare form is position-sensitive (price, stack size, availability,
-- and the extended-cost flags ride where Blizzard puts them); the
-- namespaced form reads by field name.
function inventory.MerchantGold(index, id)
  local info = inventory.MerchantInfo(index)
  if type(info) ~= "table" then
    return nil
  end
  if type(info.price) ~= "number" or info.price <= 0 then
    return nil
  end
  if type(info.stackCount) ~= "number" or info.stackCount <= 0 then
    return nil
  end
  if info.isPurchasable ~= true then
    return nil
  end
  if info.extendedCost then
    return nil
  end
  if info.currencyID ~= nil then
    return nil
  end
  if info.numAvailable == 0 then
    return nil
  end
  return { index = index, id = id, price = info.price, stackCount = info.stackCount, numAvailable = info.numAvailable }
end
