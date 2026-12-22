-- Incoming-BG: Gamepad.lua
-- Keeps the add-on out of the way of the game's gamepad interface.
--
-- 1. A tooltip of its own. The game's shared GameTooltip is also used by the
--    gamepad interface (button hints, automatic aura tooltips). Every value an
--    add-on leaves on it is "tainted" and can later block Blizzard's own code.
-- 2. The automatic aura tooltip. In gamepad mode the game pops up a tooltip
--    for each new buff or debuff (BuffFrame.lua). When any add-on has touched
--    that chain, reading the aura fails with "attempt to compare field
--    'auraInstanceID' (a secret number value, while execution tainted by
--    'IncCallout')" and the buff display stops updating. The game has a
--    setting for that tooltip; it is turned off while this add-on runs and
--    put back when you log out or turn the option off.
-- The add-on also no longer opens Blizzard's own pop-ups (StaticPopup), which
-- the gamepad interface tracks; see addonNamespace.Confirm in SettingsUI.lua.

local addonName, addonNamespace = ...

local Gamepad = {}
addonNamespace.Gamepad = Gamepad

-- ========== The add-on's own tooltip ==========
local tooltip = CreateFrame("GameTooltip", "IncCalloutTooltip", UIParent, "GameTooltipTemplate")
tooltip:SetFrameStrata("TOOLTIP")
tooltip:Hide()
addonNamespace.Tooltip = tooltip
function addonNamespace.TooltipHide() tooltip:Hide() end

-- True while the game shows its gamepad interface
function Gamepad.Active()
    if not (InputUtil and InputUtil.IsGamepadUIEnabled) then return false end
    local ok, on = pcall(InputUtil.IsGamepadUIEnabled)
    return ok and on == true
end

-- ========== The automatic aura tooltip ==========
local CVAR = "GamepadShowAutoAuraTooltip"

local function Read()
    if not (C_CVar and C_CVar.GetCVar) then return nil end
    local ok, v = pcall(C_CVar.GetCVar, CVAR)
    if ok and type(v) == "string" then return v end
    return nil   -- this game doesn't have the setting
end

local function Write(value)
    if InCombatLockdown() then return false end
    return (pcall(C_CVar.SetCVar, CVAR, value))
end

-- Puts the setting in line with the option. Out of combat only; the end of
-- combat calls it again.
function Gamepad.Apply()
    local db, opts = addonNamespace.DB, addonNamespace.IncDB
    if not (db and db.global and opts) then return end
    local now = Read()
    if now == nil then return end
    if opts.gamepadCompat ~= false then
        if now ~= "0" and Write("0") then db.global.savedAuraTooltip = now end
    elseif db.global.savedAuraTooltip ~= nil then
        if Write(db.global.savedAuraTooltip) then db.global.savedAuraTooltip = nil end
    end
end

-- The player's own value goes back in place when the add-on stops running
function Gamepad.Restore()
    local g = addonNamespace.DB and addonNamespace.DB.global
    if g and g.savedAuraTooltip ~= nil and pcall(C_CVar.SetCVar, CVAR, g.savedAuraTooltip) then
        g.savedAuraTooltip = nil
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_LOGOUT")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGOUT" then Gamepad.Restore() else Gamepad.Apply() end
end)
