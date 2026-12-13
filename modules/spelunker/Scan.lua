local _, ns = ...
local spelunker = ns.spelunker
local Logic = spelunker.Logic
local Scan = {}
spelunker.Scan = Scan

-- The live adapter: reads Master Spelunker criteria, hooks the
-- Looking For Group row setter, and paints one pooled check per
-- completed row. Every Blizzard read is presence-gated and
-- pcall-bound, so a missing API reads as no marks, never an error.
-- Nothing here touches selection or queueing: the hook only reads
-- its arguments and shows or hides its own texture.

-- The Legacy Challenges window links this achievement; its name
-- and criteria strings are client data, verified live through the
-- getters below, never trusted from a table (wiki/API-Ledger.md).
Scan.ACHIEVEMENT_ID = 62033

local frame = nil
local hooked = false
local done = {}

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

-- Re-reads every criteria row live and rebuilds the completed set.
-- Stale state is impossible past this call: it is the only writer.
function Scan.refreshCompletion()
  local rows = {}
  if type(GetAchievementNumCriteria) == "function" and type(GetAchievementCriteriaInfo) == "function" then
    local okNum, num = pcall(GetAchievementNumCriteria, Scan.ACHIEVEMENT_ID)
    if okNum and type(num) == "number" and num > 0 then
      for i = 1, num do
        local ok, name, _, completed = pcall(GetAchievementCriteriaInfo, Scan.ACHIEVEMENT_ID, i)
        if ok and type(name) == "string" then
          rows[#rows + 1] = { name = name, completed = completed == true }
        end
      end
    end
  end
  done = Logic.buildCompleted(rows)
  return done
end

function Scan.completed()
  return done
end

-- The display name for one row: the setter has already written it
-- into the row's name string by the time the hook runs.
local function rowName(button, dungeonID)
  local label = type(button) == "table" and button.instanceName or nil
  if type(label) == "table" and type(label.GetText) == "function" then
    local ok, text = pcall(label.GetText, label)
    if ok and type(text) == "string" and text ~= "" then
      return text
    end
  end
  if type(dungeonID) == "number" and type(GetLFGDungeonInfo) == "function" then
    local ok, name = pcall(GetLFGDungeonInfo, dungeonID)
    if ok and type(name) == "string" then
      return name
    end
  end
  return nil
end

-- The pooled mark: created once per recycled row, then only shown
-- or hidden. The atlas is the Legacy Challenges check itself, so
-- the two windows read as one system.
local function markFor(button)
  if type(button) ~= "table" or type(button.CreateTexture) ~= "function" then
    return nil
  end
  if type(button.vocSpelunkerMark) == "table" then
    return button.vocSpelunkerMark
  end
  local ok, mark = pcall(button.CreateTexture, button, nil, "OVERLAY")
  if not ok or type(mark) ~= "table" then
    return nil
  end
  if type(mark.SetAtlas) == "function" then
    pcall(mark.SetAtlas, mark, "worldquest-tracker-checkmark", true)
  end
  if type(mark.SetSize) == "function" then
    pcall(mark.SetSize, mark, 14, 14)
  end
  if type(mark.SetPoint) == "function" and type(button.instanceName) == "table" then
    pcall(mark.SetPoint, mark, "LEFT", button.instanceName, "RIGHT", 4, 0)
  end
  button.vocSpelunkerMark = mark
  return mark
end

-- Paints one row from the completed set. Returns the row state, or
-- nil when the row cannot be read. Headers (negative ids), unmapped
-- dungeons, and a disabled module all keep Blizzard's row exactly.
function Scan.markRow(button, dungeonID)
  if type(button) ~= "table" then
    return nil
  end
  local mark = type(button.vocSpelunkerMark) == "table" and button.vocSpelunkerMark or nil
  local function hide()
    if mark ~= nil and type(mark.Hide) == "function" then
      pcall(mark.Hide, mark)
    end
  end
  if not spelunker.opts().enabled then
    hide()
    return "off"
  end
  if type(dungeonID) == "number" and dungeonID < 0 then
    hide()
    return "unmapped"
  end
  local state = Logic.rowState(rowName(button, dungeonID), done)
  if state ~= "complete" then
    hide()
    return state
  end
  mark = markFor(button)
  if mark == nil then
    return state
  end
  if type(mark.Show) == "function" then
    pcall(mark.Show, mark)
  end
  return state
end

local function onSetDungeon(button, dungeonID)
  pcall(Scan.markRow, button, dungeonID)
end

-- Hooks the shared row setter once (Blizzard_GroupFinder's
-- LFGDungeonListButton_SetDungeon paints both LFD lists through
-- it). The Scenario list calls the same setter, so rows outside
-- the dungeon finder keep their mark only if they name a mapped
-- dungeon, which no scenario does.
function Scan.hookList()
  if hooked then
    return true
  end
  if type(hooksecurefunc) ~= "function" then
    return false
  end
  if type(_G.LFGDungeonListButton_SetDungeon) ~= "function" then
    return false
  end
  -- The analyzer models only the table form of hooksecurefunc; the
  -- string form is the global-function hook, and the type check
  -- above is the real guard.
  ---@diagnostic disable-next-line: type-mismatch
  if not pcall(hooksecurefunc, "LFGDungeonListButton_SetDungeon", onSetDungeon) then
    return false
  end
  hooked = true
  return true
end

-- Repaints visible rows through Blizzard's own list update, so a
-- toggle flip or a fresh criteria read lands without a reopen.
function Scan.refreshRows()
  local update = _G.LFDQueueFrame_Update
  if type(update) ~= "function" then
    return false
  end
  return pcall(update) == true
end

local function onEvent(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 == "Blizzard_GroupFinder" then
      Scan.hookList()
      Scan.refreshRows()
    end
  elseif event == "CRITERIA_UPDATE" or event == "ACHIEVEMENT_EARNED" then
    Scan.refreshCompletion()
    Scan.refreshRows()
  end
end

-- The enable toggle, live: off hides every visible mark by
-- repainting through Blizzard's update (the hook then paints
-- nothing); on relearns criteria and repaints with marks.
function Scan.setEnabled(on)
  if frame == nil then
    return
  end
  if on then
    Scan.hookList()
    Scan.refreshCompletion()
    reg("CRITERIA_UPDATE")
    reg("ACHIEVEMENT_EARNED")
  else
    unreg("CRITERIA_UPDATE")
    unreg("ACHIEVEMENT_EARNED")
  end
  Scan.refreshRows()
end

-- The slash report: over every mapped dungeon, how many remain.
function Scan.report()
  Scan.refreshCompletion()
  local summary = Logic.summarize(Logic.mappedNames(), done)
  ns.say(summary.remaining .. " of " .. summary.mapped .. " spelunker dungeons still incomplete")
  return summary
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
  Scan.refreshCompletion()
  Scan.hookList()
  Scan.setEnabled(spelunker.opts().enabled)
end
