local _, ns = ...
local spelunker = ns.spelunker
local Logic = {}
spelunker.Logic = Logic

-- Spelunker logic: the pure decision core. No frame, no events, no
-- SavedVariables: every function takes what it reads, so the
-- headless suite drives every path. Scan reads the achievement
-- live and hands the completed set here; the row hook asks here
-- whether one LFG name earns its mark.

-- The criteria names one LFG dungeon covers, or nil when the
-- dungeon has no Master Spelunker criteria. Exact strings only:
-- a near miss is unmapped, never a fuzzy credit.
function Logic.criteriaFor(lfgName)
  if type(lfgName) ~= "string" then
    return nil
  end
  local criteria = spelunker.Data.MAP[lfgName]
  if type(criteria) ~= "table" then
    return nil
  end
  return criteria
end

-- A completed set from live criteria rows: each row is
-- { name = criteriaString, completed = bool }. Junk rows and
-- incomplete rows credit nothing.
function Logic.buildCompleted(rows)
  local done = {}
  if type(rows) ~= "table" then
    return done
  end
  for _, row in ipairs(rows) do
    if type(row) == "table" and type(row.name) == "string" and row.completed == true then
      done[row.name] = true
    end
  end
  return done
end

-- True only when every criteria the dungeon covers is complete.
-- Stratholme's one row therefore waits for both wings.
function Logic.isComplete(lfgName, done)
  local criteria = Logic.criteriaFor(lfgName)
  if criteria == nil or type(done) ~= "table" then
    return false
  end
  for _, name in ipairs(criteria) do
    if done[name] ~= true then
      return false
    end
  end
  return true
end

-- The row state the hook paints from: "complete" earns the mark,
-- "incomplete" is mapped work still to do, "unmapped" is a row
-- the achievement does not cover and the hook leaves alone.
function Logic.rowState(lfgName, done)
  if Logic.criteriaFor(lfgName) == nil then
    return "unmapped"
  end
  if Logic.isComplete(lfgName, done) then
    return "complete"
  end
  return "incomplete"
end

-- The count behind the slash report: over the given LFG names,
-- how many mapped dungeons are complete, how many remain, and
-- how many the achievement does not cover at all.
function Logic.summarize(lfgNames, done)
  local summary = { mapped = 0, complete = 0, remaining = 0, unmapped = 0 }
  if type(lfgNames) ~= "table" then
    return summary
  end
  for _, name in ipairs(lfgNames) do
    local state = Logic.rowState(name, done)
    if state == "unmapped" then
      summary.unmapped = summary.unmapped + 1
    else
      summary.mapped = summary.mapped + 1
      if state == "complete" then
        summary.complete = summary.complete + 1
      else
        summary.remaining = summary.remaining + 1
      end
    end
  end
  return summary
end

-- The slash report's count, over the criteria themselves so
-- alias spellings of one dungeon can never double-count it.
function Logic.criteriaSummary(done)
  local summary = { total = #spelunker.Data.CRITERIA, complete = 0, remaining = 0 }
  for _, name in ipairs(spelunker.Data.CRITERIA) do
    if type(done) == "table" and done[name] == true then
      summary.complete = summary.complete + 1
    else
      summary.remaining = summary.remaining + 1
    end
  end
  return summary
end

-- Every mapped LFG name, sorted.
function Logic.mappedNames()
  local names = {}
  for name in pairs(spelunker.Data.MAP) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end
