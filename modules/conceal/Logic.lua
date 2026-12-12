local _, ns = ...
local conceal = ns.conceal
local Logic = {}
conceal.Logic = Logic

-- Conceal logic: the pure decision core. No frame, no events, no
-- SavedVariables: every function takes what it reads, so the headless
-- suite drives every path (the crafting Logic shape). The element
-- table itself lives in Conceal.lua, the descriptor file, because
-- the toc loads it first and the defaults are built from it. Scan
-- resolves Blizzard frames and applies what decide() returns.

Logic.ELEMENTS = conceal.ELEMENTS

-- The element with this id, or nil.
function Logic.element(id)
  for _, def in ipairs(Logic.ELEMENTS) do
    if def.id == id then
      return def
    end
  end
  return nil
end

-- Faded opacity as a percent, clamped to the slider range. Anything
-- that is not a number reads as fully faded; decide() only passes
-- validated opts numbers.
function Logic.clampOpacity(value)
  if type(value) ~= "number" then
    return 0
  end
  if value < 0 then
    return 0
  end
  if value > 100 then
    return 100
  end
  return value
end

-- A fade time in seconds, clamped to the slider range.
function Logic.clampFade(value)
  if type(value) ~= "number" then
    return 0
  end
  if value < 0 then
    return 0
  end
  if value > 2 then
    return 2
  end
  return value
end

-- One fade position: linear interpolation from `from` to `to` over
-- `dur` seconds at total `elapsed` seconds into the fade. Elapsed
-- at or past the duration (or a zero duration, the 0 on both fade
-- sliders) lands on target; zero or negative elapsed holds at
-- `from`, so a fade always takes its full configured time.
function Logic.stepAlpha(from, to, elapsed, dur)
  if type(from) ~= "number" then
    return to
  end
  if type(to) ~= "number" then
    return from
  end
  dur = Logic.clampFade(dur)
  if dur <= 0 then
    return to
  end
  if type(elapsed) ~= "number" or elapsed <= 0 then
    return from
  end
  if elapsed >= dur then
    return to
  end
  return from + (to - from) * (elapsed / dur)
end

-- The visibility decision for one element. def is an ELEMENTS row,
-- o is the validated conceal opts, ctx carries the live signals:
-- combat, target, hover (this element), flyout (a spell flyout is
-- open), editMode. Returns { mode, alpha } where mode is "shown"
-- (full opacity), "faded" (the opacity slider's alpha), "hidden"
-- (minimap at 0%, hidden outright), or "off" (cast bar turned off).
--
-- Precedence, in order: the master toggle or this element off means
-- never touched, shown at 1. Edit Mode shows every fade element at
-- 1, so Conceal never fights a layout session; the cast bar rule
-- still wins over Edit Mode because turning it off is explicit.
-- Hover shows, even with hide-in-combat. In combat shows
-- unless hide-in-combat asks to stay faded. A target shows unless
-- action target mode says a target alone never brings frames back.
-- Otherwise the element fades. The minimap at 0% hides outright
-- instead of fading, because parts of it ignore opacity; a hidden
-- frame can never receive hover, so hover never wins there, but
-- combat or a target (decided before the faded branch) still
-- bring it back, and hover shows it again above 0%.
function Logic.decide(def, o, ctx)
  if type(o) ~= "table" or type(ctx) ~= "table" then
    return { mode = "shown", alpha = 1 }
  end
  local enabled = o.enabled == true
  local elEnabled = type(def) == "table" and o[def.key] == true
  if not enabled or not elEnabled then
    return { mode = "shown", alpha = 1 }
  end
  if def.kind == "castbar" then
    return { mode = "off", alpha = 1 }
  end
  if ctx.editMode == true then
    return { mode = "shown", alpha = 1 }
  end
  local hideInCombat = def.hcKey ~= nil and o[def.hcKey] == true
  local alpha = Logic.clampOpacity(o.opacity) / 100
  local minimapHiddenAtZero = def.kind == "minimap" and alpha <= 0
  local shown = false
  if ctx.hover == true and not minimapHiddenAtZero then
    shown = true
  elseif ctx.flyout == true and def.kind == "actionbar" then
    shown = true
  elseif ctx.combat == true then
    -- Hide-in-combat holds through combat even with a target;
    -- only hover (or a flyout, above) brings the element back.
    shown = not hideInCombat
  elseif ctx.target == true and o.actionTargetMode ~= true then
    shown = true
  end
  if shown then
    return { mode = "shown", alpha = 1 }
  end
  if minimapHiddenAtZero then
    return { mode = "hidden", alpha = 0 }
  end
  return { mode = "faded", alpha = alpha }
end
