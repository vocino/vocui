local _, ns = ...
local consumables = ns.consumables
local Build = {}
consumables.Build = Build
local Data = consumables.Data

-- Picking and printing: pure functions over an explicit context, so
-- headless tests drive every branch. The context the scanner builds:
-- version, opts (the state table), counts ({[id] = bags}), known
-- ({[spellID] = true}), minLevel ({[id] = required level}),
-- firstAid (rank number or nil when unknown), battleground
-- (nil|"av"|"wsg"|"ab"|"pvp"), mapID, isRetail, faction, tinker
-- ("slot:N" or nil), plus lookup fns: spellName, itemIcon,
-- spellIcon, talentedCooldown, healthstoneCooldown.

local function countOf(ctx, id)
  return (ctx.counts and ctx.counts[id]) or 0
end

-- An item is usable when it is in bags, its level gate passes, and its
-- First Aid gate passes. Unknown gates fail closed for the pass and
-- let the scanner wait on the info event instead.
local function tagsOf(entry)
  return entry.tags or {}
end

function Build.usable(entry, ctx)
  if type(entry) ~= "table" or type(entry.id) ~= "number" then
    return false
  end
  if countOf(ctx, entry.id) <= 0 then
    return false
  end
  if ctx.levelKnown and (ctx.minLevel == nil or ctx.minLevel[entry.id] == nil) then
    return false
  end
  local minLevel = ctx.minLevel and ctx.minLevel[entry.id] or nil
  if minLevel ~= nil and type(ctx.playerLevel) == "number" and ctx.playerLevel < minLevel then
    return false
  end
  local need = tagsOf(entry).aid
  if need ~= nil and ctx.firstAid ~= nil and ctx.firstAid < need then
    return false
  end
  return true
end

-- First usable member of a group (fleeting first: it expires), else
-- the single item when usable.
function Build.firstUsable(entry, ctx)
  if type(entry) ~= "table" then
    return nil
  end
  if entry.id ~= nil then
    return Build.usable(entry, ctx) and entry or nil
  end
  for _, member in ipairs(entry) do
    if Build.usable(member, ctx) then
      return member
    end
  end
  return nil
end

-- Ordered usable entries, one per group or line. filter drops tagged
-- entries (buff, rejuvenation, withering) before usability runs.
local function orderedUsables(list, ctx, filter)
  local out = {}
  for _, entry in ipairs(list) do
    local single = entry.id ~= nil and entry or nil
    local members = single and { single } or entry
    local kept = nil
    for _, member in ipairs(members) do
      if (not filter or filter(member)) and Build.usable(member, ctx) then
        kept = member
        break
      end
    end
    if kept ~= nil then
      out[#out + 1] = kept
    end
  end
  return out
end

local function witheringOff(ctx)
  return not ctx.opts.witheringPotions
end

local function buffOff(ctx)
  return not ctx.opts.includeBuffFood
end

local function hasTag(entry, key)
  return tagsOf(entry)[key] == true
end

local function rejuvOff(ctx)
  return not ctx.opts.includeRejuvenationPotions
end

-- Zone inserts for the Forever branch: a windstone on Zephras Isle, the
-- zone-locked pair in their four zones, draughts first in battlegrounds.
local witheringIds = { 191369, 191370, 191371, 207039, 207040, 207041 }

local function isWithering(id)
  for _, wid in ipairs(witheringIds) do
    if wid == id then
      return true
    end
  end
  return false
end

local zoneMaps = { 1425, 1431, 1440, 1444 }

local function inZoneMap(ctx)
  if ctx.mapID == nil then
    return false
  end
  for _, id in ipairs(zoneMaps) do
    if ctx.mapID == id then
      return true
    end
  end
  return false
end

-- Ordered usable potion entries for the healing macro, strongest
-- first, with the zone and battleground inserts ahead of the list.
function Build.potions(ctx)
  local list = (ctx.version and Data.pots[ctx.version]) or {}
  local reject = nil
  if witheringOff(ctx) then
    reject = isWithering
  end
  local found = orderedUsables(list, ctx, function(entry)
    if reject ~= nil and reject(entry.id) then
      return false
    end
    return true
  end)
  local extra = {}
  if ctx.version == "forever" then
    if ctx.mapID == Data.maps.zephras then
      extra[#extra + 1] = { id = 255663 }
    end
    if inZoneMap(ctx) then
      extra[#extra + 1] = { id = 223913 }
      extra[#extra + 1] = { id = 223914 }
    end
    if ctx.battleground ~= nil then
      extra[#extra + 1] = { id = 17348 }
      extra[#extra + 1] = { id = 17349 }
    end
  end
  local out = {}
  for _, entry in ipairs(extra) do
    if Build.usable(entry, ctx) then
      out[#out + 1] = entry
    end
  end
  for _, entry in ipairs(found) do
    out[#out + 1] = entry
  end
  return out
end

-- Cavedweller's Delight as its own step: usable entries in list order.
function Build.delight(ctx)
  if not ctx.opts.cavedwellerDelight then
    return {}
  end
  local list = (ctx.version and Data.delight[ctx.version]) or {}
  return orderedUsables(list, ctx, nil)
end

-- Spell option keys: spell_<id>, or the entry's own key for groups.
function Build.spellKey(entry)
  if entry.key ~= nil then
    return entry.key
  end
  return "spell_" .. tostring(entry.id or 0)
end

-- Healing spells the player knows and ticked on, in data order.
function Build.spells(ctx)
  local list = (ctx.version and Data.spells[ctx.version]) or {}
  local out = {}
  for _, entry in ipairs(list) do
    if ctx.opts[Build.spellKey(entry)] ~= false then
      local known = false
      for _, id in ipairs(entry.ids or { entry.id }) do
        if ctx.known ~= nil and ctx.known[id] then
          known = true
          break
        end
      end
      if known and ctx.spellName ~= nil then
        out[#out + 1] = entry
      end
    end
  end
  return out
end

-- Mana potions: first usable, rejuvenation-tagged unless included.
function Build.mana(ctx)
  local list = (ctx.version and Data.mana[ctx.version]) or {}
  local extra = {}
  if ctx.version == "forever" then
    if ctx.mapID == Data.maps.zephras then
      extra[#extra + 1] = 255663
    end
    if ctx.battleground ~= nil then
      extra[#extra + 1] = 17351
      extra[#extra + 1] = 17352
    end
  end
  local ordered = {}
  for _, id in ipairs(extra) do
    ordered[#ordered + 1] = { id = id, tags = { rejuv = true } }
  end
  for _, entry in ipairs(list) do
    ordered[#ordered + 1] = entry
  end
  return orderedUsables(ordered, ctx, function(entry)
    if hasTag(entry, "rejuv") and rejuvOff(ctx) then
      return false
    end
    return true
  end)[1]
end

-- Food and drink: first usable in list order, buff food only when the
-- toggle is on.
function Build.food(ctx)
  local list = (ctx.version and Data.food[ctx.version]) or {}
  return orderedUsables(list, ctx, function(entry)
    if hasTag(entry, "buff") and buffOff(ctx) then
      return false
    end
    return true
  end)[1]
end

function Build.drink(ctx)
  local list = (ctx.version and Data.drink[ctx.version]) or {}
  return orderedUsables(list, ctx, function(entry)
    if hasTag(entry, "buff") and buffOff(ctx) then
      return false
    end
    return true
  end)[1]
end

-- Bandages: first usable per tier with Darkspear Islands and
-- battleground inserts ahead of the list.
function Build.bandages(ctx)
  local list = (ctx.version and Data.bandages[ctx.version]) or {}
  local ordered = {}
  if ctx.version == "forever" then
    if ctx.mapID == Data.maps.darkspear then
      ordered[#ordered + 1] = { id = 272058, tags = { aid = 225 } }
      ordered[#ordered + 1] = { id = 272057, tags = { aid = 175 } }
      ordered[#ordered + 1] = { id = 272056, tags = { aid = 125 } }
    end
    if ctx.battleground == "wsg" then
      ordered[#ordered + 1] = { id = 19066, tags = { aid = 225 } }
      ordered[#ordered + 1] = { id = 19067, tags = { aid = 175 } }
      ordered[#ordered + 1] = { id = 19068, tags = { aid = 125 } }
    elseif ctx.battleground == "av" then
      ordered[#ordered + 1] = { id = 19307, tags = { aid = 225 } }
    elseif ctx.battleground == "ab" then
      local faction = ctx.faction == "Alliance" and "highlanders" or "defilers"
      local sets = {
        highlanders = { 20243, 20237, 20244 },
        defilers = { 20234, 20232, 20235 },
      }
      local aids = { 225, 175, 125 }
      local own = sets[faction] or sets.defilers
      local neutral = { 20066, 20065, 20067 }
      for i, id in ipairs(own) do
        ordered[#ordered + 1] = { id = id, tags = { aid = aids[i] } }
        ordered[#ordered + 1] = { id = neutral[i], tags = { aid = aids[i] } }
      end
    end
  end
  for _, entry in ipairs(list) do
    ordered[#ordered + 1] = entry
  end
  return orderedUsables(ordered, ctx, nil)
end

-- The cooldown a go-back reset waits on: the first spell's talented
-- cooldown, else a Healthstone's on-use spell. Other first entries
-- keep a plain reset=combat.
function Build.talentedCooldown(spellId, ctx)
  if type(spellId) ~= "number" then
    return nil
  end
  local seconds = nil
  if ctx.baseCooldown ~= nil then
    seconds = ctx.baseCooldown(spellId)
  end
  if seconds == nil then
    return nil
  end
  local talents = (ctx.version and Data.talents[ctx.version]) or {}
  for talentId, talent in pairs(talents) do
    if talent.spell == spellId and ctx.knownTalents ~= nil and ctx.knownTalents[talentId] then
      seconds = seconds - (talent.seconds or 0)
    end
  end
  if seconds <= 0 then
    return nil
  end
  return seconds
end

local function spellName(ctx, id)
  if ctx.spellName ~= nil then
    local name = ctx.spellName(id)
    if type(name) == "string" and name ~= "" then
      return name
    end
  end
  return nil
end

-- Full AutoPotion order as one sequence of entries: spells (known +
-- ticked, doubling the elixir), the injector slot, Healthstones
-- unless lowered, potions, delight, Healthstones last when lowered.
-- Each entry is {kind = "spell"|"slot"|"item", id, name?}.
function Build.spellName(ctx, entry)
  if entry.id ~= nil then
    return spellName(ctx, entry.id), entry.id
  end
  for _, id in ipairs(entry.ids or {}) do
    if ctx.known ~= nil and ctx.known[id] then
      local name = spellName(ctx, id)
      if name ~= nil then
        return name, id
      end
    end
  end
  for _, id in ipairs(entry.ids or {}) do
    local name = spellName(ctx, id)
    if name ~= nil then
      return name, id
    end
  end
  return nil, nil
end

function Build.potionOrder(ctx)
  local seq = {}
  for _, entry in ipairs(Build.spells(ctx)) do
    local name, id = Build.spellName(ctx, entry)
    if name ~= nil then
      if id == 122781 then
        seq[#seq + 1] = { kind = "spell", id = id, name = name }
      end
      seq[#seq + 1] = { kind = "spell", id = id, name = name }
    end
  end
  if ctx.opts.heartseekingInjector and ctx.version == "retail" and ctx.tinker ~= nil then
    seq[#seq + 1] = { kind = "slot", slot = ctx.tinker }
  end
  local stones = {}
  if ctx.version ~= nil then
    for _, id in ipairs(Data.healthstones[ctx.version] or {}) do
      stones[#stones + 1] = id
    end
  end
  local usableStones = {}
  for _, id in ipairs(stones) do
    if (ctx.counts and (ctx.counts[id] or 0) > 0) and Build.usable({ id = id }, ctx) then
      usableStones[#usableStones + 1] = id
    end
  end
  if not ctx.opts.lowPriorityHealthstones then
    for _, id in ipairs(usableStones) do
      seq[#seq + 1] = { kind = "item", id = id }
    end
  end
  for _, entry in ipairs(Build.potions(ctx)) do
    seq[#seq + 1] = { kind = "item", id = entry.id }
  end
  for _, entry in ipairs(Build.delight(ctx)) do
    seq[#seq + 1] = { kind = "item", id = entry.id }
  end
  if ctx.opts.lowPriorityHealthstones then
    for _, id in ipairs(usableStones) do
      seq[#seq + 1] = { kind = "item", id = id }
    end
  end
  return seq
end

local function isHealthstoneId(ctx, id)
  if ctx.version == nil then
    return false
  end
  for _, hid in ipairs(Data.healthstones[ctx.version] or {}) do
    if hid == id then
      return true
    end
  end
  return false
end

-- Reset suffix from the first sequence entry: a talented spell
-- cooldown, else a Healthstone on-use spell. Plain reset=combat for
-- anything else, and when the go-back toggle is off.
function Build.resetSuffix(seq, ctx)
  if not ctx.opts.goBackToFirstHeal then
    return ""
  end
  local first = seq[1]
  if first == nil then
    return ""
  end
  if first.kind == "spell" and type(first.id) == "number" then
    local seconds = Build.talentedCooldown(first.id, ctx)
    if seconds ~= nil then
      return "/" .. tostring(math.floor(seconds))
    end
    return ""
  end
  if first.kind == "item" and isHealthstoneId(ctx, first.id) and ctx.healthstoneCooldown ~= nil then
    local seconds = ctx.healthstoneCooldown()
    if seconds ~= nil then
      return "/" .. tostring(math.floor(seconds))
    end
  end
  return ""
end

-- Soulburn line for warlocks on Retail: leading /cast [combat],
-- dropped when the macro would overflow the 255-character limit.
local function soulburnLine(ctx, usableStones)
  if not ctx.opts.soulburn or ctx.version ~= "retail" then
    return nil
  end
  if not ctx.isWarlock then
    return nil
  end
  if not (ctx.known ~= nil and ctx.known[Data.soulburn]) then
    return nil
  end
  if #usableStones == 0 then
    return nil
  end
  local name = spellName(ctx, Data.soulburn) or "Soulburn"
  return "/cast [combat] " .. name
end

local function usableHealthstones(ctx)
  local stones = {}
  if ctx.version ~= nil then
    for _, id in ipairs(Data.healthstones[ctx.version] or {}) do
      stones[#stones + 1] = id
    end
  end
  local out = {}
  for _, id in ipairs(stones) do
    if (ctx.counts and (ctx.counts[id] or 0) > 0) and Build.usable({ id = id }, ctx) then
      out[#out + 1] = id
    end
  end
  return out
end

-- "/castsequence [@player] reset=combat[/N] a, b, ..." from entries.
local function castsequence(parts, reset)
  return "/castsequence [@player] reset=combat" .. reset .. " " .. table.concat(parts, ", ")
end

function Build.macroText(kind, ctx)
  if kind == "potion" then
    local seq = Build.potionOrder(ctx)
    if #seq == 0 then
      return "#showtooltip\n"
    end
    local lines = { "#showtooltip" }
    if ctx.opts.includeStopcasting then
      lines[#lines + 1] = "/stopcasting"
    end
    local stones = usableHealthstones(ctx)
    local soul = soulburnLine(ctx, stones)
    if soul ~= nil then
      lines[#lines + 1] = soul
    end
    local parts = {}
    for _, entry in ipairs(seq) do
      if entry.kind == "spell" then
        parts[#parts + 1] = entry.name
      elseif entry.kind == "slot" then
        parts[#parts + 1] = "slot:" .. tostring(entry.slot)
      else
        parts[#parts + 1] = "item:" .. tostring(entry.id)
      end
    end
    local body = castsequence(parts, Build.resetSuffix(seq, ctx))
    local text = table.concat(lines, "\n") .. "\n" .. body
    if #text > 255 and soul ~= nil then
      lines[#lines] = nil
      text = table.concat(lines, "\n") .. "\n" .. body
    end
    return text
  end
  if kind == "mana" then
    local item = Build.mana(ctx)
    if item == nil then
      return "#showtooltip\n"
    end
    return "#showtooltip\n/use item:" .. tostring(item.id)
  end
  if kind == "food" then
    local item = Build.food(ctx)
    if item == nil then
      return "#showtooltip\n"
    end
    return "#showtooltip\n/use [@player] item:" .. tostring(item.id)
  end
  if kind == "drink" then
    local item = Build.drink(ctx)
    if item == nil then
      return "#showtooltip\n"
    end
    return "#showtooltip\n/use [@player] item:" .. tostring(item.id)
  end
  if kind == "bandage" then
    local spellId = (ctx.rapidRegenKnown and Data.rapidRegen) or nil
    local spell = nil
    if spellId ~= nil and ctx.spellName ~= nil then
      spell = spellName(ctx, spellId)
    end
    local items = Build.bandages(ctx)
    local item = items[1]
    if spell ~= nil and item ~= nil then
      return "#showtooltip\n/castsequence [@player] reset=combat/180 " .. spell .. ", item:" .. tostring(item.id)
    end
    if spell ~= nil then
      return "#showtooltip\n/cast " .. spell
    end
    if item ~= nil then
      return "#showtooltip\n/use [@player] item:" .. tostring(item.id)
    end
    return "#showtooltip\n"
  end
  return "#showtooltip\n"
end

local function iconForSpell(ctx, id)
  if ctx.spellIcon ~= nil then
    local icon = ctx.spellIcon(id)
    if icon ~= nil then
      return icon
    end
  end
  return nil
end

local function iconForItem(ctx, id)
  if ctx.itemIcon ~= nil then
    local icon = ctx.itemIcon(id)
    if icon ~= nil then
      return icon
    end
  end
  return nil
end

local function itemLabel(ctx, id)
  if ctx.itemName ~= nil then
    local name = ctx.itemName(id)
    if type(name) == "string" and name ~= "" then
      return name
    end
  end
  return "item:" .. tostring(id)
end

-- Ordered show lines for a macro: icon, label, count.
function Build.describe(kind, ctx)
  local lines = {}
  if kind == "potion" then
    for _, entry in ipairs(Build.potionOrder(ctx)) do
      if entry.kind == "spell" then
        lines[#lines + 1] = { icon = iconForSpell(ctx, entry.id), text = entry.name }
      elseif entry.kind == "slot" then
        lines[#lines + 1] = { icon = nil, text = "tinker slot " .. tostring(entry.slot) }
      else
        local n = ctx.counts and ctx.counts[entry.id] or 0
        lines[#lines + 1] = { icon = iconForItem(ctx, entry.id), text = itemLabel(ctx, entry.id), count = n }
      end
    end
    return lines
  end
  local item = nil
  if kind == "mana" then
    item = Build.mana(ctx)
  elseif kind == "food" then
    item = Build.food(ctx)
  elseif kind == "drink" then
    item = Build.drink(ctx)
  elseif kind == "bandage" then
    local items = Build.bandages(ctx)
    item = items[1]
  end
  if item == nil then
    return lines
  end
  local n = ctx.counts and ctx.counts[item.id] or 0
  lines[#lines + 1] = { icon = iconForItem(ctx, item.id), text = itemLabel(ctx, item.id), count = n }
  return lines
end
