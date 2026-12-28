-- Incoming-BG: Gamepad.lua
-- Keeps the add-on out of the way of the game's gamepad interface.
-- Everything in this file does nothing while the gamepad interface is off.
--
-- With the gamepad interface on, the game pops up a tooltip by itself for each
-- new buff or debuff (the aura tooltip queue in Blizzard's BuffFrame.lua). If
-- that code runs tainted by an add-on, it can't compare the aura's secret ID
-- and throws "attempt to compare field 'auraInstanceID' (a secret number
-- value, while execution tainted by 'IncCallout')". The game has a setting for
-- that tooltip, and the queue is skipped when it's off.

local addonName, addonNamespace = ...

local Gamepad = {}
addonNamespace.Gamepad = Gamepad

-- True while the game shows its gamepad interface. Always false on clients
-- that don't have one.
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
    local ok, done = pcall(C_CVar.SetCVar, CVAR, value)
    return ok and done ~= false
end

-- Puts the player's own value back, if it was changed
function Gamepad.Restore()
    local g = addonNamespace.DB and addonNamespace.DB.global
    if g and g.savedAuraTooltip ~= nil and Write(g.savedAuraTooltip) then
        g.savedAuraTooltip = nil
    end
end

-- Turns the tooltip off while the gamepad interface and the option are both
-- on, and puts the player's value back otherwise. Out of combat only; the end
-- of combat calls it again.
function Gamepad.Apply()
    local db, opts = addonNamespace.DB, addonNamespace.IncDB
    if not (db and db.global and opts) or InCombatLockdown() then return end
    if Gamepad.Active() and opts.gamepadCompat ~= false then
        local now = Read()
        if now ~= nil and now ~= "0" and Write("0") then db.global.savedAuraTooltip = now end
    else
        Gamepad.Restore()
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_LOGOUT")
-- Switching between the gamepad and the mouse and keyboard interface. Clients
-- without a gamepad interface don't know this event.
pcall(events.RegisterEvent, events, "INPUT_DEVICE_INTERFACE_TRANSITION")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGOUT" then
        Gamepad.Restore()
    elseif event == "INPUT_DEVICE_INTERFACE_TRANSITION" then
        C_Timer.After(0, Gamepad.Apply)   -- once the switch is done
    else
        Gamepad.Apply()
    end
end)
