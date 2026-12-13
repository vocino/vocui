local _, ns = ...
local conceal = ns.conceal
local Logic = conceal.Logic
local Scan = {}
conceal.Scan = Scan

-- The frame engine: resolves each element's Blizzard frame by
-- name, watches combat, target, hover, flyout, and Edit Mode, and
-- fades opacity toward what Logic.decide() asks for. Only alpha
-- changes (plus the two explicit hides: the cast bar turned off,
-- and the minimap at 0%, which fades to 0 first and hides when
-- the fade lands); positions, sizes, and Edit Mode layouts are
-- never touched. Every Blizzard read is presence-gated, so a
-- frame this client lacks is skipped, never an error. Turning an
-- element or the module off restores alpha 1 and shows again
-- anything Conceal itself hid. While on, a 0.25-second ticker
-- polls hover and context and re-applies only on change.

local frame = nil
local editMode = false
local editSubscribed = false
local hovered = {}
local states = {}
local active = false
local ticker = nil
local lastPollCtx = nil

local function combat()
  if type(InCombatLockdown) == "function" then
    local ok, locked = pcall(InCombatLockdown)
    if ok and locked == true then
      return true
    end
  end
  if type(UnitAffectingCombat) == "function" then
    local ok, affecting = pcall(UnitAffectingCombat, "player")
    if ok and affecting == true then
      return true
    end
  end
  return false
end

local function hasTarget()
  if type(UnitExists) == "function" then
    local ok, exists = pcall(UnitExists, "target")
    return ok and exists == true
  end
  return false
end

local function flyoutOpen()
  local flyout = _G.SpellFlyout
  if type(flyout) == "table" and type(flyout.IsShown) == "function" then
    local ok, shown = pcall(flyout.IsShown, flyout)
    return ok and shown == true
  end
  return false
end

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

local EVENTS = {
  "PLAYER_REGEN_DISABLED",
  "PLAYER_REGEN_ENABLED",
  "PLAYER_TARGET_CHANGED",
  "UNIT_TARGET",
  "UNIT_SPELLCAST_START",
  "UNIT_SPELLCAST_CHANNEL_START",
  "PLAYER_ENTERING_WORLD",
  "SPELL_FLYOUT_UPDATE",
  "ADDON_LOADED",
}

local function usable(candidate)
  return type(candidate) == "table"
end

local function resolveFrame(def)
  -- Guest frame first where a guest replaces the Blizzard frame
  -- (the objective tracker's KTF): presence-gated on the guest
  -- global, opacity only, never the guest's own show/hide API, so
  -- its visibility rules keep owning the frame. Absent or broken
  -- guests fall through to the Blizzard name exactly as before.
  if type(def.guestName) == "string" and type(def.guestGlobal) == "string" and type(def.guestAddon) == "string" then
    if _G[def.guestGlobal] ~= nil then
      local guest = _G[def.guestName]
      if usable(guest) then
        if type(ns.guests) == "table" and type(ns.guests.MarkUsed) == "function" then
          pcall(ns.guests.MarkUsed, def.guestAddon)
        end
        return guest
      end
    end
  end
  local candidate = _G[def.globalName]
  if not usable(candidate) then
    return nil
  end
  if def.id == "expbar" then
    local container = candidate.MainStatusTrackingBarContainer
    if usable(container) then
      return container
    end
  end
  return candidate
end

local function callMethod(object, name, ...)
  if type(object) ~= "table" then
    return false
  end
  local method = object[name]
  if type(method) ~= "function" then
    return false
  end
  local ok = pcall(method, object, ...)
  return ok
end

local function stateFor(def)
  local state = states[def.id]
  if state == nil then
    state = {
      def = def,
      frame = nil,
      hooked = false,
      hiddenByUs = false,
      alpha = 1,
      anim = nil,
      pendingHide = false,
    }
    states[def.id] = state
  end
  return state
end

local function currentAlpha(state)
  local candidate = state.frame
  if type(candidate) == "table" and type(candidate.GetAlpha) == "function" then
    local ok, alpha = pcall(candidate.GetAlpha, candidate)
    if ok and type(alpha) == "number" then
      return alpha
    end
  end
  return state.alpha
end

local function setAlpha(state, alpha)
  if callMethod(state.frame, "SetAlpha", alpha) then
    state.alpha = alpha
  end
end

local function frameShown(state)
  local candidate = state.frame
  if type(candidate) == "table" and type(candidate.IsShown) == "function" then
    local ok, shown = pcall(candidate.IsShown, candidate)
    if ok and type(shown) == "boolean" then
      return shown
    end
  end
  return nil
end

local function hideOurs(state)
  -- Blizzard can re-show a frame Conceal hid (a cast starting
  -- re-shows the cast bar); trust IsShown over the flag, so a
  -- re-applied hide lands again instead of being skipped.
  if state.hiddenByUs and frameShown(state) ~= true then
    return
  end
  if callMethod(state.frame, "Hide") then
    state.hiddenByUs = true
  end
end

local function showOurs(state)
  if state.hiddenByUs then
    if callMethod(state.frame, "Show") then
      state.hiddenByUs = false
    end
  end
end

-- The temporary fade driver: installed only while a fade runs,
-- removed the moment every element lands (the consumables
-- debounce shape). It advances Scene state, it never re-reads
-- game state: combat, target, and hover arrive by event.
local function driving()
  for _, state in pairs(states) do
    if state.anim ~= nil then
      return true
    end
  end
  return false
end

local function onUpdate(_, elapsed)
  if type(elapsed) ~= "number" then
    elapsed = 0
  end
  for _, state in pairs(states) do
    local anim = state.anim
    if anim ~= nil then
      local alpha = Logic.stepAlpha(anim.from, anim.to, anim.elapsed + elapsed, anim.dur)
      anim.elapsed = anim.elapsed + elapsed
      setAlpha(state, alpha)
      if alpha == anim.to then
        state.anim = nil
        if state.pendingHide then
          -- The minimap fade-then-hide lands only here, when the
          -- fade completes; a show decision clears the flag first.
          state.pendingHide = false
          hideOurs(state)
        end
      end
    end
  end
  if not driving() and frame ~= nil then
    frame:SetScript("OnUpdate", nil)
  end
end

local function ensureDriver()
  if frame ~= nil and driving() then
    frame:SetScript("OnUpdate", onUpdate)
  end
end

local function applyOne(state, o, ctx, instant)
  local candidate = state.frame
  if not usable(candidate) then
    return
  end
  local elCtx = {
    combat = ctx.combat,
    target = ctx.target,
    flyout = ctx.flyout,
    editMode = ctx.editMode,
    hover = hovered[state.def.id] == true,
  }
  local decision = Logic.decide(state.def, o, elCtx)
  if decision.mode == "off" then
    state.anim = nil
    state.pendingHide = false
    hideOurs(state)
    return
  end
  if decision.mode == "hidden" then
    -- Minimap at 0%: fade to 0 over fadeOut first, Hide() only
    -- when the fade lands (instantly when fadeOut is 0 or the
    -- opacity slider just moved). A show decision arriving
    -- mid-fade clears pendingHide below and cancels the hide.
    if state.hiddenByUs and frameShown(state) == false then
      state.anim = nil
      state.pendingHide = false
      return
    end
    showOurs(state)
    local cur = currentAlpha(state)
    state.alpha = cur
    local dur = instant == true and 0 or Logic.clampFade(o.fadeOut)
    if dur <= 0 or frame == nil then
      state.anim = nil
      state.pendingHide = false
      setAlpha(state, 0)
      hideOurs(state)
      return
    end
    if cur <= 0 then
      state.anim = nil
      state.pendingHide = false
      hideOurs(state)
      return
    end
    state.pendingHide = true
    state.anim = { from = cur, to = 0, dur = dur, elapsed = 0 }
    ensureDriver()
    return
  end
  state.pendingHide = false
  showOurs(state)
  local target = decision.alpha
  local cur = currentAlpha(state)
  state.alpha = cur
  if cur == target then
    state.anim = nil
    return
  end
  local dur = instant == true and 0 or Logic.clampFade(target > cur and o.fadeIn or o.fadeOut)
  if dur <= 0 or frame == nil then
    state.anim = nil
    setAlpha(state, target)
    return
  end
  state.anim = { from = cur, to = target, dur = dur, elapsed = 0 }
  ensureDriver()
end

local function context()
  return {
    combat = combat(),
    target = hasTarget(),
    flyout = flyoutOpen(),
    editMode = editMode,
  }
end

function Scan.applyAll(instant)
  if not active then
    return
  end
  local o = conceal.opts()
  local ctx = context()
  for _, def in ipairs(Logic.ELEMENTS) do
    applyOne(stateFor(def), o, ctx, instant)
  end
end

-- Live settings change: re-resolve first, because a load-on-demand
-- frame may have appeared since the last pass. instant (the opacity
-- slider) lands every element at its target alpha with no fade.
function Scan.applyOptions(instant)
  Scan.resolveAll()
  Scan.applyAll(instant)
end

-- One polled hover pass (the ticker and the tests call this): read
-- IsMouseOver() per element, presence-gated, into hovered; action
-- bars also count a shown spell flyout as hover, as decide() does.
-- Re-applies only when the hover set or the combat/target/flyout
-- context changed since the last tick, so a steady state never
-- restarts a running fade. Returns whether it re-applied.
function Scan.pollHover()
  if not active then
    return false
  end
  local changed = false
  local flyout = flyoutOpen()
  for _, def in ipairs(Logic.ELEMENTS) do
    local state = states[def.id]
    if state ~= nil and usable(state.frame) and type(state.frame.IsMouseOver) == "function" then
      local ok, over = pcall(state.frame.IsMouseOver, state.frame)
      local now = ok and over == true
      if def.kind == "actionbar" and flyout then
        now = true
      end
      if now ~= (hovered[def.id] == true) then
        changed = true
        if now then
          hovered[def.id] = true
        else
          hovered[def.id] = nil
        end
      end
    end
  end
  local ctx = context()
  if
    lastPollCtx == nil
    or ctx.combat ~= lastPollCtx.combat
    or ctx.target ~= lastPollCtx.target
    or ctx.flyout ~= lastPollCtx.flyout
  then
    changed = true
  end
  lastPollCtx = ctx
  if changed then
    Scan.applyAll()
  end
  return changed
end

local function startTicker()
  if ticker ~= nil then
    return
  end
  if type(C_Timer) ~= "table" or type(C_Timer.NewTicker) ~= "function" then
    return
  end
  local ok, created = pcall(C_Timer.NewTicker, 0.25, function()
    Scan.pollHover()
  end)
  if ok and created ~= nil then
    ticker = created
    lastPollCtx = context()
  end
end

local function stopTicker()
  if ticker ~= nil then
    if type(ticker.Cancel) == "function" then
      pcall(ticker.Cancel, ticker)
    end
    ticker = nil
  end
  lastPollCtx = nil
end

local function hookHover(state)
  if state.hooked or not usable(state.frame) then
    return
  end
  local candidate = state.frame
  if type(candidate.HookScript) ~= "function" then
    return
  end
  local id = state.def.id
  local okEnter = pcall(candidate.HookScript, candidate, "OnEnter", function()
    hovered[id] = true
    Scan.applyAll()
  end)
  local okLeave = pcall(candidate.HookScript, candidate, "OnLeave", function()
    hovered[id] = nil
    Scan.applyAll()
  end)
  if okEnter and okLeave then
    state.hooked = true
  end
end

function Scan.resolveAll()
  for _, def in ipairs(Logic.ELEMENTS) do
    local state = stateFor(def)
    local candidate = resolveFrame(def)
    if candidate ~= state.frame then
      state.frame = candidate
      hovered[def.id] = nil
      state.hooked = false
      state.hiddenByUs = false
      state.anim = nil
      state.pendingHide = false
      if usable(candidate) then
        state.alpha = currentAlpha(state)
      end
    end
    hookHover(state)
  end
end

local function restoreAll()
  for id in pairs(hovered) do
    hovered[id] = nil
  end
  for _, state in pairs(states) do
    if usable(state.frame) then
      state.anim = nil
      state.pendingHide = false
      setAlpha(state, 1)
      showOurs(state)
    end
  end
  if frame ~= nil then
    frame:SetScript("OnUpdate", nil)
  end
end

local function subscribeEditMode()
  if editSubscribed then
    return
  end
  if type(EventRegistry) ~= "table" or type(EventRegistry.RegisterCallback) ~= "function" then
    return
  end
  local okEnter = pcall(EventRegistry.RegisterCallback, EventRegistry, "EditMode.Enter", function()
    editMode = true
    Scan.applyAll()
  end)
  local okExit = pcall(EventRegistry.RegisterCallback, EventRegistry, "EditMode.Exit", function()
    editMode = false
    Scan.applyAll()
  end)
  if okEnter and okExit then
    editSubscribed = true
  end
end

local function onEvent(_, event, ...)
  if event == "UNIT_TARGET" or event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
    local unit = ...
    if unit ~= "player" then
      return
    end
  end
  if event == "ADDON_LOADED" or event == "PLAYER_ENTERING_WORLD" then
    Scan.resolveAll()
  end
  Scan.applyAll()
end
Scan.onEvent = onEvent

function Scan.setEnabled(on)
  if frame == nil then
    if type(CreateFrame) ~= "function" then
      return
    end
    frame = CreateFrame("Frame")
    Scan.frame = frame
    if usable(frame) and type(frame.SetScript) == "function" then
      frame:SetScript("OnEvent", onEvent)
    end
  end
  if on then
    active = true
    subscribeEditMode()
    for _, event in ipairs(EVENTS) do
      reg(event)
    end
    Scan.resolveAll()
    Scan.applyAll()
    startTicker()
  else
    active = false
    stopTicker()
    for _, event in ipairs(EVENTS) do
      unreg(event)
    end
    restoreAll()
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
  if usable(frame) and type(frame.SetScript) == "function" then
    frame:SetScript("OnEvent", onEvent)
  end
  Scan.setEnabled(conceal.opts().enabled)
end

Scan.frame = frame
