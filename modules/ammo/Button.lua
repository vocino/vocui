local _, ns = ...
local ammo = ns.ammo
local Button = {}
ammo.Button = Button

-- The manual path: a "Fill Ammo" button on the vendor window,
-- top-right under the close button, built on Blizzard's own button
-- template so it reads as part of the window. The automatic
-- MERCHANT_SHOW refill stays; the button runs the same attempt with
-- the manual voice, so a press always answers in chat with the
-- bought total or the reason, which also names why an automatic
-- visit bought nothing. Hunters only, like the module: no hunter,
-- no button. Parented to MerchantFrame, so it shows and hides with
-- the window and never outlives it.

Button.NAME = "VocUIFillAmmo"
Button.TEXT = "Fill Ammo"
Button.WIDTH = 96
Button.HEIGHT = 22

local button = nil

-- The click: the refill with its manual voice. Stock buttons play
-- nothing until hooked, so the press opens with the open sound and
-- the chat line reports what happened.
local function onClick()
  ns.play("open")
  ammo.Scan.refresh(true)
end

local function tooltip()
  if type(GameTooltip) ~= "table" then
    return false
  end
  if type(GameTooltip.SetOwner) ~= "function" then
    return false
  end
  if type(GameTooltip.SetText) ~= "function" or type(GameTooltip.AddLine) ~= "function" then
    return false
  end
  if type(GameTooltip.Show) ~= "function" then
    return false
  end
  return true
end

local function onEnter(frame)
  if type(IsMouseButtonDown) == "function" and IsMouseButtonDown() then
    return
  end
  if not tooltip() then
    return
  end
  GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
  local r, g, b = ns.rgb(ns.COLORS.gold)
  GameTooltip:SetText(Button.TEXT, r, g, b)
  GameTooltip:AddLine("buy arrows or bullets for the free quiver and pouch slots", 1, 1, 1)
  GameTooltip:Show()
end

local function onLeave()
  if type(GameTooltip) ~= "table" then
    return
  end
  if type(GameTooltip.Hide) ~= "function" then
    return
  end
  GameTooltip:Hide()
end

-- Build once, where the vendor window lives. Blizzard's merchant
-- UI can load on demand, so MerchantFrame may not exist at our own
-- init; the merchant event retries (see Scan), and a missing frame
-- is a quiet no-button, never an error.
function Button.init()
  if button ~= nil then
    return
  end
  if not ammo.isHunter() then
    return
  end
  if type(CreateFrame) ~= "function" then
    return
  end
  if type(MerchantFrame) ~= "table" then
    return
  end
  local ok, created = pcall(CreateFrame, "Button", Button.NAME, MerchantFrame, "UIPanelButtonTemplate")
  if not ok or created == nil then
    return
  end
  button = created
  Button.button = button
  button:SetSize(Button.WIDTH, Button.HEIGHT)
  button:SetText(Button.TEXT)
  button:SetPoint("TOPRIGHT", MerchantFrame, "TOPRIGHT", -10, -40)
  button:SetScript("OnClick", onClick)
  button:SetScript("OnEnter", onEnter)
  button:SetScript("OnLeave", onLeave)
  Button.setEnabled(ammo.opts().enabled)
end

-- The toggle starts and stops the button with the merchant watch.
function Button.setEnabled(on)
  if button == nil then
    return
  end
  button:SetShown(on == true)
end
