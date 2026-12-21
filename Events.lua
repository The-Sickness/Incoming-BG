-- Incoming-BG: Events.lua
-- Event handling, startup and slash commands. Loads last.

local addonName, addonNamespace = ...
local T, TF = addonNamespace.T, addonNamespace.TF   -- translations
local S = addonNamespace.S

local APP_NAME = S.APP_NAME
local AceConfigDialog = S.AceConfigDialog
local AceConfigRegistry = S.AceConfigRegistry
local AceDB = S.AceDB
local AceDBOptions = S.AceDBOptions
local ApplyAllAppearance = S.ApplyAllAppearance
local ApplyButtonColor = S.ApplyButtonColor
local ApplyFontSettings = S.ApplyFontSettings
local ApplyMinimapVisibility = S.ApplyMinimapVisibility
local BGMap = S.BGMap
local BasePicker = S.BasePicker
local CHAT_TAG = S.CHAT_TAG
local ClearAllHealerMarks = S.ClearAllHealerMarks
local ICON_NAME = S.ICON_NAME
local IncCallout = S.IncCallout
local IsInArena = S.IsInArena
local IsInBattleground = S.IsInBattleground
local IsInPvP = S.IsInPvP
local LocalAlert = S.LocalAlert
local LDBIcon = S.LDBIcon
local OnProfileChanged = S.OnProfileChanged
local RebuildHealerCache = S.RebuildHealerCache
local RebuildMacros = S.RebuildMacros
local RefreshAllHealerMarks = S.RefreshAllHealerMarks
local SetHealerMarking = S.SetHealerMarking
local Stats = S.Stats
local ToggleMainWindow = S.ToggleMainWindow
local UpdateLocationLabel = S.UpdateLocationLabel
local WhatsNew = S.WhatsNew
local buttons = S.buttons
local defaults = S.defaults
local ldbObject = S.ldbObject
local options = S.options

local rosterPending      = false
local rosterUpdateQueued = false
local showWindowPending  = false

local function ProcessRosterUpdate()
    rosterUpdateQueued = false
    if InCombatLockdown() then
        rosterPending = true
        RefreshAllHealerMarks()
        return
    end
    rosterPending = false
    RebuildHealerCache()
    RebuildMacros()
    RefreshAllHealerMarks()
end

local handlers = {}

-- ============================================================
-- Queue pop alert
-- When a battleground or arena queue pops, play a loud sound on the Master
-- channel (it plays even with game sounds turned down) and flash the taskbar
-- icon if WoW is in the background. If the popup is still waiting after 20
-- seconds, it reminds you once.
-- ============================================================

local queueWasReady = {}   -- queue index -> true while its popup is up
local QUEUE_SOUND    = SOUNDKIT and (SOUNDKIT.READY_CHECK or SOUNDKIT.PVP_THROUGH_QUEUE) or 8960
local QUEUE_REMINDER = 20

local function QueueStatus(index)
    local ok, status = pcall(GetBattlefieldStatus, index)
    if ok and type(status) == "string" then return status end
    return nil
end

local function QueuePopAlert(index)
    local opts = addonNamespace.IncDB
    if not opts or opts.queuePopAlert == false then return end
    pcall(PlaySound, QUEUE_SOUND, "Master")
    if opts.queuePopFlash ~= false and FlashClientIcon then pcall(FlashClientIcon) end
    C_Timer.After(QUEUE_REMINDER, function()
        if queueWasReady[index] and QueueStatus(index) == "confirm" then
            pcall(PlaySound, QUEUE_SOUND, "Master")
            if opts.queuePopFlash ~= false and FlashClientIcon then pcall(FlashClientIcon) end
        end
    end)
end

function handlers.UPDATE_BATTLEFIELD_STATUS(index)
    if type(index) ~= "number" then return end
    local ready = (QueueStatus(index) == "confirm")
    if ready and not queueWasReady[index] then
        queueWasReady[index] = true
        QueuePopAlert(index)
    elseif not ready then
        queueWasReady[index] = nil
    end
end

-- ============================================================
-- Gates opening warning
-- When the start countdown begins in a battleground or arena, a sound and a
-- warning 10 seconds before the gates open, and again when they open.
-- ============================================================

local gateTimers = {}
local GATE_WARN_AT = 10

local function CancelGateTimers()
    for _, t in ipairs(gateTimers) do t:Cancel() end
    wipe(gateTimers)
end

local function GateWarning(text, sound)
    if not IsInPvP() then return end
    LocalAlert(text, 1, 0.82, 0, sound)
end

function handlers.START_TIMER(timerType, timeRemaining)
    local opts = addonNamespace.IncDB
    if not opts or opts.gatesWarning == false or not IsInPvP() then return end
    if type(timeRemaining) ~= "number" or (issecretvalue and issecretvalue(timeRemaining)) then return end
    if timeRemaining <= 0 then return end
    -- The countdown can be sent again while it runs, so always start fresh
    CancelGateTimers()
    if not (C_Timer and C_Timer.NewTimer) then return end
    if timeRemaining > GATE_WARN_AT then
        gateTimers[#gateTimers + 1] = C_Timer.NewTimer(timeRemaining - GATE_WARN_AT, function()
            GateWarning(T("Gates open in 10 seconds!"), SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
        end)
    end
    gateTimers[#gateTimers + 1] = C_Timer.NewTimer(timeRemaining, function()
        GateWarning(T("Gates are open. Go!"), SOUNDKIT and SOUNDKIT.READY_CHECK or 8960)
    end)
end


function handlers.ADDON_LOADED(loadedName)
    if loadedName ~= addonName then return end

    -- Nothing saved yet means a new install: they get the setup window
    -- instead of What's New
    addonNamespace.freshInstall = (type(IncCalloutDB) ~= "table") or (next(IncCalloutDB) == nil)
    addonNamespace.SetDatabase(AceDB:New("IncCalloutDB", defaults, true))

    addonNamespace.DB.RegisterCallback(addonNamespace, "OnProfileChanged", OnProfileChanged)
    addonNamespace.DB.RegisterCallback(addonNamespace, "OnProfileCopied",  OnProfileChanged)
    addonNamespace.DB.RegisterCallback(addonNamespace, "OnProfileReset",   OnProfileChanged)

    -- Profiles tab (needs AceDBOptions-3.0 embedded in the addon's libs)
    if AceDBOptions then
        local profiles = AceDBOptions:GetOptionsTable(addonNamespace.DB)
        profiles.order = 99
        options.args.profiles = profiles
        AceConfigRegistry:NotifyChange(APP_NAME)
    end

    LDBIcon:Register(ICON_NAME, ldbObject, addonNamespace.IncDB.minimap)
    ApplyMinimapVisibility()

    -- The game's Settings gets a short page with a button that opens
    -- Incoming-BG's own settings window. If that can't be made, the old
    -- full pages go there instead.
    local ui = addonNamespace.SettingsUI
    local okLauncher, launcherID = false, nil
    if ui and ui.RegisterLauncher then okLauncher, launcherID = pcall(ui.RegisterLauncher) end
    if okLauncher then
        if launcherID ~= nil then addonNamespace.SetSettingsCategory(launcherID) end
    else
        local _, categoryID = AceConfigDialog:AddToBlizOptions(APP_NAME, APP_NAME)
        if categoryID ~= nil then addonNamespace.SetSettingsCategory(categoryID) end
    end

    ApplyAllAppearance()
    BGMap.Init()
end

-- True when the main window should open by itself where you are
local function ShouldAutoShow()
    if not addonNamespace.IncDB then return false end
    if addonNamespace.IncDB.rememberClosed and addonNamespace.IncDB.userClosed then return false end
    -- The Tactical Grid stands in for the main window when that option is on
    local grid = addonNamespace.S.BaseGrid
    if addonNamespace.IncDB.windowStyle == "grid" and grid and grid.IsShown and grid.IsShown() then return false end
    if IsInBattleground() then return addonNamespace.IncDB.autoShowBG ~= false end
    if IsInArena() then return addonNamespace.IncDB.autoShowArena ~= false end
    return false
end

function handlers.PLAYER_LOGIN()
    Stats.Migrate()
    Stats.RebuildCharacterList()
    RebuildHealerCache()
    RebuildMacros()
    if not InCombatLockdown() then RequestRatedInfo() end
    Stats.RequestRefresh(2)
end

function handlers.PLAYER_ENTERING_WORLD()
    -- Reapply fonts once more after the client has settled, as a cold start safety net
    C_Timer.After(1, ApplyFontSettings)
    addonNamespace.ResetPlateWarning()
    addonNamespace.ResetFlagSeen()
    Stats.OnEnteringWorld()
    -- A new install gets the setup window; What's New waits until it's done
    local setupPending = addonNamespace.Setup and addonNamespace.Setup.Check()
    if not setupPending then WhatsNew.Check() end
    ClearAllHealerMarks()
    if ShouldAutoShow() then
        if InCombatLockdown() then
            showWindowPending = true
        else
            IncCallout:Show()
        end
    end
    if addonNamespace.IncDB and addonNamespace.IncDB.autoMarkHealers and IsInPvP() then
        SetHealerMarking(true)
    end
    ApplyAllAppearance()
    RebuildHealerCache()
    RebuildMacros()
    if not InCombatLockdown() then RequestRatedInfo() end
    Stats.RequestRefresh(2)
end

function handlers.PLAYER_LEAVING_WORLD()
    CancelGateTimers()
    SetHealerMarking(false)
    BasePicker.Close()
    Stats.OnLeavingWorld()
    showWindowPending = false
    if not InCombatLockdown() then IncCallout:Hide() end
end

function handlers.PLAYER_REGEN_ENABLED()
    if rosterPending then RebuildHealerCache() rosterPending = false end
    RebuildMacros()   -- also catches flag spawns and random message rolls from combat
    if addonNamespace.IsAppearancePending() then ApplyAllAppearance() end
    if showWindowPending then
        showWindowPending = false
        if ShouldAutoShow() then IncCallout:Show() end
    end
    if Stats.IsSaveDeferred() then Stats.RequestRefresh(1) end
end

local function OnZoneChanged()
    if InCombatLockdown() then
        UpdateLocationLabel()  -- shows T("Outdated") until combat ends
    else
        RebuildMacros()
    end
end

handlers.ZONE_CHANGED         = OnZoneChanged
handlers.ZONE_CHANGED_INDOORS = OnZoneChanged

-- Map markers can load a moment after zoning in. Fill the base list as soon
-- as they appear, but only while it's still empty so normal base captures
-- don't trigger constant rebuilds.
function handlers.AREA_POIS_UPDATED()
    if not InCombatLockdown() and IsInBattleground() and BasePicker.Count() == 0 then
        RebuildMacros()
    end
end

function handlers.ZONE_CHANGED_NEW_AREA()
    OnZoneChanged()
    Stats.RequestRefresh(2)
end

function handlers.GROUP_ROSTER_UPDATE()
    -- Roster events arrive in bursts in battlegrounds, so handle them once per half second
    if rosterUpdateQueued then return end
    rosterUpdateQueued = true
    C_Timer.After(0.5, ProcessRosterUpdate)
end

-- Auto release: battlegrounds only, and never when you have a self rez to use
local function HasSelfRez()
    if C_DeathInfo and C_DeathInfo.GetSelfResurrectOptions then
        local ok, opts = pcall(C_DeathInfo.GetSelfResurrectOptions)
        if ok and type(opts) == "table" and #opts > 0 then return true end
    end
    if HasSoulstone then
        local ok, stone = pcall(HasSoulstone)
        if ok and stone then return true end
    end
    return false
end

function handlers.PLAYER_DEAD()
    if not (addonNamespace.IncDB and addonNamespace.IncDB.autoRelease) or not IsInBattleground() then return end
    if HasSelfRez() then
        print(CHAT_TAG .. T("Auto Release skipped: you have a self rez available."))
        return
    end
    C_Timer.After(0.3, function()
        if not IsInBattleground() then return end
        if not UnitIsDead("player") or UnitIsGhost("player") then return end
        if HasSelfRez() then return end
        pcall(RepopMe)
    end)
end

function handlers.UPDATE_BATTLEFIELD_SCORE()
    Stats.OnScoreUpdate()
end

function handlers.PVP_MATCH_COMPLETE(winner, duration)
    pcall(Stats.OnMatchComplete, winner, duration)
end

local function OnRatedStatsChanged()
    Stats.RequestRefresh(1)
end

handlers.PVP_RATED_STATS_UPDATE      = OnRatedStatsChanged
handlers.PVP_REWARDS_UPDATE          = OnRatedStatsChanged
handlers.WEEKLY_REWARDS_UPDATE       = OnRatedStatsChanged
handlers.ACTIVE_TALENT_GROUP_CHANGED = OnRatedStatsChanged

function handlers.CURRENCY_DISPLAY_UPDATE(currencyType, quantity, quantityChange)
    -- Honor gains feed the session and match history
    Stats.OnCurrencyChanged(currencyType, quantity, quantityChange)
    -- Currency events fire constantly; only refresh while the stats window is open
    if Stats.frame:IsShown() then
        Stats.RequestRefresh(1)
    end
end

function handlers.HONOR_XP_UPDATE()
    if Stats.frame:IsShown() then
        Stats.RequestRefresh(1)
    end
end

local eventFrame = CreateFrame("Frame")
for event in pairs(handlers) do
    eventFrame:RegisterEvent(event)
end
eventFrame:SetScript("OnEvent", function(_, event, ...)
    local handler = handlers[event]
    if handler then handler(...) end
end)

-- Button hover recolor safety net (restores the flat button look after clicks)
C_Timer.After(0, function()
    for i = 1, #buttons do
        buttons[i]:HookScript("PostClick", function()
            if not InCombatLockdown() then ApplyButtonColor() end
        end)
    end
end)

-- Slash commands

SLASH_INC1 = "/inc"
SlashCmdList["INC"] = function(msg)
    msg = string.lower(strtrim(msg or ""))
    if msg == "config" or msg == "settings" or msg == "options" or msg == "opt" then
        S.OpenSettings()
    elseif msg == "report" then
        -- Everything needed to look into a problem, ready to copy
        if addonNamespace.Report then addonNamespace.Report.Show() end
    elseif msg == "setup" then
        if addonNamespace.Setup then addonNamespace.Setup.Show() end
    elseif msg == "debug" then
        -- What the game reports for each base on this map
        if S.BGMap and S.BGMap.DebugBases then S.BGMap.DebugBases() end
    else
        ToggleMainWindow()
    end
end

SLASH_INCNEW1 = "/incnew"
SlashCmdList["INCNEW"] = function()
    addonNamespace.WhatsNew.Show()
end

SLASH_INCSTATS1 = "/incstats"
SlashCmdList["INCSTATS"] = function() if IncomingBG_ToggleStats then IncomingBG_ToggleStats() end end

SLASH_INCSUMMARY1 = "/incsummary"
SlashCmdList["INCSUMMARY"] = function()
    Stats.ShowLastSummary()
end

SLASH_INCFLAGS1 = "/incflags"
SlashCmdList["INCFLAGS"] = function()
    BGMap.DebugFlags()
end

SLASH_INCMAP1 = "/incmap"
SlashCmdList["INCMAP"] = function(msg)
    msg = string.lower(strtrim(msg or ""))
    local cmd, arg = msg:match("^(%S+)%s*(%S*)")
    if cmd == "preview" or cmd == "test" then
        -- /incmap preview [ab | wsg | ssm | bases | flags | carts]
        if arg and arg ~= "" then BGMap.Preview(true, arg) else BGMap.Preview() end
    else
        BGMap.Toggle()
    end
end

SLASH_INCOMINGBGMSG1 = "/incmsg"
SlashCmdList["INCOMINGBGMSG"] = function()
    print(CHAT_TAG .. T("Use the Share button on the Incoming-BG window to tell your team about the addon."))
end
