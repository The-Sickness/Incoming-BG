-- Incoming-BG
-- Made by Sharpedge_Gaming
-- v12.0.3

local addonName, addonNamespace = ...

-- Saved profile table (AceDB profile). Kept local so it never collides with
-- another addon's globals. The other files read it as addonNamespace.IncDB.
local IncDB

-- Values the addon's other files share. Each file adds what it provides to
-- this table at its end, and later files copy what they need at their top.
addonNamespace.S = {}

-- Which game this is. WoW Forever reports its own project ID (Camelot);
-- everything else this addon loads on is Retail.
addonNamespace.S.IS_FOREVER = (WOW_PROJECT_CAMELOT ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT) and true or false

-- Forward declarations, filled in further down the file
local RebuildMacros
local BGMap = {}

-- Libraries
local LibStub           = LibStub
local AceDB             = LibStub:GetLibrary("AceDB-3.0")
local AceConfig         = LibStub:GetLibrary("AceConfig-3.0")
local AceConfigDialog   = LibStub:GetLibrary("AceConfigDialog-3.0")
local AceConfigRegistry = LibStub:GetLibrary("AceConfigRegistry-3.0")
local LDB               = LibStub:GetLibrary("LibDataBroker-1.1")
local LDBIcon           = LibStub:GetLibrary("LibDBIcon-1.0")
local LSM               = LibStub:GetLibrary("LibSharedMedia-3.0")
-- Optional: adds the Profiles tab when AceDBOptions-3.0 is embedded
local AceDBOptions      = LibStub:GetLibrary("AceDBOptions-3.0", true)
LSM:Register("statusbar", "Blizzard", "Interface\\TargetingFrame\\UI-StatusBar")

local APP_NAME       = "Incoming-BG"
local ICON_NAME      = "IncCallout"
local CHAT_TAG       = "|cffff9900[Incoming-BG]|r "
local MAX_CHAT_BYTES = 255

local CONQUEST_CURRENCY_ID = (Constants and Constants.CurrencyConsts and Constants.CurrencyConsts.CONQUEST_CURRENCY_ID) or 1602
local HONOR_CURRENCY_ID    = 1792
local SOLO_SHUFFLE_INDEX   = 7
local SOLO_RBG_INDEX       = 9

local db  -- AceDB object, created on ADDON_LOADED

-- The saved settings are replaced when the profile changes, so the other files
-- never keep their own copy. They read addonNamespace.IncDB (the profile) and
-- addonNamespace.DB (the AceDB object), and only these two functions change them.
-- Window Style replaced two Base Grid switches. Profiles that used them
-- keep the same behavior: grid on and replacing the main window becomes
-- "grid", grid on next to the main window becomes "both".
local function MigrateWindowStyle(profile)
    if not profile or rawget(profile, "windowStyle") ~= nil then return end
    local gridOn = rawget(profile, "baseGrid")
    if gridOn then
        local replace = rawget(profile, "gridReplaceMain")
        profile.windowStyle = (replace == false) and "both" or "grid"
        profile.gridPromptAnswered = true   -- they already chose the grid
    end
    profile.baseGrid = nil
    profile.gridReplaceMain = nil
end

function addonNamespace.SyncProfile()
    IncDB = db and db.profile or nil
    MigrateWindowStyle(IncDB)
    -- The carrier trinket was removed: clear its setting and saved log
    if IncDB then IncDB.enemyTrinketSide = nil end
    local log = db and db.global and rawget(db.global, "enemyPanelLog")
    if type(log) == "table" then
        log.trinkets, log.lastTrinket, log.trinketCount, log.fullLog = nil, nil, nil, nil
    end
    addonNamespace.IncDB = IncDB
    addonNamespace.db = IncDB   -- older name, kept for anything that still uses it
end

function addonNamespace.SetDatabase(newDB)
    db = newDB
    addonNamespace.DB = db
    addonNamespace.SyncProfile()
end

local defaults = {
    profile = {
        buttonColor      = { r = 1, g = 0, b = 0, a = 1 },
        fontColor        = { r = 1, g = 1, b = 1, a = 1 },
        logoColor        = { r = 1, g = 1, b = 1, a = 1 },
        font             = "Friz Quadrata TT",
        fontSize         = 14,
        statusbarTexture = "Blizzard",
        selectedBorderIndex = 1,
        selectedColorIndex  = 1,
        selectedLogo     = "None",
        scale            = 1,
        isLocked         = false,
        pickerSide       = "auto",
        bgMap            = { enabled = true, width = 320, alpha = 1, locked = false, showBases = true, showHealers = true, showCalls = true, clickMarks = true, showFlags = true, showBaseNames = true, showWinTimer = true, showObjectives = true },
        enemySpecLabels  = true,
        minimap          = { hide = false, minimapPos = 45 },

        -- Window behavior
        autoShowBG       = true,
        autoShowArena    = true,
        rememberClosed   = false,
        compactMode      = false,
        hiddenButtons    = {},   -- button id -> true when the player hid it
        buttonsOnly      = false, -- no box, border, text or close button: just the buttons
        showButtonTooltips = true,

        -- Tactical Grid: a row of calls for every spot on the map
        -- Which window you use: "classic" (main window everywhere), "grid"
        -- (the Tactical Grid on maps that have one, the main window elsewhere,
        -- never both) or "both" (the grid and the main window together)
        windowStyle        = "classic",
        gridPromptAnswered = false,   -- the one time Tactical Grid choice in What's New
        gridShortCalls   = false,  -- short base names in grid calls: BS instead of Blacksmith
        gridTypeColors   = true,   -- grid buttons colored by call type
        gridPreviewMap   = "Arathi Basin",
        gridMore         = false,  -- the extra Rogue, Stealth, Def and Leaving line under each row
        gridScale        = 1,
        gridTimers       = true,   -- the objective timer line: rez waves, flags, assault stacks, siege engine
        gridCollapsed    = {},     -- map name -> section name -> true when folded up
        premadeMode      = false,
        premadeSaved     = nil,    -- settings Pre-made Mode changed, put back when it's turned off
        gridLocked       = false,
        gridPos          = nil,    -- { point, x, y }
        pickerTipShown   = false,  -- the one time Base Picker tip

        -- End of match summary
        matchSummary     = true,
        summaryBG        = true,
        summaryArena     = true,
        summaryAutoClose = 30,

        -- PvP Stats window
        statsStartPage   = "overview",  -- "overview" or "match"
        statsLiveRefresh = 3,           -- seconds between live scoreboard updates
        statsKeepMatches = 50,          -- full scoreboards kept per character
        autoRelease      = false,
        userClosed       = false,
        adaptButtons     = true,
        autoMarkHealers  = false,
        randomMessages   = false,

        -- Alerts and readouts
        baseAlerts         = true,
        baseAlertsOnlyOurs = true,
        baseAlertSound     = true,
        callNearAlert      = true,
        alertSounds        = true,     -- master switch for every alert sound
        alertScale         = 1,
        alertPos           = nil,      -- { point, x, y }
        showRezTimer       = true,
        showBasesToWin     = true,
        showFlagTimers     = true,
        queuePopAlert      = true,
        queuePopFlash      = true,
        gatesWarning       = true,
        showCarrierInfo    = true,

        -- Enemy Team panel
        enemyPanel         = false,
        enemyPanelLocked   = false,
        enemyPanelHealth   = true,
        enemyPanelKeepHealth  = true,
        enemyPanelAllyTargets = true,
        enemyPanelTagHealer   = true,
        enemyHealerMsg        = "Enemy healer: %s! Kill the healer!",
        enemyKillMsg          = "Kill %s!",
        enemyPanelSpec     = true,
        enemyPanelGuessHealers = true,     -- flag likely healers from scoreboard healing done
        enemyPlateMarks        = true,     -- healer icon over enemy healers' nameplates
        enemyPanelHealthColor  = "class",  -- "class" or "health"
        settingsArt            = true,     -- faction art in the settings window
        enemyPanelRows     = 15,
        enemyPanelScale    = 1,

        sendMoreIndex     = 1,
        incIndex          = 1,
        allClearIndex     = 1,
        buffRequestIndex  = 1,
        healRequestIndex  = 1,
        efcRequestIndex   = 1,
        fcRequestIndex    = 1,
        gridIncIndex      = 1,
        gridHelpIndex     = 1,
        gridSafeIndex     = 1,
        gridOmwIndex      = 1,
        gridFlagIncIndex  = 1,
        gridEfcIndex      = 1,
        gridFcIndex       = 1,
        gridRogueIndex    = 1,
        gridStealthIndex  = 1,
        gridDefIndex      = 1,
        gridLeavingIndex  = 1,
        arenaGoIndex      = 1,
        arenaSwapIndex    = 1,
        arenaCCIndex      = 1,
        arenaTrinketIndex = 1,
        arenaDrinkIndex   = 1,
        customMessages = {
            sendMore     = "",
            inc          = "",
            allClear     = "",
            buffRequest  = "",
            healRequest  = "",
            efcRequest   = "",
            fcRequest    = "",
            gridInc      = "",
            gridHelp     = "",
            gridSafe     = "",
            gridOmw      = "",
            gridFlagInc  = "",
            gridEfc      = "",
            gridFc       = "",
            gridRogue    = "",
            gridStealth  = "",
            gridDef      = "",
            gridLeaving  = "",
            arenaGo      = "",
            arenaSwap    = "",
            arenaCC      = "",
            arenaTrinket = "",
            arenaDrink   = "",
        },
    },
    global = {
        showWhatsNew = true,
        updateNotice = true,       -- popup when a newer Incoming-BG is out
        characters = {},
    },
}

-- Helpers

-- Cuts a string to a byte limit without splitting a multibyte character
local function Utf8Truncate(s, maxBytes)
    if #s <= maxBytes then return s end
    local out, len = {}, 0
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if len + #ch > maxBytes then break end
        out[#out + 1] = ch
        len = len + #ch
    end
    return table.concat(out)
end

local function IsInPvP()
    local inInstance, instanceType = IsInInstance()
    return inInstance and (instanceType == "pvp" or instanceType == "arena")
end

local function IsInBattleground()
    local inInstance, instanceType = IsInInstance()
    return inInstance and instanceType == "pvp"
end

local function IsInArena()
    local inInstance, instanceType = IsInInstance()
    return inInstance and instanceType == "arena"
end

local function IsSecretValue(v)
    return issecretvalue and issecretvalue(v) or false
end

-- Button Tooltips off (Window settings) hides every tooltip on the main
-- window and the Tactical Grid
-- The friendly player nameplate setting. Midnight no longer answers to the
-- old name (nameplateShowFriends), so this finds whichever one this game
-- version has: known names first, then any nameplate setting for friendly
-- players in the game's own list.
local friendlyPlateCVar
local function FriendlyPlateCVar()
    if friendlyPlateCVar then return friendlyPlateCVar end
    local function Exists(name)
        local ok, v = pcall(GetCVar, name)
        return ok and v ~= nil
    end
    for _, name in ipairs({ "nameplateShowFriends", "nameplateShowFriendlyPlayers", "nameplateShowFriendlyPlayer" }) do
        if Exists(name) then friendlyPlateCVar = name return name end
    end
    if C_Console and C_Console.GetAllCommands then
        local ok, list = pcall(C_Console.GetAllCommands)
        if ok and type(list) == "table" then
            for _, c in ipairs(list) do
                local name = type(c) == "table" and c.command
                if type(name) == "string" then
                    local low = name:lower()
                    if low:find("^nameplateshowfriend") and not low:find("npc") and not low:find("pet")
                        and not low:find("guardian") and not low:find("totem") and not low:find("minion")
                        and not low:find("buff") and not low:find("debuff") and Exists(name) then
                        friendlyPlateCVar = name
                        return name
                    end
                end
            end
        end
    end
    return nil   -- not cached, so it looks again next time
end

local function TipsOff()
    return IncDB ~= nil and IncDB.showButtonTooltips == false
end

-- Local only alerts: a center screen warning and an optional sound.
-- Nothing here is sent to anyone else.
--
-- These use Incoming-BG's own frame, never Blizzard's raid warning frame.
-- Writing into that frame marks it as touched by an addon, and on Midnight
-- the next real raid warning then errors inside Blizzard's code ("attempt to
-- perform arithmetic on a secret number value, tainted by IncCallout").
local alertFrame
local ALERT_LINES, ALERT_HOLD, ALERT_FADE = 3, 4, 1.5
local ALERT_DEFAULT_Y = -170   -- where raid warnings show

-- Size and spot come from the settings: Alert Size, Move Alerts
local function PlaceAlertFrame(f)
    local o = IncDB
    f:ClearAllPoints()
    local pos = o and o.alertPos
    if type(pos) == "table" and pos[1] then
        f:SetPoint(pos[1], UIParent, pos[1], pos[2] or 0, pos[3] or 0)
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, ALERT_DEFAULT_Y)
    end
    local scale = o and tonumber(o.alertScale) or 1
    if scale < 0.5 or scale > 2.5 then scale = 1 end
    f:SetScale(scale)
end

local function AlertFrame()
    if alertFrame then return alertFrame end
    local f = CreateFrame("Frame", "IncCalloutAlertFrame", UIParent)
    f:SetSize(800, 100)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(false)
    f.lines = {}
    for i = 1, ALERT_LINES do
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
        fs:SetPoint("TOP", f, "TOP", 0, -(i - 1) * 32)
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(2, -2)
        fs:Hide()
        f.lines[i] = { fs = fs, shownAt = 0 }
    end

    -- Shown only while moving: a box to drag, with a hint
    f.mover = f:CreateTexture(nil, "BACKGROUND")
    f.mover:SetAllPoints()
    f.mover:SetColorTexture(0.1, 0.4, 0.9, 0.35)
    f.mover:Hide()
    f.moverText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.moverText:SetPoint("BOTTOM", f, "BOTTOM", 0, 6)
    f.moverText:SetText("Drag to move Incoming-BG alerts. Right click when done.")
    f.moverText:Hide()
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) if self.moving then self:StartMoving() end end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if not IncDB then return end
        -- Save it centered on the top edge so a new size grows evenly
        local x, top = self:GetCenter(), self:GetTop()
        local px, ptop = UIParent:GetCenter(), UIParent:GetTop()
        if x and top and px and ptop then
            IncDB.alertPos = { "TOP", math.floor(x - px + 0.5), math.floor(top - ptop + 0.5) }
        end
        PlaceAlertFrame(self)
    end)
    f:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" and self.moving and addonNamespace.S.AlertMove then
            addonNamespace.S.AlertMove(false)
        end
    end)

    f:SetScript("OnUpdate", function(self)
        local now = GetTime()
        local any = false
        for _, line in ipairs(self.lines) do
            if line.fs:IsShown() then
                local age = now - line.shownAt
                if age >= ALERT_HOLD + ALERT_FADE and not self.moving then
                    line.fs:Hide()
                else
                    any = true
                    local alpha = (age <= ALERT_HOLD or self.moving) and 1 or (1 - (age - ALERT_HOLD) / ALERT_FADE)
                    line.fs:SetAlpha(alpha)
                end
            end
        end
        if not any and not self.moving then self:Hide() end
    end)
    PlaceAlertFrame(f)
    f:Hide()
    alertFrame = f
    return f
end

local function LocalAlert(text, r, g, b, soundKit)
    pcall(function()
        local f = AlertFrame()
        local lines = f.lines
        -- Newest on top: move the others down one, dropping the oldest
        for i = ALERT_LINES, 2, -1 do
            local from, to = lines[i - 1], lines[i]
            to.fs:SetText(from.fs:GetText())
            to.fs:SetTextColor(from.fs:GetTextColor())
            to.shownAt = from.shownAt
            to.fs:SetShown(from.fs:IsShown())
        end
        local top = lines[1]
        top.fs:SetText(text)
        top.fs:SetTextColor(r or 1, g or 0.3, b or 0.3)
        top.fs:SetAlpha(1)
        top.shownAt = GetTime()
        top.fs:Show()
        f:Show()
    end)
    -- Alert Sounds off mutes every alert sound at once
    if soundKit and not (IncDB and IncDB.alertSounds == false) then
        pcall(PlaySound, soundKit, "Master")
    end
end

-- Move Alerts: shows the alert area as a box you can drag
local function AlertMove(on)
    if on and InCombatLockdown() then
        print(CHAT_TAG .. "Alerts can't be moved during combat.")
        return
    end
    local f = AlertFrame()
    f.moving = on and true or false
    f:EnableMouse(f.moving)
    f.mover:SetShown(f.moving)
    f.moverText:SetShown(f.moving)
    if f.moving then
        -- Sample lines so you can see the size while placing it
        LocalAlert("Incoming-BG alerts show here", 1, 0.82, 0)
        f:Show()
    else
        f:Hide()
        for _, line in ipairs(f.lines) do line.fs:Hide() end
    end
    -- The Move Alerts button label follows
    local ui = addonNamespace.SettingsUI
    if ui and ui.Refresh then ui.Refresh() end
end

-- Combat ends moving: a mouse-catching box mid-fight gets in the way
do
    local combatWatch = CreateFrame("Frame")
    combatWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
    combatWatch:SetScript("OnEvent", function()
        if alertFrame and alertFrame.moving then AlertMove(false) end
    end)
end

local function AlertsMoving()
    return alertFrame ~= nil and alertFrame.moving == true
end

local function ApplyAlertLayout()
    if alertFrame then PlaceAlertFrame(alertFrame) end
end

local function AlertReset()
    if IncDB then
        IncDB.alertPos = nil
        IncDB.alertScale = 1
    end
    ApplyAlertLayout()
end

local function AlertTest()
    LocalAlert("Farm is being taken by Horde!", 1, 0.25, 0.25, SOUNDKIT.RAID_WARNING or 8959)
end

local function GetCurrentLocation()
    local subzone = GetSubZoneText()
    if subzone and subzone ~= "" then return subzone end
    local zone = GetZoneText()
    if zone and zone ~= "" then return zone end
    return "Unknown Location"
end

local function GetInstanceChatCmd()
    if IsInPvP() then
        return "/i"
    elseif IsInRaid() then
        return "/raid"
    elseif IsInGroup(LE_PARTY_CATEGORY_HOME) then
        return "/p"
    end
    return "/i"
end

local function GetShareChatCmd()
    if IsInPvP() then
        if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "/i" end
        if IsInGroup(LE_PARTY_CATEGORY_HOME) then return "/p" end
    end
    return "/say"
end

local function GetCharacterKey()
    local name = UnitName("player")
    local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    if not realm or realm == "" then
        realm = (GetRealmName() or ""):gsub("%s+", "")
    end
    if not name or realm == "" then return nil end
    return name .. "-" .. realm
end

-- Messages

local buttonMessages = {
    sendMore = {
        "We need more peeps", "Need help", "We are outnumbered", "Need a few more", "Need more",
        "Backup required", "We could use some help", "Calling for backup", "Could use some backup",
        "Reinforcements needed", "In need of additional support", "Calling all hands on deck",
        "Require extra manpower", "Assistance urgently needed", "Requesting more participants",
    },
    inc = {
        "Incoming", "INC INC INC", "INC", "Gotta INC", "BIG INC",
        "Incoming enemy forces", "Incoming threat", "Enemy push incoming", "Enemy blitz incoming",
        "Enemy strike team inbound", "Incoming attack alert", "Enemy wave inbound",
        "Enemy squad closing in", "Anticipate enemy push", "Enemy forces are closing in",
    },
    allClear = {
        "We are all clear", "All clear", "Looks like a ghost town", "All good", "Looking good",
        "Area secure", "All quiet on the front", "Situation is under control", "All quiet here",
        "We are looking good", "Perimeter is secured", "Situation is calm", "No threats detected",
        "All quiet on this end", "Area is threat-free",
    },
    buffRequest = {
        "Need buffs please!", "Buff up, team!", "Could use some buffs here!",
        "Calling for all buffs, lets gear up!", "Looking for that magical boost, buffs needed!",
        "Time to get enchanted, where are those buffs?", "Lets get buffed for the battle ahead!",
        "Buffs are our best friends, lets have them!", "Ready for buffs, lets enhance our strength!",
        "Buffs needed for extra might and magic!", "Gimme some buffs, lets not fall behind!",
    },
    healRequest = {
        "Need heals ASAP!", "Healing needed at my position!", "Can someone heal me, please?",
        "Healers, your assistance is required!", "I'm in dire need of healing!",
        "Could use some healing here!", "Healers, please focus on our location!",
        "Urgent healing needed to stay in the fight!", "Heal me up to keep the pressure on!",
        "Healers, attention needed here now!",
    },
    efcRequest = {
        "Get the EFC!!", "EFC spotted, group up to kill and recover our flag!",
        "Kill the EFC on sight, lets bring that flag home!", "EFC is vulnerable, kill them now!",
        "Everyone on the EFC!", "Close in and kill the EFC, no escape allowed!",
        "EFC heading towards their base, kill them before they cap!", "The EFC is weak, finish them off!",
        "Kill the EFC now, they're almost at their base!",
        "Its a race against time, kill the EFC and secure our victory!",
    },
    fcRequest = {
        "Protect our FC!", "FC needs help!!", "Heals on FC!",
        "Need some help with the FC.", "Someone needs to get the flag.",
    },
    -- Tactical Grid calls. {n} is how many are coming, {base} is the base.
    gridInc = {
        "{n} incoming at {base}", "{n} INC {base}", "{n} heading to {base}!",
        "INC {base}, {n} of them!", "{n} coming at {base}, get ready!",
    },
    gridHelp = {
        "Need help at {base}!", "HELP {base}", "{base} needs backup now!",
        "Send more to {base}!", "{base} is losing, help!",
    },
    gridSafe = {
        "{base} is safe", "{base} SAFE", "All clear at {base}",
        "{base} is clear, no enemies", "{base} secured",
    },
    gridOmw = {
        "On my way to {base}", "OMW {base}", "Heading to {base} now!",
        "Coming to help at {base}!", "Hold on {base}, help is coming!",
    },
    -- Flag map spot calls
    gridFlagInc = {
        "Incoming at {base}!", "INC {base}", "Enemies heading to {base}!",
        "Watch {base}, they're coming!", "INC {base}, get ready!",
    },
    gridEfc = {
        "EFC at {base}!", "EFC {base}", "Their flag carrier is at {base}!",
        "EFC spotted at {base}, kill!", "EFC moving through {base}!",
    },
    gridFc = {
        "Our FC is at {base}", "FC {base}", "Our flag carrier is at {base}, help!",
        "FC at {base}, protect!", "FC moving through {base}",
    },
    -- The MORE line under each grid row
    gridRogue = {
        "Rogue at {base}!", "ROGUE {base}", "Rogue spotted near {base}",
        "Watch out, rogue at {base}!", "Rogue sapping at {base}!",
    },
    gridStealth = {
        "Stealthers at {base}!", "STEALTH {base}", "Stealth near {base}, use AoE!",
        "Invisible enemies at {base}!", "Check for stealth at {base}!",
    },
    gridDef = {
        "Defending {base}", "DEF {base}", "I'm guarding {base}",
        "On defense at {base}", "Holding {base}",
    },
    gridLeaving = {
        "Leaving {base}, need a defender!", "LEAVING {base}", "{base} is unguarded now!",
        "Leaving {base}, someone cover it!", "Moving off {base}",
    },
    -- Arena calls (the same buttons are relabeled inside arenas)
    arenaGo = {
        "GO GO GO", "Go now!", "Go on my target!", "Burst now!", "Send it!",
    },
    arenaSwap = {
        "Swap!", "Swap targets!", "Swap to my target!", "Switch now!", "Swap to the healer!",
    },
    arenaCC = {
        "CC their healer!", "CC the healer now!", "Lock down the healer!",
        "Need CC on the healer!", "Healer CC, go!",
    },
    arenaTrinket = {
        "Their trinket is down!", "Trinket used!", "Enemy trinketed!",
        "My trinket is down!", "No trinket on me!",
    },
    arenaDrink = {
        "Drinking!", "Going for a drink!", "Cover me, drinking!",
        "Need to drink!", "Drink break, kite!",
    },
}

-- Picks the message for a button. A custom message always wins. With random
-- mode on, a predefined message is picked at random each time macros rebuild.
local function GetMessage(messageType, fallback)
    local custom = IncDB and IncDB.customMessages and IncDB.customMessages[messageType]
    if custom and custom ~= "" then return custom end
    local list = buttonMessages[messageType]
    if list and #list > 0 and IncDB and IncDB.randomMessages then
        return list[math.random(1, #list)]
    end
    local index = IncDB and IncDB[messageType .. "Index"] or 1
    return (list and list[index]) or fallback
end

function addonNamespace.getPreviewText(messageType)
    local custom = IncDB and IncDB.customMessages and IncDB.customMessages[messageType]
    if custom and custom ~= "" then
        return "|cff00ff00[Incoming-BG] " .. custom .. "|r"
    end
    if IncDB and IncDB.randomMessages then
        return "|cff00ff00[Incoming-BG] Random message from the list|r"
    end
    local list = buttonMessages[messageType]
    local index = IncDB and IncDB[messageType .. "Index"] or 1
    return "|cff00ff00[Incoming-BG] " .. ((list and list[index]) or "") .. "|r"
end

-- Appearance option lists

local colorOptions = {
    -- Blacks and greys
    { name = "Semi-Transparent Black",   color = {0,    0,    0,    0.5} },
    { name = "Solid Black",              color = {0,    0,    0,    1  } },
    { name = "Near Black",               color = {0.05, 0.05, 0.05, 0.9} },
    { name = "Dark Charcoal",            color = {0.1,  0.1,  0.1,  0.85}},
    { name = "Semi-Transparent Grey",    color = {0.5,  0.5,  0.5,  0.5} },
    { name = "Solid Grey",               color = {0.5,  0.5,  0.5,  1  } },
    { name = "Dark Grey",                color = {0.2,  0.2,  0.2,  0.9} },
    { name = "Light Grey",               color = {0.75, 0.75, 0.75, 0.85}},
    { name = "Semi-Transparent White",   color = {1,    1,    1,    0.5} },
    { name = "Solid White",              color = {1,    1,    1,    1  } },
    -- Blues
    { name = "Semi-Transparent Blue",    color = {0,    0,    1,    0.5} },
    { name = "Solid Blue",               color = {0,    0,    1,    1  } },
    { name = "Dark Navy",                color = {0.05, 0.05, 0.3,  0.9} },
    { name = "Deep Blue",                color = {0.1,  0.2,  0.5,  0.85}},
    { name = "Blizzard Blue",            color = {0.15, 0.35, 0.7,  0.85}},
    { name = "Icy Blue",                 color = {0.5,  0.75, 1,    0.8} },
    { name = "Semi-Transparent Cyan",    color = {0,    1,    1,    0.5} },
    { name = "Solid Cyan",               color = {0,    1,    1,    1  } },
    -- Reds
    { name = "Semi-Transparent Red",     color = {1,    0,    0,    0.5} },
    { name = "Solid Red",                color = {1,    0,    0,    1  } },
    { name = "Dark Blood Red",           color = {0.4,  0,    0,    0.9} },
    { name = "Crimson",                  color = {0.7,  0.05, 0.05, 0.85}},
    { name = "Warlock Purple",           color = {0.35, 0,    0.5,  0.85}},
    -- Greens
    { name = "Semi-Transparent Green",   color = {0,    1,    0,    0.5} },
    { name = "Solid Green",              color = {0,    1,    0,    1  } },
    { name = "Forest Green",             color = {0.1,  0.35, 0.1,  0.9} },
    { name = "Hunter Green",             color = {0.25, 0.55, 0.15, 0.85}},
    { name = "Fel Green",                color = {0.1,  0.9,  0.1,  0.8} },
    { name = "Semi-Transparent Teal",    color = {0,    0.5,  0.5,  0.5} },
    { name = "Solid Teal",               color = {0,    0.5,  0.5,  1  } },
    -- Golds and yellows
    { name = "Semi-Transparent Yellow",  color = {1,    1,    0,    0.5} },
    { name = "Solid Yellow",             color = {1,    1,    0,    1  } },
    { name = "WoW Gold",                 color = {0.85, 0.7,  0.1,  0.9} },
    { name = "Dark Gold",                color = {0.5,  0.4,  0,    0.9} },
    { name = "Pale Gold",                color = {0.9,  0.85, 0.55, 0.85}},
    -- Oranges and browns
    { name = "Semi-Transparent Orange",  color = {1,    0.5,  0,    0.5} },
    { name = "Solid Orange",             color = {1,    0.5,  0,    1  } },
    { name = "Burnt Orange",             color = {0.7,  0.3,  0,    0.9} },
    { name = "Dark Brown",               color = {0.25, 0.15, 0.05, 0.9} },
    -- Purples and pinks
    { name = "Semi-Transparent Purple",  color = {0.5,  0,    0.5,  0.5} },
    { name = "Solid Purple",             color = {0.5,  0,    0.5,  1  } },
    { name = "Deep Purple",              color = {0.2,  0,    0.4,  0.9} },
    { name = "Arcane Purple",            color = {0.55, 0.1,  0.9,  0.85}},
    { name = "Semi-Transparent Magenta", color = {1,    0,    1,    0.5} },
    { name = "Solid Magenta",            color = {1,    0,    1,    1  } },
    { name = "Semi-Transparent Pink",    color = {1,    0.75, 0.8,  0.5} },
    { name = "Solid Pink",               color = {1,    0.75, 0.8,  1  } },
    -- WoW class colors
    { name = "Class: Death Knight",      color = {0.77, 0.12, 0.23, 0.85}},
    { name = "Class: Demon Hunter",      color = {0.64, 0.19, 0.79, 0.85}},
    { name = "Class: Druid",             color = {1,    0.49, 0.04, 0.85}},
    { name = "Class: Evoker",            color = {0.2,  0.58, 0.5,  0.85}},
    { name = "Class: Hunter",            color = {0.67, 0.83, 0.45, 0.85}},
    { name = "Class: Mage",              color = {0.25, 0.78, 0.92, 0.85}},
    { name = "Class: Monk",              color = {0,    1,    0.59, 0.85}},
    { name = "Class: Paladin",           color = {0.96, 0.55, 0.73, 0.85}},
    { name = "Class: Priest",            color = {1,    1,    1,    0.85}},
    { name = "Class: Rogue",             color = {1,    0.96, 0.41, 0.85}},
    { name = "Class: Shaman",            color = {0,    0.44, 0.87, 0.85}},
    { name = "Class: Warlock",           color = {0.53, 0.53, 0.93, 0.85}},
    { name = "Class: Warrior",           color = {0.78, 0.61, 0.43, 0.85}},
}

local borderOptions = {
    { name = "Azerite",           file = "Interface/Tooltips/UI-Tooltip-Border-Azerite" },
    { name = "Classic",           file = "Interface/Tooltips/UI-Tooltip-Border" },
    { name = "Sleek",             file = "Interface/DialogFrame/UI-DialogBox-Border" },
    { name = "Corrupted",         file = "Interface/Tooltips/UI-Tooltip-Border-Corrupted" },
    { name = "Maw",               file = "Interface/Tooltips/UI-Tooltip-Border-Maw" },
    { name = "Smooth",            file = "Interface/LFGFRAME/LFGBorder" },
    { name = "Glass",             file = "Interface/DialogFrame/UI-DialogBox-TestWatermark-Border" },
    { name = "Gold",              file = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border" },
    { name = "Slide",             file = "Interface\\FriendsFrame\\UI-Toast-Border" },
    { name = "Glow",              file = "Interface\\TutorialFrame\\UI-TutorialFrame-CalloutGlow" },
    { name = "Glow 2",            file = "Interface\\AddOns\\IncCallout\\Textures\\BG15.blp" },
    { name = "Grey",              file = "Interface\\Tooltips\\UI-Tooltip-Background" },
    { name = "Blue",              file = "Interface\\AddOns\\IncCallout\\Textures\\BG1.png" },
    { name = "Black Gloss",       file = "Interface\\AddOns\\IncCallout\\Textures\\BG2.blp" },
    { name = "Silverish",         file = "Interface\\AddOns\\IncCallout\\Textures\\BG3.blp" },
    { name = "Bevel",             file = "Interface\\AddOns\\IncCallout\\Textures\\BG4.blp" },
    { name = "Bevel 2",           file = "Interface\\AddOns\\IncCallout\\Textures\\BG5.blp" },
    { name = "Fade",              file = "Interface\\AddOns\\IncCallout\\Textures\\BG6.blp" },
    { name = "Fade 2",            file = "Interface\\AddOns\\IncCallout\\Textures\\BG7.blp" },
    { name = "Thin Line",         file = "Interface\\AddOns\\IncCallout\\Textures\\BG8.blp" },
    { name = "2 Tone",            file = "Interface\\AddOns\\IncCallout\\Textures\\BG9.blp" },
    { name = "Bluish",            file = "Interface\\AddOns\\IncCallout\\Textures\\BG10.blp" },
    { name = "Neon Yellow",       file = "Interface\\AddOns\\IncCallout\\Textures\\BG11.blp" },
    { name = "Neon Red",          file = "Interface\\AddOns\\IncCallout\\Textures\\BG12.blp" },
    { name = "Neon Green",        file = "Interface\\AddOns\\IncCallout\\Textures\\BG13.blp" },
    { name = "Neon Blue",         file = "Interface\\AddOns\\IncCallout\\Textures\\BG14.blp" },
    { name = "Double Yellow",     file = "Interface\\AddOns\\IncCallout\\Textures\\BG16.blp" },
    -- Additional Blizzard borders
    { name = "Chat Bubble",       file = "Interface\\Tooltips\\ChatBubble-Backdrop" },
    { name = "Party",             file = "Interface\\CHARACTERFRAME\\UI-Party-Border" },
    { name = "Achievement",       file = "Interface\\AchievementFrame\\UI-Achievement-WoodBorder" },
    { name = "Parchment",         file = "Interface\\AchievementFrame\\UI-Achievement-Parchment-Horizontal" },
    { name = "Garrison",          file = "Interface\\Garrison\\GarrisonUIBorder" },
    { name = "Garrison 2",        file = "Interface\\Garrison\\CovenantSanctum-Border" },
    { name = "Shadow",            file = "Interface\\Glues\\Common\\Glue-Tooltip-Border" },
    { name = "Metal",             file = "Interface\\FrameGeneral\\UIFrameMetal" },
    { name = "Death Knight",      file = "Interface\\PlayerFrame\\DeathKnight-Border" },
    { name = "Monk",              file = "Interface\\PlayerFrame\\Monk-Border" },
    { name = "Paladin",           file = "Interface\\PlayerFrame\\Paladin-Border" },
    { name = "Warlock",           file = "Interface\\PlayerFrame\\Warlock-Border" },
    { name = "PvP Frame",         file = "Interface\\PVPFRAME\\PvP-Border" },
    { name = "Adventure",         file = "Interface\\AdventureMap\\AdventureMapBorder" },
    { name = "Collection",        file = "Interface\\Collections\\CollectionsBorder" },
    { name = "Round",             file = "Interface\\Common\\common-border-00a" },
    { name = "Sharp",             file = "Interface\\Common\\common-border-00b" },
}

local logos = {
    None        = "",
    BearClaw    = "Interface\\AddOns\\IncCallout\\Textures\\BearClaw.png",
    BreatheFire = "Interface\\AddOns\\IncCallout\\Textures\\BreatheFire.png",
    Bloody      = "Interface\\AddOns\\IncCallout\\Textures\\Bloody.png",
    Impact      = "Interface\\AddOns\\IncCallout\\Textures\\Impact.png",
    Shock       = "Interface\\AddOns\\IncCallout\\Textures\\Shock.png",
    Rifle       = "Interface\\AddOns\\IncCallout\\Textures\\Rifle.png",
    Condiment   = "Interface\\AddOns\\IncCallout\\Textures\\Condiment.png",
    Duplex      = "Interface\\AddOns\\IncCallout\\Textures\\Duplex.png",
    Eraser      = "Interface\\AddOns\\IncCallout\\Textures\\Eraser.png",
    Ogre        = "Interface\\AddOns\\IncCallout\\Textures\\Ogre.png",
    SuperSunday = "Interface\\AddOns\\IncCallout\\Textures\\SuperSunday.png",
    GOW         = "Interface\\AddOns\\IncCallout\\Textures\\GOW.png",
    Maiden      = "Interface\\AddOns\\IncCallout\\Textures\\Maiden.png",
    Metal       = "Interface\\AddOns\\IncCallout\\Textures\\Metal.png",
    Alligator   = "Interface\\AddOns\\IncCallout\\Textures\\Alligator.png",
    SourceCode  = "Interface\\AddOns\\IncCallout\\Textures\\SourceCode.png",
    InkFree     = "Interface\\AddOns\\IncCallout\\Textures\\InkFree.png",
}

local logoValues = {}
for key in pairs(logos) do
    logoValues[key] = (key == "None") and "NONE" or key
end

-- Main window

local IncCallout = CreateFrame("Frame", "IncCallout", UIParent, "BackdropTemplate")
IncCallout:SetSize(225, 320)
IncCallout:SetPoint("CENTER")
IncCallout:Hide()
IncCallout:SetMovable(true)
IncCallout:EnableMouse(true)
IncCallout:RegisterForDrag("LeftButton")
-- The frame holds secure buttons, which makes it protected. Moving it is
-- blocked during combat, so drags only start and stop outside lockdown, and
-- any drag in progress is ended the moment combat begins.
local isDragging = false
IncCallout:SetScript("OnDragStart", function(self)
    if not (IncDB and IncDB.isLocked) and not InCombatLockdown() then
        self:StartMoving()
        isDragging = true
    end
end)
IncCallout:SetScript("OnDragStop", function(self)
    if isDragging and not InCombatLockdown() then
        self:StopMovingOrSizing()
    end
    isDragging = false
end)

-- PLAYER_REGEN_DISABLED fires just before lockdown, so stopping here is allowed.
local dragGuard = CreateFrame("Frame")
dragGuard:RegisterEvent("PLAYER_REGEN_DISABLED")
dragGuard:SetScript("OnEvent", function()
    if isDragging then
        IncCallout:StopMovingOrSizing()
        isDragging = false
    end
end)

local closeButton = CreateFrame("Button", nil, IncCallout, "UIPanelCloseButton")
closeButton:SetPoint("TOPRIGHT", IncCallout, "TOPRIGHT", -5, -5)
closeButton:SetSize(24, 24)
closeButton:SetScript("OnClick", function()
    if InCombatLockdown() then
        print(CHAT_TAG .. "The window can't be closed during combat.")
        return
    end
    PlaySound(SOUNDKIT.IG_MAINMENU_OPEN)
    if IncDB then IncDB.userClosed = true end
    IncCallout:Hide()
end)
closeButton:SetScript("OnEnter", function(self)
    if TipsOff() then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Close the Window", nil, nil, nil, nil, true)
    GameTooltip:Show()
end)
closeButton:SetScript("OnLeave", GameTooltip_Hide)

local logo = IncCallout:CreateTexture(nil, "ARTWORK")
logo:SetSize(180, 30)
logo:SetPoint("TOP", IncCallout, "TOP", -5, 30)
logo:Hide()

function IncCallout:SetLogo(selectedLogo)
    local path = logos[selectedLogo]
    if not path or path == "" or (IncDB and (IncDB.compactMode or IncDB.buttonsOnly)) then
        logo:Hide()
        return
    end
    logo:SetTexture(path)
    logo:Show()
end

-- Live location indicator
-- Secure button text is frozen during combat. This label is a plain FontString,
-- so it can update in combat and tell the player what the buttons will actually say.

local bakedLocation = nil
local locationStale = false

local locationArea = CreateFrame("Frame", nil, IncCallout)
locationArea:SetPoint("BOTTOM", IncCallout, "BOTTOM", 0, 38)
locationArea:SetSize(200, 16)
locationArea:EnableMouse(true)
locationArea:RegisterForDrag("LeftButton")
-- Reuse the main frame's guarded drag handlers so the same combat rules apply.
locationArea:SetScript("OnDragStart", function()
    IncCallout:GetScript("OnDragStart")(IncCallout)
end)
locationArea:SetScript("OnDragStop", function()
    IncCallout:GetScript("OnDragStop")(IncCallout)
end)

local locationText = locationArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
locationText:SetAllPoints(locationArea)
locationText:SetJustifyH("CENTER")
locationText:SetWordWrap(false)

local function UpdateLocationLabel()
    if not bakedLocation then
        locationText:SetText("")
        locationStale = false
        return
    end
    if GetCurrentLocation() == bakedLocation then
        locationStale = false
        locationText:SetText("|cffffffffCalling:|r |cff00ff00" .. bakedLocation .. "|r")
    else
        locationStale = true
        locationText:SetText("|cffff3333Outdated:|r |cffffaa00" .. bakedLocation .. "|r")
    end
end

locationArea:SetScript("OnEnter", function(self)
    if TipsOff() then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Callout Location", 1, 1, 1)
    if locationStale then
        GameTooltip:AddLine("You moved during combat. WoW locks button messages while you are in combat, so your callouts will still say:", 1, 0.3, 0.3, true)
        GameTooltip:AddLine(bakedLocation or "", 1, 0.67, 0, true)
        GameTooltip:AddLine("This updates automatically as soon as combat ends.", 1, 1, 1, true)
    else
        GameTooltip:AddLine("This is the location your buttons will send to your team.", 1, 1, 1, true)
    end
    GameTooltip:Show()
end)
locationArea:SetScript("OnLeave", GameTooltip_Hide)

-- BG Timer Display
-- Shows live BG score and match duration at the top of the frame.
-- Score data comes from Blizzard's widget system (UPDATE_UI_WIDGET).
-- Match duration comes from C_PvP.GetActiveMatchDuration().

local timerArea = CreateFrame("Frame", nil, IncCallout)
timerArea:SetPoint("TOP", IncCallout, "TOP", 0, -10)
timerArea:SetSize(210, 48)

local timerScoreText = timerArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
timerScoreText:SetPoint("TOP", timerArea, "TOP", 0, 0)
timerScoreText:SetSize(210, 16)
timerScoreText:SetJustifyH("CENTER")
timerScoreText:SetWordWrap(false)
timerScoreText:SetText("")

local timerDurationText = timerArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
timerDurationText:SetPoint("TOP", timerScoreText, "BOTTOM", 0, -2)
timerDurationText:SetSize(210, 14)
timerDurationText:SetJustifyH("CENTER")
timerDurationText:SetWordWrap(false)
timerDurationText:SetText("")

local timerSeparator = timerArea:CreateTexture(nil, "ARTWORK")
timerSeparator:SetPoint("TOP", timerDurationText, "BOTTOM", 0, -4)
timerSeparator:SetSize(190, 1)
timerSeparator:SetColorTexture(0.5, 0.5, 0.5, 0.5)

-- Flag carrier line under the separator: "EFC: Thrall 1:42  Restoration".
-- The spec is a secret value, so it sits in its own text that is never read.
local carrierText = timerArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
carrierText:SetPoint("TOPLEFT", timerSeparator, "BOTTOMLEFT", 0, -3)
carrierText:SetJustifyH("LEFT")
carrierText:SetWordWrap(false)
local carrierSpecText = timerArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
carrierSpecText:SetPoint("LEFT", carrierText, "RIGHT", 6, 0)
carrierSpecText:SetWordWrap(false)

local function FormatDuration(seconds)
    if not seconds or seconds < 0 then return "" end
    local m = math.floor(seconds / 60)
    local s = math.floor(seconds % 60)
    return string.format("%d:%02d", m, s)
end

-- Widget IDs for Midnight 12.0 (confirmed from live UPDATE_UI_WIDGET logging):
-- 1684 = AB, EotS, AV, IoC, BfG, DG, ToK, TP and most BGs (widgetSetID=1)
-- 1687 = Silvershard Mines (widgetSetID=1)
-- 5153 = Deep Haul Ravine (widgetSetID=1)
-- 1671 kept as legacy fallback
local BG_SCORE_WIDGET_IDS = { 1684, 1687, 5153, 1671, 2074, 1681 }



-- Score history for rate based win prediction.
-- Rates come from a rolling window of the last RATE_WINDOW seconds, so the
-- prediction reacts within about a minute when a base flips, instead of
-- dragging along the whole match average.
local scoreHistory = {}
local RATE_WINDOW  = 60   -- seconds of history the rate is based on
local MIN_ELAPSED  = 20   -- need at least this many seconds of data
local MAX_HISTORY  = 120  -- hard cap on stored samples

local function PruneScoreHistory(now)
    -- Keep one sample from before the window as the starting point: the score
    -- did not change between it and the next sample, so it is the score at
    -- the start of the window.
    while scoreHistory[2] and scoreHistory[2].t < now - RATE_WINDOW do
        table.remove(scoreHistory, 1)
    end
    while #scoreHistory > MAX_HISTORY do table.remove(scoreHistory, 1) end
end

local function RecordScoreSample(lv, rv)
    local now = GetTime()
    -- Only record if score actually changed
    local last = scoreHistory[#scoreHistory]
    if last and last.l == lv and last.r == rv then return end
    table.insert(scoreHistory, { t = now, l = lv, r = rv })
    PruneScoreHistory(now)
end

local function GetScoreRates()
    local now = GetTime()
    PruneScoreHistory(now)
    if #scoreHistory < 2 then return 0, 0 end
    local oldest = scoreHistory[1]
    local newest = scoreHistory[#scoreHistory]
    local start  = math.max(oldest.t, now - RATE_WINDOW)
    local dt = now - start
    if dt < MIN_ELAPSED then return 0, 0 end
    return (newest.l - oldest.l) / dt, (newest.r - oldest.r) / dt
end

-- How many bases your team must hold to win, for base battlegrounds where
-- the score counts up. Assumes every base earns points at the same rate,
-- which makes the actual tick rate cancel out:
--   you win when (cap - mine) / n  <  (cap - theirs) / (total - n)
-- Real tick tables reward extra bases more than evenly, so this is an
-- estimate (shown with a ~), and leans slightly cautious.
-- Your team's name for the score bar: "Alliance" (left side) or "Horde"
-- (right side). Your own scoreboard row is the reliable source in cross
-- faction and mercenary matches; your character's faction is the fallback.
local function MyTeamName()
    local idx = addonNamespace.GetMyScoreboardTeam and addonNamespace.GetMyScoreboardTeam()
    if idx == 1 then return "Alliance" elseif idx == 0 then return "Horde" end
    local faction = UnitFactionGroup("player")
    if faction == "Alliance" or faction == "Horde" then return faction end
    return nil
end

local function BasesToWin(leftVal, rightVal, cap, totalBases)
    if not (cap and cap > 0 and totalBases and totalBases >= 2 and totalBases <= 7) then return nil end
    local faction = MyTeamName()
    local mine, theirs
    if faction == "Alliance" then
        mine, theirs = leftVal, rightVal
    elseif faction == "Horde" then
        mine, theirs = rightVal, leftVal
    else
        return nil
    end
    if mine >= cap or theirs >= cap then return nil end
    local needMine, needTheirs = cap - mine, cap - theirs
    local x = totalBases * needMine / (needMine + needTheirs)
    local n = math.floor(x) + 1
    if n < 1 then n = 1 end
    return n, totalBases
end

-- Works out who wins and when by watching which way the score actually moves,
-- instead of guessing the BG type from the bar's max value. Score going up
-- means first to the cap wins (AB, EotS, SSM, flags, etc). Score going down
-- means first to zero loses (AV, IoC style reinforcements). This lets new BGs
-- like Slayer's Rise work without special cases.
local ALLIANCE_WINS = "|cff00aaffAlliance wins|r in ~"
local HORDE_WINS    = "|cffff4444Horde wins|r in ~"

local function RawScore(leftVal, rightVal)
    return "|cff00aaffA:|r " .. leftVal .. "  |cffff4444H:|r " .. rightVal
end

-- Who is on pace to win and in how many seconds.
-- Returns winner ("Alliance" or "Horde"), seconds left (0 once it's over),
-- and whether the score counts up. Returns nil until the direction is known.
local function PredictWin(leftVal, rightVal, leftMax, rightMax)
    local leftRate, rightRate = GetScoreRates()
    local cap = (leftMax and leftMax > 0 and leftMax)
             or (rightMax and rightMax > 0 and rightMax)
             or nil

    -- Score counting up toward a cap
    if leftRate > 0 or rightRate > 0 then
        if not cap then return nil end
        if leftVal  >= cap then return "Alliance", 0, true end
        if rightVal >= cap then return "Horde", 0, true end
        local lETA = leftRate  > 0 and (cap - leftVal)  / leftRate  or math.huge
        local rETA = rightRate > 0 and (cap - rightVal) / rightRate or math.huge
        if lETA <= rETA then return "Alliance", lETA, true end
        return "Horde", rETA, true
    end

    -- Score counting down toward zero (the team that hits zero loses)
    if leftRate < 0 or rightRate < 0 then
        if leftVal  <= 0 then return "Horde", 0, false end
        if rightVal <= 0 then return "Alliance", 0, false end
        local lETA = leftRate  < 0 and leftVal  / -leftRate  or math.huge
        local rETA = rightRate < 0 and rightVal / -rightRate or math.huge
        if lETA <= rETA then return "Horde", lETA, false end
        return "Alliance", rETA, false
    end
    return nil
end

local function FormatWinDisplay(leftVal, rightVal, leftMax, rightMax)
    local winner, eta = PredictWin(leftVal, rightVal, leftMax, rightMax)
    if not winner or eta == math.huge then return RawScore(leftVal, rightVal) end
    if eta <= 0 then
        return (winner == "Alliance") and "|cff00aaffAlliance wins!|r" or "|cffff4444Horde wins!|r"
    end
    return ((winner == "Alliance") and ALLIANCE_WINS or HORDE_WINS) .. FormatDuration(eta)
end

-- Cached score data — updated only when UPDATE_UI_WIDGET fires for our widget IDs
local bgScore = { leftVal=nil, rightVal=nil, leftMax=nil, rightMax=nil, lastPrediction=nil }
-- The PvP Stats window reads the score: Alliance, Horde, then the caps
addonNamespace.S.GetBGScore = function() return bgScore.leftVal, bgScore.rightVal, bgScore.leftMax, bgScore.rightMax end

local GetDoubleStatusBarWidgetVisualizationInfo = C_UIWidgetManager.GetDoubleStatusBarWidgetVisualizationInfo

local function OnScoreWidgetUpdate(widgetID)
    local ok, data = pcall(GetDoubleStatusBarWidgetVisualizationInfo, widgetID)
    if not ok or not data or type(data) ~= "table" then return end
    if data.shownState ~= 1 then return end
    local lv = data.leftBarValue
    local rv = data.rightBarValue
    if lv == nil or rv == nil then return end
    bgScore.leftVal  = lv
    bgScore.rightVal = rv
    bgScore.leftMax  = data.leftBarMax
    bgScore.rightMax = data.rightBarMax
    RecordScoreSample(lv, rv)
end

-- Seconds until the next spirit healer wave, or nil. The game only reports
-- this once you have released and are waiting at a spirit healer.
local function GetRezSeconds()
    if not (IncDB and IncDB.showRezTimer) then return nil end
    if not UnitIsDeadOrGhost("player") or not GetAreaSpiritHealerTime then return nil end
    local ok, t = pcall(GetAreaSpiritHealerTime)
    if ok and type(t) == "number" and not IsSecretValue(t) and t > 0 then return t end
    return nil
end

-- "Hold N of M to win" text for count up base battlegrounds, or nil
local function GetBasesToWinText()
    if not (IncDB and IncDB.showBasesToWin) or not IsInBattleground() then return nil end
    if bgScore.leftVal == nil or bgScore.rightVal == nil then return nil end
    local leftRate, rightRate = GetScoreRates()
    if not (leftRate > 0 or rightRate > 0) then return nil end   -- only for scores counting up
    local cap = (bgScore.leftMax and bgScore.leftMax > 0 and bgScore.leftMax)
             or (bgScore.rightMax and bgScore.rightMax > 0 and bgScore.rightMax) or nil
    local total = BGMap.BaseCount and BGMap.BaseCount() or 0
    local n, of = BasesToWin(bgScore.leftVal, bgScore.rightVal, cap, total)
    if not n then return nil end
    if n > of then return "|cffff5555Can't win on bases alone|r" end
    return "|cffffd100Hold ~" .. n .. " of " .. of .. " to win|r"
end

-- ========== Win call ==========
-- Click the win line (or its keybind) to tell your team who wins and when,
-- like "Alliance wins in 8:24 if we HOLD 3!". The message is a secure macro,
-- so it is refreshed every second out of combat. In combat WoW locks it, so
-- a click sends the numbers from just before combat started.
local winCallButtons = {}   -- every button that sends the win call
local winCallText = nil     -- what they send right now

local function BuildWinCall()
    if not IsInBattleground() then return nil end
    if bgScore.leftVal == nil or bgScore.rightVal == nil then return nil end
    local winner, eta, countsUp = PredictWin(bgScore.leftVal, bgScore.rightVal, bgScore.leftMax, bgScore.rightMax)
    if not winner or eta == math.huge or eta <= 0 then return nil end
    local when = FormatDuration(eta)
    local mine = MyTeamName()

    local n, of
    if countsUp then
        local cap = (bgScore.leftMax and bgScore.leftMax > 0 and bgScore.leftMax)
                 or (bgScore.rightMax and bgScore.rightMax > 0 and bgScore.rightMax) or nil
        local total = BGMap.BaseCount and BGMap.BaseCount() or 0
        n, of = BasesToWin(bgScore.leftVal, bgScore.rightVal, cap, total)
    end
    local canHold = n and of and n <= of

    if mine and winner == mine then
        if canHold then return string.format("%s wins in %s if we HOLD %d!", winner, when, n) end
        return string.format("%s wins in %s! Keep it up!", winner, when)
    elseif mine then
        if canHold then return string.format("%s wins in %s! We need to HOLD %d to win!", winner, when, n) end
        return string.format("%s wins in %s! We need to turn this around!", winner, when)
    end
    return string.format("%s wins in %s!", winner, when)
end

-- Out of combat only. Writes the current call onto every win call button.
local function UpdateWinCall()
    if InCombatLockdown() then return end
    local text = BuildWinCall()
    if text == winCallText then
        for i = 1, #winCallButtons do winCallButtons[i]:UpdateBadge() end
        return
    end
    winCallText = text
    local macro = text and (GetInstanceChatCmd() .. " " .. text) or ""
    for i = 1, #winCallButtons do
        winCallButtons[i]:SetAttribute("macrotext", macro)
        winCallButtons[i]:UpdateBadge()
    end
end

-- Maps where you score by capturing flags (Warsong, Twin Peaks) have no
-- steady score race, so there is never a win time to call there
local function NoScoreRace()
    if not IsInBattleground() then return true end
    local bases = BGMap.BaseCount and BGMap.BaseCount() or 0
    return bases == 0
end

local function WinCallTooltip(self)
    if TipsOff() then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Win Call", 1, 1, 1)
    if winCallText then
        GameTooltip:AddLine("Click to tell your team:", 1, 0.82, 0)
        GameTooltip:AddLine(winCallText, 1, 1, 1, true)
    elseif not IsInBattleground() then
        GameTooltip:AddLine("Works in battlegrounds with a score race, like Arathi Basin or Eye of the Storm.", 0.7, 0.7, 0.7, true)
    elseif NoScoreRace() then
        GameTooltip:AddLine("Flag maps like Warsong Gulch have no win time to call. Works on maps like Arathi Basin and Eye of the Storm.", 0.7, 0.7, 0.7, true)
    else
        GameTooltip:AddLine("Ready once the score has been moving for about 20 seconds.", 0.7, 0.7, 0.7, true)
    end
    if InCombatLockdown() then
        GameTooltip:AddLine("In combat the call keeps the numbers from when combat started.", 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
end

-- Secure button laid over the win line. A soft glow shows when you hover
-- it, and a small CALL tag on its right edge, in your button color, shows
-- it can be clicked. The tag is dim until there is a win call to send.
local function CreateWinCallButton(name, parent, badgeSide)
    local b = CreateFrame("Button", name, parent, "SecureActionButtonTemplate")
    b:SetAttribute("type", "macro")
    b:SetAttribute("macrotext", "")
    b:RegisterForClicks("AnyUp", "AnyDown")

    local glow = b:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints(b)
    glow:SetColorTexture(1, 0.82, 0, 0.15)

    b.badge = b:CreateTexture(nil, "ARTWORK")
    b.badge:SetSize(34, 14)
    if badgeSide == "LEFT" then
        b.badge:SetPoint("LEFT", b, "LEFT", 0, 0)
    else
        b.badge:SetPoint("RIGHT", b, "RIGHT", 0, 0)
    end
    b.badgeText = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.badgeText:SetPoint("CENTER", b.badge, "CENTER", 0, 0)
    b.badgeText:SetText("CALL")

    function b:UpdateBadge()
        local c = (IncDB and IncDB.buttonColor) or { r = 1, g = 0, b = 0, a = 1 }
        self.badge:SetColorTexture(c.r, c.g, c.b, 1)
        local ready = winCallText ~= nil
        -- No tag at all where a win call can never work, like flag maps
        local never = not ready and NoScoreRace()
        self.badge:SetAlpha(never and 0 or (ready and 1 or 0.3))
        self.badgeText:SetAlpha(never and 0 or (ready and 1 or 0.4))
    end
    b:UpdateBadge()

    b:SetScript("OnEnter", WinCallTooltip)
    b:SetScript("OnLeave", GameTooltip_Hide)
    winCallButtons[#winCallButtons + 1] = b
    return b
end

-- Secure buttons can only be anchored to frames, never to a line of text,
-- so this sits on the same spot as the win line, anchored to its frame.
-- The window's close X sits at the top right, so here the CALL tag goes on
-- the left and the win text moves over to make room for it.
local WIN_TAG_ROOM = 38
local winCallButton = CreateWinCallButton("IncCalloutBtnWin", timerArea, "LEFT")
winCallButton:SetPoint("TOPLEFT", timerArea, "TOPLEFT", 0, 0)
winCallButton:SetSize(188, 16)
timerScoreText:ClearAllPoints()
timerScoreText:SetPoint("TOPLEFT", timerArea, "TOPLEFT", WIN_TAG_ROOM, 0)
timerScoreText:SetSize(188 - WIN_TAG_ROOM, 16)
-- The match time line stays centered on the window
timerDurationText:ClearAllPoints()
timerDurationText:SetPoint("TOP", timerArea, "TOP", 0, -18)

-- The Tactical Grid fills these in further down; the timer calls them every second
local BaseGrid = {}

local function FormatClockShort(seconds)
    if not seconds or seconds < 0 then return "" end
    return string.format("%d:%02d", math.floor(seconds / 60), math.floor(seconds % 60))
end

local function UpdateCarrierLine()
    local info = IsInBattleground() and BGMap.GetCarrierInfo and BGMap.GetCarrierInfo() or nil
    if not info then
        carrierText:SetText("")
        carrierSpecText:SetText("")
        return
    end
    local tag = info.enemy and "|cffff4040EFC:|r " or "|cff33ff55FC:|r "
    local name = info.name or (info.enemy and "Enemy has your flag" or "Your team has the flag")
    local color = "|cffffffff"
    if info.class then
        local ok, c = pcall(function() return RAID_CLASS_COLORS[info.class] end)
        if ok and c and c.colorStr then color = "|c" .. c.colorStr end
    end
    local held = ""
    if info.dropped then
        held = "  |cffffd100dropped|r"
    elseif info.held and not (IncDB and IncDB.showFlagTimers == false) then
        held = "  |cffaaaaaa" .. FormatClockShort(info.held) .. "|r"
    end
    carrierText:SetText(tag .. color .. name .. "|r" .. held)
    local okSet = (IsSecretValue(info.spec) or info.spec ~= nil) and pcall(carrierSpecText.SetText, carrierSpecText, info.spec)
    if not okSet then carrierSpecText:SetText("") end
end

local function UpdateBGTimerDisplay()
    if not IsInPvP() then
        timerScoreText:SetText("")
        timerDurationText:SetText("")
        carrierText:SetText("")
        carrierSpecText:SetText("")
        return
    end
    UpdateCarrierLine()

    if bgScore.leftVal ~= nil and bgScore.rightVal ~= nil then
        local display = FormatWinDisplay(bgScore.leftVal, bgScore.rightVal, bgScore.leftMax, bgScore.rightMax)
        -- If FormatWinDisplay returned a raw score (no rate yet), keep the last
        -- prediction if we have one so the display doesn't flicker back.
        if display:find("in ~", 1, true) or display:find("wins!", 1, true) then
            bgScore.lastPrediction = display
        elseif bgScore.lastPrediction then
            display = bgScore.lastPrediction
        end
        timerScoreText:SetText(display)
    elseif IsInBattleground() then
        timerScoreText:SetText("|cff888888Waiting for score...|r")
    else
        timerScoreText:SetText("")
    end

    -- Second line: rez countdown while dead, otherwise match time plus the
    -- bases needed to win when that applies
    local rez = GetRezSeconds()
    if rez then
        timerDurationText:SetText("|cffff6666Rez in " .. FormatDuration(rez) .. "|r")
        UpdateWinCall()
        if BaseGrid.SetHeader then BaseGrid.SetHeader(timerScoreText:GetText(), timerDurationText:GetText()) end
        return
    end
    local parts = {}
    local ok, dur = pcall(C_PvP.GetActiveMatchDuration)
    if ok and type(dur) == "number" and not IsSecretValue(dur) and dur > 0 then
        parts[#parts + 1] = "|cffaaaaaa" .. FormatDuration(dur) .. "|r"
    end
    local toWin = GetBasesToWinText()
    if toWin then parts[#parts + 1] = toWin end
    timerDurationText:SetText(table.concat(parts, "   "))
    UpdateWinCall()
    if BaseGrid.SetHeader then BaseGrid.SetHeader(timerScoreText:GetText(), timerDurationText:GetText()) end
end

-- Ticker: display once a second, scoreboard request every 5 seconds
-- (the scoreboard is a server request, so it doesn't need to be faster)
local bgTimerTicker = nil
local SCORE_REQUEST_EVERY = 5

local function StartBGTimer()
    if bgTimerTicker then bgTimerTicker:Cancel() end
    local tick = 0
    pcall(RequestBattlefieldScoreData)
    bgTimerTicker = C_Timer.NewTicker(1, function()
        tick = tick + 1
        if tick % SCORE_REQUEST_EVERY == 0 then
            pcall(RequestBattlefieldScoreData)
        end
        UpdateBGTimerDisplay()
        if BGMap.TrackFlags then BGMap.TrackFlags() end
        if BGMap.ScanAlerts then pcall(BGMap.ScanAlerts) end
        if addonNamespace.OnBGTick then pcall(addonNamespace.OnBGTick) end
        if addonNamespace.Timers then pcall(addonNamespace.Timers.Tick) end
    end)
end

local function StopBGTimer()
    if bgTimerTicker then
        bgTimerTicker:Cancel()
        bgTimerTicker = nil
    end
    wipe(scoreHistory)
    bgScore.lastPrediction = nil
    bgScore.leftVal  = nil
    bgScore.rightVal = nil
    bgScore.leftMax  = nil
    bgScore.rightMax = nil
    timerScoreText:SetText("")
    timerDurationText:SetText("")
    carrierText:SetText("")
    carrierSpecText:SetText("")
    UpdateWinCall()
    if BaseGrid.SetHeader then BaseGrid.SetHeader("", "") end
end

-- Widget update frame
local bgWidgetFrame = CreateFrame("Frame")
bgWidgetFrame:RegisterEvent("UPDATE_UI_WIDGET")
bgWidgetFrame:RegisterEvent("UPDATE_BATTLEFIELD_SCORE")
bgWidgetFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
bgWidgetFrame:RegisterEvent("PLAYER_LEAVING_WORLD")
bgWidgetFrame:SetScript("OnEvent", function(_, event, info)
    if event == "UPDATE_UI_WIDGET" then
        if not IsInPvP() then return end
        if not (info and info.widgetID) then return end

        -- Every BG score bar found so far is a DoubleStatusBar (type 3) in the
        -- top center widget set (set 1). Accept any widget matching that pattern
        -- so new or renumbered BGs (Slayer's Rise, WSG, etc.) work automatically.
        local isScoreBar = (info.widgetType == 3 and info.widgetSetID == 1)

        -- Also accept the known IDs in case a BG uses a different set.
        if not isScoreBar then
            for _, wid in ipairs(BG_SCORE_WIDGET_IDS) do
                if info.widgetID == wid then
                    isScoreBar = true
                    break
                end
            end
        end

        if isScoreBar then
            OnScoreWidgetUpdate(info.widgetID)
            UpdateBGTimerDisplay()
        end
    elseif event == "UPDATE_BATTLEFIELD_SCORE" then
        if not IsInPvP() then return end
        UpdateBGTimerDisplay()
    elseif event == "PLAYER_ENTERING_WORLD" then
        bgScore.leftVal  = nil
        bgScore.rightVal = nil
        bgScore.leftMax  = nil
        bgScore.rightMax = nil
        if IsInPvP() then
            StartBGTimer()
        else
            StopBGTimer()
        end
    elseif event == "PLAYER_LEAVING_WORLD" then
        StopBGTimer()
    end
end)

-- Buttons

local buttons     = {}  -- every button on the main window
local buttonTexts = {}  -- their font strings

-- All button labels share one font object. When WoW finishes loading a font file
-- (which can lag behind on a cold game start), it refreshes every label attached
-- to the font object, so text never gets stuck blank.
local buttonFont = CreateFont("IncCalloutButtonFont")
buttonFont:CopyFontObject(GameFontHighlight)

-- Every button gets its own label using the shared font object.
local function AttachLabel(button, text)
    local label = button:CreateFontString(nil, "OVERLAY")
    label:SetFontObject(buttonFont)
    label:SetPoint("CENTER", button, "CENTER", 0, 0)
    label:SetWordWrap(false)
    button:SetFontString(label)
    button:SetText(text)
end

local function StyleButton(button)
    button:GetFontString():SetTextColor(1, 1, 1, 1)
    button:SetBackdrop({
        bgFile   = LSM:Fetch("statusbar", "Blizzard"),
        edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
        tile     = true, tileSize = 12, edgeSize = 7,
        insets   = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    buttonTexts[#buttonTexts + 1] = button:GetFontString()
    buttons[#buttons + 1] = button
end

local function Place(button, anchor, xOffset, yOffset)
    button:SetPoint(anchor[1], anchor[2], anchor[3], xOffset, yOffset)
end

-- Chat buttons are secure macro buttons. Their macrotext is written out of combat
-- by RebuildMacros, and Blizzard's secure code sends the message on click.
local secureButtons = {}

local function CreateSecureButton(name, width, height, text, anchor, xOffset, yOffset)
    local button = CreateFrame("Button", name, IncCallout, "SecureActionButtonTemplate,BackdropTemplate")
    button:SetSize(width, height)
    AttachLabel(button, text)
    button:SetAttribute("type", "macro")
    button:SetAttribute("macrotext", "")
    -- Register both press and release. Blizzard's secure button code acts on only one
    -- of them, chosen by each player's "Cast action keybinds on key down" setting and
    -- by whether it's a mouse click or a keybind. Registering both means the right one
    -- always arrives, and Blizzard's check makes sure the message only sends once.
    button:RegisterForClicks("AnyUp", "AnyDown")
    Place(button, anchor, xOffset, yOffset)
    StyleButton(button)
    secureButtons[#secureButtons + 1] = button
    return button
end

local function CreatePlainButton(width, height, text, anchor, xOffset, yOffset)
    local button = CreateFrame("Button", nil, IncCallout, "BackdropTemplate")
    button:SetSize(width, height)
    AttachLabel(button, text)
    Place(button, anchor, xOffset, yOffset)
    StyleButton(button)
    return button
end

local button1        = CreateSecureButton("IncCalloutBtn1",        20, 22, "1",         {"TOPLEFT", IncCallout, "TOPLEFT"},  35, -65)
local button2        = CreateSecureButton("IncCalloutBtn2",        20, 22, "2",         {"LEFT", button1, "RIGHT"},          10,   0)
local button3        = CreateSecureButton("IncCalloutBtn3",        20, 22, "3",         {"LEFT", button2, "RIGHT"},          10,   0)
local button4        = CreateSecureButton("IncCalloutBtn4",        20, 22, "4",         {"LEFT", button3, "RIGHT"},          10,   0)
local buttonZerg     = CreateSecureButton("IncCalloutBtnZerg",     40, 22, "Zerg",      {"LEFT", button4, "RIGHT"},          10,   0)
local incButton      = CreateSecureButton("IncCalloutBtnInc",      95, 22, "Inc",       {"TOP", button3, "BOTTOM"},         -45, -10)
local sendMoreButton = CreateSecureButton("IncCalloutBtnSendMore", 95, 22, "Send More", {"LEFT", incButton, "RIGHT"},        10,   0)
local allClearButton = CreateSecureButton("IncCalloutBtnAllClear", 95, 22, "All Clear", {"TOP", incButton, "BOTTOM"},         0, -10)
local healsButton    = CreateSecureButton("IncCalloutBtnHeals",    95, 22, "Heals",     {"LEFT", allClearButton, "RIGHT"},   10,   0)
local efcButton      = CreateSecureButton("IncCalloutBtnEFC",      95, 22, "EFC",       {"TOP", allClearButton, "BOTTOM"},    0, -10)
local fcButton       = CreateSecureButton("IncCalloutBtnFC",       95, 22, "FC",        {"LEFT", efcButton, "RIGHT"},        10,   0)
local buffButton     = CreateSecureButton("IncCalloutBtnBuff",     95, 22, "Buffs",     {"TOP", efcButton, "BOTTOM"},         0, -10)
local healerButton   = CreateSecureButton("IncCalloutBtnHealers",  95, 22, "Healers",   {"TOP", buffButton, "BOTTOM"},        0, -10)
local shareButton    = CreateSecureButton("IncCalloutBtnShare",    95, 22, "Share",     {"BOTTOM", IncCallout, "BOTTOM"},     0,  10)

local markHealersButton = CreatePlainButton(95, 22, "Mark Healers", {"LEFT", buffButton, "RIGHT"},   10, 0)
local pvpStatsButton    = CreatePlainButton(95, 22, "PVP Stats",    {"LEFT", healerButton, "RIGHT"}, 10, 0)

-- Location callouts: "<prefix> Incoming at <location>"
local locationButtons = {
    { button = button1,    prefix = "1" },
    { button = button2,    prefix = "2" },
    { button = button3,    prefix = "3" },
    { button = button4,    prefix = "4" },
    { button = buttonZerg, prefix = "Zerg" },
}

-- Message callouts. locationJoin is nil for messages that don't include a location.
-- flagOnly buttons are dimmed in battlegrounds without flags.
-- arena swaps the button to an arena call (no location) inside arenas.
local messageButtons = {
    { button = incButton,      label = "Inc",       type = "inc",         fallback = "Incoming",         locationJoin = " at ",
      arena = { label = "Go",        type = "arenaGo",      fallback = "GO GO GO" } },
    { button = sendMoreButton, label = "Send More", type = "sendMore",    fallback = "Need more",        locationJoin = " at ",
      arena = { label = "Swap",      type = "arenaSwap",    fallback = "Swap!" } },
    { button = allClearButton, label = "All Clear", type = "allClear",    fallback = "All clear",        locationJoin = " at ",
      arena = { label = "CC Healer", type = "arenaCC",      fallback = "CC their healer!" } },
    { button = healsButton,    label = "Heals",     type = "healRequest", fallback = "Need heals ASAP!", locationJoin = " Needed at ",
      arena = { label = "Heals",     type = "healRequest",  fallback = "Need heals ASAP!" } },
    { button = efcButton,      label = "EFC",       type = "efcRequest",  fallback = "Get the EFC!!",    flagOnly = true,
      arena = { label = "Trinket",   type = "arenaTrinket", fallback = "Their trinket is down!" } },
    { button = fcButton,       label = "FC",        type = "fcRequest",   fallback = "Protect our FC!",  flagOnly = true,
      arena = { label = "Drinking",  type = "arenaDrink",   fallback = "Drinking!" } },
    { button = buffButton,     label = "Buffs",     type = "buffRequest", fallback = "Need buffs please!" },
}

-- Keybind names for the Key Bindings screen (Bindings.xml lists the bindings)
BINDING_HEADER_INCOMINGBG = "Incoming-BG"
do
    local names = {
        IncCalloutBtn1        = "Call: 1 Incoming",
        IncCalloutBtn2        = "Call: 2 Incoming",
        IncCalloutBtn3        = "Call: 3 Incoming",
        IncCalloutBtn4        = "Call: 4 Incoming",
        IncCalloutBtnZerg     = "Call: Zerg Incoming",
        IncCalloutBtnInc      = "Call: Inc",
        IncCalloutBtnSendMore = "Call: Send More",
        IncCalloutBtnAllClear = "Call: All Clear",
        IncCalloutBtnHeals    = "Call: Heals",
        IncCalloutBtnEFC      = "Call: EFC",
        IncCalloutBtnFC       = "Call: FC",
        IncCalloutBtnBuff     = "Call: Buffs",
        IncCalloutBtnHealers  = "Call: List Our Healers",
        IncCalloutBtnWin      = "Call: Who Wins and When",
    }
    for buttonName, text in pairs(names) do
        _G["BINDING_NAME_CLICK " .. buttonName .. ":LeftButton"] = text
    end
    BINDING_NAME_INCOMINGBG_TOGGLE    = "Toggle Main Window"
    BINDING_NAME_INCOMINGBG_TOGGLEMAP = "Toggle Battleground Map"
    BINDING_NAME_INCOMINGBG_TOGGLESTATS = "Toggle PvP Stats"
end

-- Healer roster
-- Built out of combat, where role info is readable. Used by the Healers button
-- and as a fallback for nameplate marks when role checks are blocked in combat.

local healerNameList  = {}
local healerNameCache = {}

local function ConsiderHealer(unit)
    pcall(function()
        if not UnitExists(unit) then return end
        if UnitGroupRolesAssigned(unit) ~= "HEALER" then return end
        local name = GetUnitName(unit, true)
        if name and not healerNameCache[name] then
            healerNameCache[name] = true
            healerNameList[#healerNameList + 1] = name
        end
    end)
end

local function RebuildHealerCache()
    wipe(healerNameList)
    wipe(healerNameCache)
    local count = GetNumGroupMembers()
    if IsInRaid() then
        for i = 1, count do ConsiderHealer("raid" .. i) end
    elseif IsInGroup() then
        ConsiderHealer("player")
        for i = 1, count - 1 do ConsiderHealer("party" .. i) end
    end
end

-- Fits as many healer names as possible into one chat message
local function BuildHealerMessage()
    local total = #healerNameList
    if total == 0 then
        return "[Incoming-BG] We have no healers. Good luck!"
    end
    local prefix = "[Incoming-BG] Healers on our team: "
    local suffix = ". Now you know who to peel for."
    local shown = {}
    for i = 1, total do
        local remaining = total - i
        local more = (remaining > 0) and (" +" .. remaining .. " more") or ""
        local candidate = prefix .. table.concat(shown, ", ") .. ((#shown > 0) and ", " or "") .. healerNameList[i] .. more .. suffix
        if #candidate > MAX_CHAT_BYTES then break end
        shown[#shown + 1] = healerNameList[i]
    end
    local remaining = total - #shown
    local more = (remaining > 0) and (" +" .. remaining .. " more") or ""
    return Utf8Truncate(prefix .. table.concat(shown, ", ") .. more .. suffix, MAX_CHAT_BYTES)
end

-- Macro building

local function ChatMacro(cmd, body)
    return cmd .. " " .. Utf8Truncate(body, MAX_CHAT_BYTES)
end

-- ============================================================
-- Base Picker
-- Right click any location call button to send that call for any base on
-- the current map instead of where you're standing. Left click is unchanged.
--
-- How it stays combat safe: out of combat, each call button gets one finished
-- macro per base stored on it as an attribute. Right click runs a secure
-- snippet that copies those macros onto the picker's buttons and shows the
-- picker. Secure snippets are allowed to do this even in combat.
-- ============================================================

local BasePicker = {}
do
    local MAX_PICKS   = 8
    local PICK_WIDTH  = 130
    local PICK_HEIGHT = 20
    local PICK_GAP    = 4
    local HEADER      = 24

    -- Backup names for BGs whose map markers aren't readable yet
    local FALLBACK_BASES = {
        ["Arathi Basin"]       = { "Stables", "Gold Mine", "Blacksmith", "Lumber Mill", "Farm" },
        ["Battle for Gilneas"] = { "Lighthouse", "Waterworks", "Mines" },
        ["Eye of the Storm"]   = { "Mage Tower", "Draenei Ruins", "Blood Elf Tower", "Fel Reaver Ruins" },
        ["Isle of Conquest"]   = { "Docks", "Hangar", "Workshop", "Quarry", "Refinery" },
    }

    local baseNames = {}

    -- Every button that includes a location gets a picker, worded the same
    -- way its left click call is worded.
    local pickSpecs = {}
    for i = 1, #locationButtons do
        local spec = locationButtons[i]
        pickSpecs[#pickSpecs + 1] = {
            button = spec.button,
            label  = spec.prefix .. " Incoming",
            body   = function(base) return spec.prefix .. " Incoming at " .. base end,
        }
    end
    for i = 1, #messageButtons do
        local spec = messageButtons[i]
        if spec.locationJoin then
            pickSpecs[#pickSpecs + 1] = {
                button = spec.button,
                label  = spec.button:GetText(),
                body   = function(base) return GetMessage(spec.type, spec.fallback) .. spec.locationJoin .. base end,
            }
        end
    end

    -- Picker frame, attached to the side of the main window (side set by BasePicker.Position)
    local picker = CreateFrame("Frame", "IncCalloutBasePicker", IncCallout, "SecureFrameTemplate,BackdropTemplate")
    picker:SetPoint("TOPLEFT", IncCallout, "TOPRIGHT", 4, 0)
    picker:SetSize(PICK_WIDTH + 10, HEADER + 4)
    picker:SetClampedToScreen(true)
    picker:SetFrameLevel(IncCallout:GetFrameLevel() + 10)
    picker:SetBackdrop({
        bgFile   = "Interface/Tooltips/UI-Tooltip-Background",
        edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    picker:SetBackdropColor(0, 0, 0, 0.9)
    picker:Hide()

    local title = picker:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", picker, "TOPLEFT", 8, -8)
    title:SetPoint("TOPRIGHT", picker, "TOPRIGHT", -22, -8)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)

    -- The secure snippet writes which call is being sent; this shows it as the title
    picker:SetScript("OnAttributeChanged", function(_, name, value)
        if name == "label" and type(value) == "string" then
            if value:sub(-3) == " to" then title:SetText(value .. ":") else title:SetText(value .. " at:") end
        end
    end)

    -- Small X that closes the picker without sending anything (secure, works in combat)
    local close = CreateFrame("Button", nil, picker, "SecureHandlerClickTemplate")
    close:SetSize(16, 16)
    close:SetPoint("TOPRIGHT", picker, "TOPRIGHT", -4, -4)
    local closeText = close:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    closeText:SetPoint("CENTER")
    closeText:SetText("X")
    closeText:SetTextColor(1, 0.3, 0.3)
    close:RegisterForClicks("AnyUp")
    close:SetFrameRef("picker", picker)
    close:SetAttribute("_onclick", [[ self:GetFrameRef("picker"):Hide() ]])

    -- One secure button per base
    local pickButtons = {}
    for i = 1, MAX_PICKS do
        local b = CreateFrame("Button", "IncCalloutPick" .. i, picker, "SecureActionButtonTemplate,BackdropTemplate")
        b:SetSize(PICK_WIDTH, PICK_HEIGHT)
        AttachLabel(b, "")
        b:SetAttribute("type", "macro")
        b:SetAttribute("macrotext", "")
        b:RegisterForClicks("AnyUp", "AnyDown")
        b:SetPoint("TOP", picker, "TOP", 0, -(HEADER + (i - 1) * (PICK_HEIGHT + PICK_GAP)))
        StyleButton(b)
        b:Hide()
        pickButtons[i] = b
    end

    -- Highlight the base you're standing at whenever the picker opens
    picker:SetScript("OnShow", function()
        local here = GetSubZoneText()
        local fc = IncDB and IncDB.fontColor
        for i = 1, #baseNames do
            local fs = pickButtons[i]:GetFontString()
            if baseNames[i] == here then
                fs:SetText(baseNames[i] .. " (you)")
                fs:SetTextColor(0.2, 1, 0.2, 1)
            else
                fs:SetText(baseNames[i])
                if fc then fs:SetTextColor(fc.r, fc.g, fc.b, fc.a or 1)
                else fs:SetTextColor(1, 1, 1, 1) end
            end
        end
    end)

    -- Secure header that owns the right click and pick snippets
    local header = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
    header:SetFrameRef("picker", picker)
    for i = 1, MAX_PICKS do
        header:SetFrameRef("pick" .. i, pickButtons[i])
    end

    -- Picking a base: let the macro send, then close on release
    for i = 1, MAX_PICKS do
        header:WrapScript(pickButtons[i], "OnClick", [[
            if not down then
                owner:GetFrameRef("picker"):Hide()
            end
        ]])
    end

    -- Right click on a call button: load its per base macros into the picker and open it.
    -- Returning false stops the button's own macro so right click never sends anything.
    local OPEN_SNIPPET = [[
        if button ~= "RightButton" then return end
        if down then return false end
        local picker = owner:GetFrameRef("picker")
        local count = picker:GetAttribute("count") or 0
        if count == 0 then return false end
        if picker:IsShown() and picker:GetAttribute("caller") == self:GetName() then
            picker:Hide()
            return false
        end
        for i = 1, count do
            owner:GetFrameRef("pick" .. i):SetAttribute("macrotext", self:GetAttribute("pick-macro-" .. i) or "")
        end
        picker:SetAttribute("caller", self:GetName())
        picker:SetAttribute("label", self:GetAttribute("pick-label"))
        picker:Hide()
        picker:Show()
        return false
    ]]

    for i = 1, #pickSpecs do
        local ps = pickSpecs[i]
        ps.button:SetAttribute("pick-label", ps.label)
        header:WrapScript(ps.button, "OnClick", OPEN_SNIPPET)
    end

    -- Reads base names from the markers Blizzard places on the BG map
    local function ReadMapBases()
        local found = {}
        pcall(function()
            local mapID = C_Map.GetBestMapForUnit("player")
            if not mapID or not C_AreaPoiInfo or not C_AreaPoiInfo.GetAreaPOIForMap then return end
            local ids = C_AreaPoiInfo.GetAreaPOIForMap(mapID)
            if type(ids) ~= "table" then return end
            local seen = {}
            for _, id in ipairs(ids) do
                local info = C_AreaPoiInfo.GetAreaPOIInfo(mapID, id)
                local name = info and info.name
                if type(name) == "string" and name ~= "" and not seen[name] then
                    seen[name] = true
                    found[#found + 1] = name
                    if #found >= MAX_PICKS then break end
                end
            end
        end)
        return found
    end

    -- Rebuilds the base list and every per base macro. Out of combat only.
    function BasePicker.Refresh(cmd)
        if InCombatLockdown() then return end

        local names = {}
        if IsInBattleground() then
            names = ReadMapBases()
            if #names == 0 then
                local fallback = FALLBACK_BASES[GetRealZoneText() or ""]
                if fallback then
                    for i = 1, #fallback do names[i] = fallback[i] end
                end
            end
        end

        wipe(baseNames)
        for i = 1, #names do baseNames[i] = names[i] end
        local count = #baseNames

        picker:SetAttribute("count", count)
        picker:SetHeight(HEADER + count * (PICK_HEIGHT + PICK_GAP) + 4)
        for i = 1, MAX_PICKS do
            local b = pickButtons[i]
            if i <= count then
                b:SetText(baseNames[i])
                b:Show()
            else
                b:SetAttribute("macrotext", "")
                b:Hide()
            end
        end
        if count == 0 and picker:IsShown() then picker:Hide() end

        for i = 1, #pickSpecs do
            local ps = pickSpecs[i]
            for n = 1, MAX_PICKS do
                if n <= count then
                    ps.button:SetAttribute("pick-macro-" .. n, ChatMacro(cmd, ps.body(baseNames[n])))
                else
                    ps.button:SetAttribute("pick-macro-" .. n, nil)
                end
            end
        end

        BasePicker.Position()
    end

    function BasePicker.Count()
        return #baseNames
    end

    -- A copy of the current map's base names, in map order
    function BasePicker.Names()
        local copy = {}
        for i = 1, #baseNames do copy[i] = baseNames[i] end
        return copy
    end

    -- Puts the picker on the left or right of the main window. "auto" picks
    -- whichever side has more screen room. Out of combat only, but the main
    -- window can't move in combat anyway, so the last placement stays valid.
    function BasePicker.Position()
        if InCombatLockdown() then return end
        local side = (IncDB and IncDB.pickerSide) or "auto"

        if side == "auto" then
            local left, right = IncCallout:GetLeft(), IncCallout:GetRight()
            if left and right then
                local ratio = IncCallout:GetEffectiveScale() / UIParent:GetEffectiveScale()
                local roomLeft  = left * ratio
                local roomRight = UIParent:GetWidth() - right * ratio
                side = (roomRight >= roomLeft) and "right" or "left"
            else
                side = "right"
            end
        end

        picker:ClearAllPoints()
        if side == "left" then
            picker:SetPoint("TOPRIGHT", IncCallout, "TOPLEFT", -4, 0)
        else
            picker:SetPoint("TOPLEFT", IncCallout, "TOPRIGHT", 4, 0)
        end
    end

    -- Re-place the picker whenever the main window is dragged somewhere new
    IncCallout:HookScript("OnDragStop", function() BasePicker.Position() end)
    locationArea:HookScript("OnDragStop", function() BasePicker.Position() end)

    -- Tooltip on every button that has a picker
    local function ShowPickTooltip(self)
        if TipsOff() then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self:GetText() or "Callout", 1, 1, 1)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Left click: call for your location", 1, 1, 1, true)
        GameTooltip:AddLine("Right click: call for any other base", 0, 1, 0, true)
        if #baseNames == 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Base picking works in battlegrounds with bases.", 0.6, 0.6, 0.6, true)
        end
        GameTooltip:Show()
    end

    for i = 1, #pickSpecs do
        local b = pickSpecs[i].button
        b:HookScript("OnEnter", ShowPickTooltip)
        b:HookScript("OnLeave", GameTooltip_Hide)
    end

    function BasePicker.Close()
        if not InCombatLockdown() and picker:IsShown() then picker:Hide() end
    end
end


-- ============================================================
-- Tactical Grid
-- One row per spot on the map with every call for that spot, so you can
-- call a fight anywhere in one click, even one you can only see from
-- somewhere else.
--   Base maps (Arathi Basin, Eye of the Storm, Gilneas): 1 to 5+, Help,
--   Safe and OMW on every base.
--   Flag maps (Warsong Gulch): INC, EFC, FC, Help and OMW on every spot.
-- Each map has a written layout with its rows and a bottom row of map
-- wide calls. Maps without one (Deepwind and others)
-- use the points on the live map, 1 to 6 of them, as base rows.
-- The header shows who wins and when; clicking it sends the win call.
-- Every button is a secure macro button, written out of combat.
-- Built inside its own function so its many locals stay within Lua's
-- limit of 200 per function.
-- ============================================================
;(function()
    local MAX_ROWS, MAX_CALLS, MAX_BOTTOM, MAX_MORE, MAX_SECTIONS = 22, 8, 6, 6, 4
    local SECTION_H = 16
    local PAD, ROW_H, GAP, SPLIT = 8, 22, 3, 8
    local HEADER_H, MSG_H = 68, 18
    local TIMER_H = 20           -- the objective timer line above the message line
    local STATUS_W = 58          -- capture countdown at the end of each base row
    -- Capture times when the game doesn't share the countdown, by map
    local CAPTURE_TIME = { ["Alterac Valley"] = (WOW_PROJECT_ID == WOW_PROJECT_MAINLINE) and 242 or 301 }
    local DEFAULT_CAPTURE_TIME = 60
    local MORE_INDENT = 12
    local FALLBACK_MAX = 6

    -- Colors by call type, like a traffic light: red is danger, green is good
    local TYPE_COLORS = {
        inc  = { 0.78, 0.16, 0.16 },
        help = { 0.88, 0.48, 0.10 },
        safe = { 0.18, 0.58, 0.22 },
        fc   = { 0.18, 0.58, 0.22 },
        omw  = { 0.14, 0.40, 0.84 },
        map  = { 0.32, 0.38, 0.48 },
        stealth = { 0.46, 0.26, 0.72 },
        def  = { 0.12, 0.50, 0.50 },
        leaving = { 0.40, 0.40, 0.46 },
    }

    -- What each kind of row holds. msg: the message list it uses; count:
    -- the number sent in {n}; color: its TYPE_COLORS entry.
    local ROW_CALLS = {
        base = {
            { label = "1",    width = 22, msg = "gridInc",  count = "1",  color = "inc", from = true },
            { label = "2",    width = 22, msg = "gridInc",  count = "2",  color = "inc", from = true },
            { label = "3",    width = 22, msg = "gridInc",  count = "3",  color = "inc", from = true },
            { label = "4",    width = 22, msg = "gridInc",  count = "4",  color = "inc", from = true },
            { label = "5+",   width = 28, msg = "gridInc",  count = "5+", color = "inc", from = true },
            { label = "HELP", width = 50, msg = "gridHelp", color = "help", split = true, def = true },
            { label = "SAFE", width = 48, msg = "gridSafe", color = "safe", def = true },
            { label = "OMW",  width = 48, msg = "gridOmw",  color = "omw" },
        },
        flag = {
            { label = "INC",  width = 44, msg = "gridFlagInc", color = "inc", from = true },
            { label = "EFC",  width = 44, msg = "gridEfc",     color = "inc", from = true },
            { label = "FC",   width = 40, msg = "gridFc",      color = "fc" },
            { label = "HELP", width = 50, msg = "gridHelp",    color = "help", split = true },
            { label = "OMW",  width = 48, msg = "gridOmw",     color = "omw" },
        },
        -- Epic maps: many spots, so a short set of calls on each
        epic = {
            { label = "INC",  width = 44, msg = "gridFlagInc", color = "inc", from = true },
            { label = "HELP", width = 50, msg = "gridHelp",    color = "help", def = true },
            { label = "SAFE", width = 48, msg = "gridSafe",    color = "safe", def = true },
            { label = "OMW",  width = 48, msg = "gridOmw",     color = "omw" },
        },
    }

    -- The MORE line under each row
    local MORE_CALLS = {
        base = {
            { label = "ROGUE",   width = 56, msg = "gridRogue",   color = "stealth" },
            { label = "STEALTH", width = 66, msg = "gridStealth", color = "stealth" },
            { label = "DEF",     width = 44, msg = "gridDef",     color = "def", def = true },
            { label = "LEAVING", width = 66, msg = "gridLeaving", color = "leaving" },
        },
        flag = {
            { label = "ROGUE",   width = 56, msg = "gridRogue",   color = "stealth" },
            { label = "STEALTH", width = 66, msg = "gridStealth", color = "stealth" },
        },
        epic = {
            { label = "STEALTH", width = 66, msg = "gridStealth", color = "stealth" },
            { label = "DEF",     width = 44, msg = "gridDef",     color = "def", def = true },
        },
        -- Base maps with a flag you carry to a base you hold (Eye of the
        -- Storm, Darkspear Islands): the base line plus EFC and FC, so you
        -- can call where the flag is headed
        baseflag = {
            { label = "ROGUE",   width = 56, msg = "gridRogue",   color = "stealth" },
            { label = "STEALTH", width = 66, msg = "gridStealth", color = "stealth" },
            { label = "DEF",     width = 44, msg = "gridDef",     color = "def", def = true },
            { label = "LEAVING", width = 66, msg = "gridLeaving", color = "leaving" },
            { label = "EFC",     width = 44, msg = "gridEfc",     color = "inc", from = true },
            { label = "FC",      width = 40, msg = "gridFc",      color = "fc" },
        },
    }

    -- Map wide calls for the bottom row
    local MAP_CALLS = {
        getFlag    = { label = "GET FLAG",   text = "Get the flag!" },
        killEfc    = { label = "KILL EFC",   text = "Kill the EFC!" },
        protectFc  = { label = "PROTECT FC", text = "Protect our FC!" },
        holdFlag   = { label = "HOLD FLAG",  text = "Hold the flag, don't cap yet!" },
        returnFlag = { label = "RETURN",     text = "Return our flag!" },
        regroup    = { label = "REGROUP",    text = "Regroup!" },
        push       = { label = "PUSH BOSS",  text = "Push to their boss!" },
        defBoss    = { label = "DEF BOSS",   text = "Defend our boss!" },
        recap      = { label = "RECAP",      text = "Recap our towers and graveyards!" },
    }

    -- Written layouts. name goes in messages, label on the row, short is
    -- used when Short Base Names is on.
    local LAYOUTS = {
        ["Arathi Basin"] = {
            kind = "base",
            rows = {
                { name = "Blacksmith",  short = "BS" },
                { name = "Farm",        short = "FARM" },
                { name = "Gold Mine",   short = "GM" },
                { name = "Lumber Mill", short = "LM" },
                { name = "Stables",     short = "ST" },
            },
        },
        ["Eye of the Storm"] = {
            kind = "base",
            rows = {
                { name = "Mage Tower",       short = "MT" },
                { name = "Draenei Ruins",    short = "DR" },
                { name = "Blood Elf Tower",  short = "BE" },
                { name = "Fel Reaver Ruins", short = "FR" },
            },
            moreKind = "baseflag",
            bottom = { "getFlag", "killEfc", "protectFc" },
        },
        ["Battle for Gilneas"] = {
            kind = "base",
            rows = {
                { name = "Lighthouse", short = "LH" },
                { name = "Waterworks", short = "WW" },
                { name = "Mines",      short = "MINES" },
            },
        },
        ["Warsong Gulch"] = {
            kind = "flag",
            rows = {
                { name = "Ally FR",     label = "ALLY FR" },
                { name = "Ally GY",     label = "ALLY GY" },
                { name = "Ally Ramp",   label = "ALLY RAMP" },
                { name = "Ally Roof",   label = "ALLY ROOF" },
                { name = "Ally Tunnel", label = "ALLY TUN" },
                { name = "Horde FR",    label = "HORDE FR" },
                { name = "Horde GY",    label = "HORDE GY" },
                { name = "Horde Ramp",  label = "HORDE RAMP" },
                { name = "Horde Roof",  label = "HORDE ROOF" },
                { name = "Horde Tunnel",label = "HORDE TUN" },
                { name = "Mid",         label = "MID" },
            },
            bottom = { "killEfc", "protectFc", "returnFlag", "regroup" },
        },
    }
    LAYOUTS["Twin Peaks"] = {
        kind = "flag",
        rows = {
            { name = "Ally FR",    label = "ALLY FR" },
            { name = "Ally Base",  label = "ALLY BASE" },
            { name = "Ally GY",    label = "ALLY GY" },
            { name = "Mid",        label = "MID" },
            { name = "Water",      label = "WATER" },
            { name = "Horde GY",   label = "HORDE GY" },
            { name = "Horde Base", label = "HORDE BASE" },
            { name = "Horde FR",   label = "HORDE FR" },
        },
        bottom = { "killEfc", "protectFc", "returnFlag", "regroup" },
    }
    -- Darkspear Islands (WoW Forever): four bases plus the Darkspear Flag in
    -- the middle, carried to a base your team holds, like Eye of the Storm
    LAYOUTS["Darkspear Islands"] = {
        kind = "base",
        rows = {
            { name = "Camp",            short = "CAMP" },
            { name = "Shipwreck Cove",  short = "COVE" },
            { name = "Mid",             short = "MID", noCapture = true },   -- the flag, not a base
            { name = "Ruins",           short = "RUINS" },
            { name = "Abandoned Tower", short = "TOWER" },
        },
        moreKind = "baseflag",
        bottom = { "getFlag", "killEfc", "protectFc", "holdFlag" },
    }
    LAYOUTS["Isle of Conquest"] = {
        kind = "base",
        rows = {
            { name = "Docks",    short = "DOCKS" },
            { name = "Hangar",   short = "HANG" },
            { name = "Workshop", short = "WS" },
            { name = "Quarry",   short = "QUAR" },
            { name = "Refinery", short = "REF" },
        },
        bottom = { "push", "defBoss", "regroup" },
    }
    -- Alterac Valley: three sections you can fold up out of combat
    LAYOUTS["Alterac Valley"] = {
        kind = "epic",
        rows = {
            { section = "ALLIANCE SIDE" },
            { name = "Dun Baldar",              label = "DUN BALDAR",  short = "DB" },
            { name = "Dun Baldar North Bunker", label = "DB NORTH",    short = "DBN" },
            { name = "Dun Baldar South Bunker", label = "DB SOUTH",    short = "DBS" },
            { name = "Stormpike Graveyard",     label = "SP GY",       short = "SPGY" },
            { name = "Stormpike Aid Station",   label = "AID STATION", short = "AID" },
            { name = "Icewing Bunker",          label = "ICEWING",     short = "IW" },
            { name = "Stonehearth Graveyard",   label = "SH GY",       short = "SHGY" },
            { name = "Stonehearth Bunker",      label = "STONEHEARTH", short = "SH" },
            { name = "Irondeep Mine",           label = "IRONDEEP",    short = "IDM" },
            { section = "MIDDLE" },
            { name = "Snowfall Graveyard",      label = "SNOWFALL",    short = "SF" },
            { name = "Field of Strife",         label = "FIELD",       short = "FIELD" },
            { section = "HORDE SIDE" },
            { name = "Iceblood Graveyard",      label = "IB GY",       short = "IBGY" },
            { name = "Iceblood Tower",          label = "IB TOWER",    short = "IBT" },
            { name = "Tower Point",             label = "TOWER POINT", short = "TP" },
            { name = "Coldtooth Mine",          label = "COLDTOOTH",   short = "CTM" },
            { name = "Frostwolf Graveyard",     label = "FW GY",       short = "FWGY" },
            { name = "West Frostwolf Tower",    label = "WEST FW",     short = "WFW" },
            { name = "East Frostwolf Tower",    label = "EAST FW",     short = "EFW" },
            { name = "Frostwolf Relief Hut",    label = "RELIEF HUT",  short = "HUT" },
            { name = "Frostwolf Keep",          label = "FW KEEP",     short = "FWK" },
        },
        bottom = { "push", "defBoss", "recap", "regroup" },
    }
    -- Each layout knows its own map name (folded sections are saved by it)
    for key, layout in pairs(LAYOUTS) do layout.key = key end
    -- Other versions of the same map share its layout
    LAYOUTS["Arathi Blizzard"] = LAYOUTS["Arathi Basin"]
    LAYOUTS["Korrak's Revenge"] = LAYOUTS["Alterac Valley"]

    -- The spots in a layout, without the section headers
    local function Spots(layout)
        local out = {}
        for _, entry in ipairs(layout.rows) do
            if not entry.section then out[#out + 1] = entry end
        end
        return out
    end

    -- Maps the preview can show, in the order the options list them
    -- The battlegrounds each game has, for the preview list. WoW Forever has
    -- four, in level order: Warsong Gulch (10), Arathi Basin (20), Darkspear
    -- Islands (30) and Alterac Valley (51). Battle for Gilneas is in its game
    -- files but can't be queued, so it isn't offered there.
    local PREVIEW_MAPS = addonNamespace.S.IS_FOREVER and {
        "Warsong Gulch", "Arathi Basin", "Darkspear Islands", "Alterac Valley",
    } or {
        "Arathi Basin", "Eye of the Storm", "Battle for Gilneas", "Darkspear Islands", "Isle of Conquest",
        "Warsong Gulch", "Twin Peaks", "Alterac Valley",
    }

    -- Short names for live map points on maps without a written layout
    local function ShortName(base)
        local initials = ""
        for word in base:gmatch("%S+") do
            local lw = word:lower()
            if lw ~= "the" and lw ~= "of" then initials = initials .. word:sub(1, 1) end
        end
        if #initials >= 2 then return initials:upper() end
        return base:sub(1, 5):upper()
    end

    -- Message templates: {n} is the count, {base} the spot. A custom
    -- message missing {base} gets it added; a count is added only for the
    -- number buttons. A {n} with no count to fill is dropped.
    local FALLBACK = {
        gridInc = "{n} incoming at {base}", gridHelp = "Need help at {base}!",
        gridSafe = "{base} is safe", gridOmw = "On my way to {base}",
        gridFlagInc = "Incoming at {base}!", gridEfc = "EFC at {base}!", gridFc = "Our FC is at {base}",
        gridRogue = "Rogue at {base}!", gridStealth = "Stealthers at {base}!",
        gridDef = "Defending {base}", gridLeaving = "Leaving {base}, need a defender!",
    }
    local function FillTemplate(template, count, base)
        if not template:find("{base}", 1, true) then template = template .. " at {base}" end
        if count and not template:find("{n}", 1, true) then template = "{n} " .. template end
        template = template:gsub("{base}", function() return base end)
        if count then
            template = template:gsub("{n}", function() return count end)
        else
            template = template:gsub("{n}%s*", "")
        end
        return template
    end
    BaseGrid.FillTemplate = FillTemplate

    local grid = CreateFrame("Frame", "IncCalloutBaseGrid", UIParent, "BackdropTemplate")
    grid:SetSize(360, 200)
    grid:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
    grid:SetFrameStrata("MEDIUM")
    grid:SetClampedToScreen(true)
    grid:SetMovable(true)
    grid:EnableMouse(true)
    grid:RegisterForDrag("LeftButton")
    grid:Hide()

    -- Same rules as the main window: the grid holds secure buttons, so it
    -- can only start or stop moving out of combat. A drag still going when
    -- combat starts is stopped just before the lockdown.
    local gridDragging = false
    local function SaveGridPos()
        if not IncDB then return end
        local point, _, _, x, y = grid:GetPoint(1)
        IncDB.gridPos = { point = point, x = x, y = y }
    end
    grid:SetScript("OnDragStart", function(self)
        if InCombatLockdown() or (IncDB and IncDB.gridLocked) then return end
        gridDragging = true
        self:StartMoving()
    end)
    grid:SetScript("OnDragStop", function(self)
        if gridDragging and not InCombatLockdown() then
            self:StopMovingOrSizing()
            SaveGridPos()
        end
        gridDragging = false
    end)
    local gridDragGuard = CreateFrame("Frame")
    gridDragGuard:RegisterEvent("PLAYER_REGEN_DISABLED")
    gridDragGuard:SetScript("OnEvent", function()
        if gridDragging then
            grid:StopMovingOrSizing()
            SaveGridPos()
            gridDragging = false
        end
    end)

    -- Header: title, the win line (click to call it) and the match time line
    local winBtn = CreateWinCallButton("IncCalloutGridWin", grid)
    winBtn:SetPoint("TOPLEFT", grid, "TOPLEFT", PAD + 20, -6)
    winBtn:SetPoint("TOPRIGHT", grid, "TOPRIGHT", -(PAD + 20), -6)
    winBtn:SetHeight(20)
    -- Who wins and when, in a large font so it reads at a glance
    local winText = winBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    winText:SetAllPoints(winBtn)
    winText:SetJustifyH("CENTER")
    winText:SetWordWrap(false)

    local subText = grid:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subText:SetPoint("TOP", winBtn, "BOTTOM", 0, -2)
    subText:SetHeight(14)
    subText:SetJustifyH("CENTER")
    subText:SetWordWrap(false)

    local line = grid:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", grid, "TOPLEFT", PAD, -(HEADER_H - 3))
    line:SetPoint("TOPRIGHT", grid, "TOPRIGHT", -PAD, -(HEADER_H - 3))
    line:SetHeight(1)
    line:SetColorTexture(0.5, 0.5, 0.5, 0.5)

    -- ========== Toolbar ==========
    -- MORE / LESS   the extra line of calls under every row
    -- REPEAT        sends your last grid call again
    -- - / +         grid size
    -- DEF: n        how many are defending; added to Help, Safe and Def
    -- FROM: spot    where they're coming from; added to incoming calls
    -- REPEAT, DEF and FROM work in combat: secure snippets update the
    -- calls as you click, the same way the Base Picker does.
    local TOOL_Y = -46
    local function ToolLook(b, text)
        AttachLabel(b, text)
        b:GetFontString():SetTextColor(1, 1, 1, 1)
        b:SetBackdrop({
            bgFile   = LSM:Fetch("statusbar", "Blizzard"),
            edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
            tile     = true, tileSize = 12, edgeSize = 7,
            insets   = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        b:SetBackdropColor(0.32, 0.38, 0.48, 1)
    end
    local function ToolTip(b, title, body)
        b:SetScript("OnEnter", function(self)
            if TipsOff() then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(type(title) == "function" and title() or title, 1, 1, 1)
            GameTooltip:AddLine(type(body) == "function" and body() or body, 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
    end

    local moreButton = CreateFrame("Button", nil, grid, "BackdropTemplate")
    moreButton:SetSize(50, 18)
    ToolLook(moreButton, "MORE")
    moreButton:SetScript("OnClick", function()
        if InCombatLockdown() then
            print(CHAT_TAG .. "The grid can't change size in combat. Try again when combat ends.")
            return
        end
        if not IncDB then return end
        IncDB.gridMore = not IncDB.gridMore
        if RebuildMacros then RebuildMacros() end
    end)
    ToolTip(moreButton,
        function() return (IncDB and IncDB.gridMore) and "Less" or "More" end,
        function()
            if IncDB and IncDB.gridMore then return "Hide the extra calls on each row." end
            return "Add Rogue and Stealth to every row, plus Def and Leaving on base maps, and EFC and FC on Eye of the Storm and Darkspear Islands."
        end)

    -- REPEAT: a secure button the grid's calls copy their message onto
    local repeatButton = CreateFrame("Button", "IncCalloutGridRepeat", grid, "SecureActionButtonTemplate,BackdropTemplate")
    repeatButton:SetSize(58, 18)
    ToolLook(repeatButton, "REPEAT")
    repeatButton:SetAttribute("type", "macro")
    repeatButton:SetAttribute("macrotext", "")
    repeatButton:RegisterForClicks("AnyUp", "AnyDown")
    ToolTip(repeatButton, "Repeat", "Sends your last grid call again.")

    local function ScaleBy(step)
        if InCombatLockdown() then
            print(CHAT_TAG .. "The grid can't change size in combat. Try again when combat ends.")
            return
        end
        if not IncDB then return end
        local v = math.floor(((IncDB.gridScale or 1) + step) * 10 + 0.5) / 10
        if v < 0.6 then v = 0.6 elseif v > 1.5 then v = 1.5 end
        IncDB.gridScale = v
        grid:SetScale(v)
    end
    local minusButton = CreateFrame("Button", nil, grid, "BackdropTemplate")
    minusButton:SetSize(18, 18)
    ToolLook(minusButton, "-")
    minusButton:SetScript("OnClick", function() ScaleBy(-0.1) end)
    ToolTip(minusButton, "Smaller", "Makes the grid smaller.")
    local plusButton = CreateFrame("Button", nil, grid, "BackdropTemplate")
    plusButton:SetSize(18, 18)
    ToolLook(plusButton, "+")
    plusButton:SetScript("OnClick", function() ScaleBy(0.1) end)
    ToolTip(plusButton, "Bigger", "Makes the grid bigger.")

    -- DEF and FROM: secure selectors. Left click steps forward, right click
    -- back. Their choice is kept as an attribute the calls read when clicked.
    local SELECT_SNIPPET = [[
        local n = self:GetAttribute("sel-count") or 0
        local i = self:GetAttribute("sel-index") or 0
        if button == "RightButton" then i = i - 1 else i = i + 1 end
        if i > n then i = 0 elseif i < 0 then i = n end
        self:SetAttribute("sel-index", i)
        if i > 0 then
            self:SetAttribute("sel-suffix", self:GetAttribute("sel-suffix-" .. i) or "")
        else
            self:SetAttribute("sel-suffix", "")
        end
    ]]
    local function NewSelector(prefix, width)
        local b = CreateFrame("Button", nil, grid, "SecureHandlerClickTemplate,BackdropTemplate")
        b:SetSize(width, 18)
        ToolLook(b, prefix .. " -")
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetAttribute("_onclick", SELECT_SNIPPET)
        b:SetAttribute("sel-index", 0)
        b:SetAttribute("sel-suffix", "")
        b:SetAttribute("sel-count", 0)
        b.prefix = prefix
        b.labels = {}
        -- Text only, so it is fine to change in combat
        function b:ShowChoice()
            local i = self:GetAttribute("sel-index") or 0
            self:GetFontString():SetText(self.prefix .. " " .. (self.labels[i] or "-"))
        end
        b:HookScript("OnClick", function(self) self:ShowChoice() end)
        return b
    end

    local defButton = NewSelector("DEF:", 58)
    ToolTip(defButton, "Defenders",
        "How many of you are defending. Added to Help, Safe and Def calls, like \"Blacksmith is safe (2 defending)\". Left click for more, right click for fewer.")
    defButton.labels = { [0] = "-", "1", "2", "3", "4", "5+" }
    for i = 1, 5 do
        defButton:SetAttribute("sel-suffix-" .. i, " (" .. defButton.labels[i] .. " defending)")
    end
    defButton:SetAttribute("sel-count", 5)

    local fromButton = NewSelector("FROM:", 118)
    ToolTip(fromButton, "Coming From",
        "Where the enemies are coming from. Added to incoming calls, like \"3 incoming at Blacksmith (from Lumber Mill)\". Left click for the next spot, right click to go back. Set it to - to leave it off.")

    -- Every grid call runs this just before it sends: it adds the DEF and
    -- FROM choices to its message, and copies the result onto REPEAT.
    local selectHeader = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
    selectHeader:SetFrameRef("fromstate", fromButton)
    selectHeader:SetFrameRef("defstate", defButton)
    selectHeader:SetFrameRef("repeat", repeatButton)
    local CALL_SNIPPET = [[
        local m = self:GetAttribute("base-macro")
        if not m or m == "" then return end
        if self:GetAttribute("use-from") then
            m = m .. (owner:GetFrameRef("fromstate"):GetAttribute("sel-suffix") or "")
        end
        if self:GetAttribute("use-def") then
            m = m .. (owner:GetFrameRef("defstate"):GetAttribute("sel-suffix") or "")
        end
        self:SetAttribute("macrotext", m)
        owner:GetFrameRef("repeat"):SetAttribute("macrotext", m)
    ]]

    local function Suffix(b)
        local s = ""
        if b.useFrom then s = s .. (fromButton:GetAttribute("sel-suffix") or "") end
        if b.useDef then s = s .. (defButton:GetAttribute("sel-suffix") or "") end
        return s
    end

    local premadeTag = grid:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    premadeTag:SetPoint("TOPLEFT", grid, "TOPLEFT", PAD, -8)
    premadeTag:SetText("|cffffd100PRE-MADE|r")
    premadeTag:Hide()

    -- Lays the toolbar out; DEF only shows on maps that have it
    local function LayoutToolbar(showDef)
        local x = PAD
        local function put(b)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", grid, "TOPLEFT", x, TOOL_Y)
            b:Show()
            x = x + b:GetWidth() + 4
        end
        put(moreButton)
        put(repeatButton)
        put(minusButton)
        put(plusButton)
        if showDef then put(defButton) else defButton:Hide() end
        put(fromButton)
        return x - 4 + PAD
    end

    -- The last call you clicked, along the bottom edge
    local msgText = grid:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    msgText:SetPoint("BOTTOMLEFT", grid, "BOTTOMLEFT", PAD, 6)
    msgText:SetPoint("BOTTOMRIGHT", grid, "BOTTOMRIGHT", -PAD, 6)
    msgText:SetHeight(12)
    msgText:SetJustifyH("LEFT")
    msgText:SetWordWrap(false)
    local MSG_IDLE = "|cff999999Click a callout to send it. It shows here.|r"
    local msgNormal = MSG_IDLE   -- what the line shows when no enemy capture is running
    local msgAlert = nil         -- an enemy capture warning, shown instead while it runs
    local function SetMsg(text)
        msgNormal = text
        if not msgAlert then msgText:SetText(text) end
    end
    msgText:SetText(MSG_IDLE)

    -- Objective timers (Timers.lua): rez wave, flag respawn, assault stacks,
    -- siege engine and carts, in one line just above the message line
    local timerText = grid:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    timerText:SetPoint("BOTTOMLEFT", grid, "BOTTOMLEFT", PAD, 6 + MSG_H)
    timerText:SetPoint("BOTTOMRIGHT", grid, "BOTTOMRIGHT", -PAD, 6 + MSG_H)
    timerText:SetHeight(TIMER_H - 4)
    timerText:SetJustifyH("CENTER")
    timerText:SetWordWrap(false)

    -- Close X, secure so it works in combat. Closed stays closed for the match.
    local closedThisMatch = false
    local preview = nil   -- map name being previewed outside a match, or nil
    local close = CreateFrame("Button", nil, grid, "SecureHandlerClickTemplate")
    close:SetSize(18, 18)
    close:SetPoint("TOPRIGHT", grid, "TOPRIGHT", -4, -4)
    local closeText = close:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    closeText:SetPoint("CENTER")
    closeText:SetText("X")
    closeText:SetTextColor(1, 0.3, 0.3)
    close:RegisterForClicks("AnyUp")
    close:SetFrameRef("grid", grid)
    close:SetAttribute("_onclick", [[ self:GetFrameRef("grid"):Hide() ]])
    -- Closing the preview ends it; closing in a match keeps it closed for that match
    close:HookScript("OnClick", function()
        if preview then
            preview = nil
        else
            closedThisMatch = true
        end
    end)
    close:SetScript("OnEnter", function(self)
        if TipsOff() then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Close the Tactical Grid", 1, 1, 1)
        GameTooltip:AddLine("It comes back next match. Turn it off under Tactical Grid in the options.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    close:SetScript("OnLeave", GameTooltip_Hide)

    -- Buttons look like the main window's, but carry their own colors
    local function StyleGridButton(b)
        b:GetFontString():SetTextColor(1, 1, 1, 1)
        b:SetBackdrop({
            bgFile   = LSM:Fetch("statusbar", "Blizzard"),
            edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
            tile     = true, tileSize = 12, edgeSize = 7,
            insets   = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        buttonTexts[#buttonTexts + 1] = b:GetFontString()   -- follows the font settings
    end

    local function GridButtonTooltip(self)
        if IncDB and IncDB.showButtonTooltips == false then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self.sendText and (self.sendText .. Suffix(self)) or self:GetText() or "", 1, 1, 1, 1, true)
        GameTooltip:Show()
    end

    -- Shows what a button sent, and rolls new messages for Random Messages
    local lastSent = nil
    local function AfterClick(self, mouse, down)
        if down then return end
        if self.sendText then
            lastSent = self.sendText .. Suffix(self)
            SetMsg((preview and "|cffffd100Preview:|r " or "|cff00ff00Sent:|r ") .. lastSent)
        end
        if IncDB and IncDB.randomMessages and not preview then
            C_Timer.After(0.4, function()
                if not InCombatLockdown() and RebuildMacros then RebuildMacros() end
            end)
        end
    end

    local function NewGridButton(name)
        local b = CreateFrame("Button", name, grid, "SecureActionButtonTemplate,BackdropTemplate")
        b:SetSize(22, ROW_H)
        AttachLabel(b, "")
        b:SetAttribute("type", "macro")
        b:SetAttribute("macrotext", "")
        b:RegisterForClicks("AnyUp", "AnyDown")
        StyleGridButton(b)
        b:SetScript("OnEnter", GridButtonTooltip)
        b:SetScript("OnLeave", GameTooltip_Hide)
        b:HookScript("PostClick", AfterClick)
        selectHeader:WrapScript(b, "OnClick", CALL_SNIPPET)
        b:Hide()
        return b
    end

    repeatButton:HookScript("PostClick", function(_, mouse, down)
        if down then return end
        if lastSent then
            SetMsg((preview and "|cffffd100Preview again:|r " or "|cff00ff00Sent again:|r ") .. lastSent)
        else
            SetMsg("|cff999999Nothing to repeat yet.|r")
        end
    end)

    -- A fixed pool of rows and buttons, filled in for each map
    local rows = {}
    for r = 1, MAX_ROWS do
        local row = { buttons = {} }
        -- Capture display: a bar on the left in the owner's color, a glow
        -- behind the whole row while it's being taken, and a big countdown
        row.hl = grid:CreateTexture(nil, "BACKGROUND", nil, 2)
        row.hl:SetColorTexture(1, 1, 1, 1)
        row.hl:Hide()
        row.bar = grid:CreateTexture(nil, "ARTWORK")
        row.bar:SetColorTexture(1, 1, 1, 1)
        row.bar:SetWidth(3)
        row.bar:Hide()
        row.status = grid:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        row.status:SetJustifyH("LEFT")
        row.status:SetWordWrap(false)
        row.status:Hide()
        row.label = grid:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        row.label:SetJustifyH("LEFT")
        row.label:SetWordWrap(false)
        row.label:Hide()
        for i = 1, MAX_CALLS do
            row.buttons[i] = NewGridButton("IncCalloutGrid" .. r .. "_" .. i)
        end
        row.more = {}
        for i = 1, MAX_MORE do
            row.more[i] = NewGridButton("IncCalloutGrid" .. r .. "_More" .. i)
        end
        rows[r] = row
    end
    local bottomButtons = {}
    for i = 1, MAX_BOTTOM do
        bottomButtons[i] = NewGridButton("IncCalloutGridMap" .. i)
    end

    -- Section headers on big maps. Click to fold a section up or open it.
    -- Folding changes the grid's size, so it only works out of combat.
    local sectionButtons = {}
    for i = 1, MAX_SECTIONS do
        local hb = CreateFrame("Button", nil, grid)
        hb:SetSize(200, SECTION_H)
        local fs = hb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", hb, "LEFT", 0, 0)
        hb:SetFontString(fs)
        hb:SetScript("OnClick", function(self)
            if InCombatLockdown() then
                print(CHAT_TAG .. "Sections can't fold or open in combat. Try again when combat ends.")
                return
            end
            if not IncDB or not self.mapKey then return end
            IncDB.gridCollapsed = IncDB.gridCollapsed or {}
            local m = IncDB.gridCollapsed[self.mapKey] or {}
            IncDB.gridCollapsed[self.mapKey] = m
            m[self.section] = not m[self.section] or nil
            if RebuildMacros then RebuildMacros() end
        end)
        hb:SetScript("OnEnter", function(self)
            if TipsOff() then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.section or "", 1, 1, 1)
            GameTooltip:AddLine("Click to fold this section up or open it again.", 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        hb:SetScript("OnLeave", GameTooltip_Hide)
        hb:Hide()
        sectionButtons[i] = hb
    end

    local function Place()
        grid:ClearAllPoints()
        local pos = IncDB and IncDB.gridPos
        if pos and pos.point then
            grid:SetPoint(pos.point, UIParent, pos.point, pos.x or 0, pos.y or 0)
        else
            grid:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
        end
    end

    local function ApplyLook()
        if IncDB and IncDB.buttonsOnly then
            grid:SetBackdrop({ bgFile = "Interface/Tooltips/UI-Tooltip-Background" })
            grid:SetBackdropColor(0, 0, 0, 0.35)
            return
        end
        local option = borderOptions[(IncDB and IncDB.selectedBorderIndex) or 1] or borderOptions[1]
        grid:SetBackdrop({
            bgFile   = "Interface/Tooltips/UI-Tooltip-Background",
            edgeFile = option.file,
            tile     = false, tileSize = 16, edgeSize = 8,
            insets   = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        local color = (colorOptions[(IncDB and IncDB.selectedColorIndex) or 1] or colorOptions[1]).color
        grid:SetBackdropColor(unpack(color))
    end

    local function ColorButton(b, colorKey)
        local c
        if IncDB and IncDB.gridTypeColors == false then
            local bc = IncDB.buttonColor or { r = 1, g = 0, b = 0, a = 1 }
            c = { bc.r, bc.g, bc.b }
        else
            c = TYPE_COLORS[colorKey] or TYPE_COLORS.map
        end
        b:SetBackdropColor(c[1], c[2], c[3], 1)
    end

    -- call: its ROW_CALLS or MORE_CALLS entry, for the DEF and FROM flags
    local function SetCall(b, text, cmd, call)
        b.sendText = text
        local useFrom = (call and call.from) and true or false
        local useDef = (call and call.def) and true or false
        b.useFrom, b.useDef = useFrom, useDef
        b:SetAttribute("use-from", useFrom)
        b:SetAttribute("use-def", useDef)
        if preview then
            -- Preview sends nothing; the line below shows what it would say
            b:SetAttribute("base-macro", "")
            b:SetAttribute("macrotext", "")
        else
            -- Room is left for the DEF and FROM notes so the line still fits
            local room = (b.useFrom or b.useDef) and (MAX_CHAT_BYTES - 48) or MAX_CHAT_BYTES
            local macro = cmd .. " " .. Utf8Truncate(text, room)
            b:SetAttribute("base-macro", macro)
            b:SetAttribute("macrotext", macro .. Suffix(b))
        end
        b:Show()
    end

    -- The layout for this map: a written one, or rows from the live map
    local function CurrentLayout()
        if preview then return LAYOUTS[preview] end
        local zone = GetRealZoneText() or ""
        if LAYOUTS[zone] then return LAYOUTS[zone] end
        local names = BasePicker.Names()
        if #names == 0 or #names > FALLBACK_MAX then return nil end
        local rowsOut = {}
        for i = 1, #names do rowsOut[i] = { name = names[i], short = ShortName(names[i]) } end
        return { kind = "base", rows = rowsOut }
    end

    -- FROM choices: every spot on this map. A new map starts at "-".
    local function SetFromChoices(layout, short)
        local fresh = (fromButton.layout ~= layout)
        fromButton.layout = layout
        fromButton.labels = { [0] = "-" }
        local spots = Spots(layout)
        for i, spot in ipairs(spots) do
            fromButton.labels[i] = spot.label or spot.short or ShortName(spot.name)
            local name = short and (spot.short or spot.name) or spot.name
            fromButton:SetAttribute("sel-suffix-" .. i, " (from " .. name .. ")")
        end
        fromButton:SetAttribute("sel-count", #spots)
        if fresh then
            fromButton:SetAttribute("sel-index", 0)
            fromButton:SetAttribute("sel-suffix", "")
        else
            local i = fromButton:GetAttribute("sel-index") or 0
            fromButton:SetAttribute("sel-suffix", i > 0 and (fromButton:GetAttribute("sel-suffix-" .. i) or "") or "")
        end
        fromButton:ShowChoice()
    end

    -- Rebuilds every row and its macros for a layout. Out of combat only.
    local function Build(cmd, layout)
        local short = IncDB and IncDB.gridShortCalls
        SetFromChoices(layout, short)
        local toolW = LayoutToolbar(layout.kind ~= "flag")
        local collapsed = (IncDB and IncDB.gridCollapsed and IncDB.gridCollapsed[layout.key]) or {}
        defButton:ShowChoice()
        local calls = ROW_CALLS[layout.kind] or ROW_CALLS.base

        -- Label column fits the longest label
        local labelW = 40
        for _, spot in ipairs(Spots(layout)) do
            local text = spot.label or spot.short or spot.name
            labelW = math.max(labelW, #text * 8 + 6)
        end
        local rowW = 0
        for i, call in ipairs(calls) do
            rowW = rowW + call.width + ((i > 1) and (call.split and SPLIT or GAP) or 0)
        end
        -- Flag maps have many rows and only two extra calls, so the MORE
        -- calls sit at the end of each row instead of on a line of their own
        local more = (IncDB and IncDB.gridMore) and (MORE_CALLS[layout.moreKind or layout.kind] or MORE_CALLS.base) or {}
        local inlineMore = layout.kind ~= "base"
        if inlineMore then
            for _, call in ipairs(more) do rowW = rowW + SPLIT + call.width end
        end
        -- Base maps and Alterac Valley show capture countdowns on each row
        local showCaptures = layout.kind ~= "flag"
        if showCaptures then rowW = rowW + SPLIT + STATUS_W end

        -- Work out which spots get a row: sections fold their spots away
        local placed, sectionsUsed = {}, {}
        local folded = false
        for _, entry in ipairs(layout.rows) do
            if entry.section then
                folded = collapsed[entry.section] and true or false
                sectionsUsed[#sectionsUsed + 1] = { entry = entry, at = #placed + 1, folded = folded }
            elseif not folded and #placed < MAX_ROWS then
                placed[#placed + 1] = entry
            end
        end

        local y = -HEADER_H
        local nextSection = 1
        for r = 1, MAX_ROWS do
            -- Section headers that come before this row
            while sectionsUsed[nextSection] and sectionsUsed[nextSection].at == r do
                local sec, hb = sectionsUsed[nextSection], sectionButtons[nextSection]
                if hb then
                    hb:ClearAllPoints()
                    hb:SetPoint("TOPLEFT", grid, "TOPLEFT", PAD, y)
                    hb.mapKey, hb.section = layout.key, sec.entry.section
                    hb:GetFontString():SetText((sec.folded and "|cffffd100+|r  " or "|cffffd100-|r  ") .. sec.entry.section)
                    hb:Show()
                    y = y - SECTION_H - GAP
                end
                nextSection = nextSection + 1
            end
            local row, spot = rows[r], placed[r]
            if spot then
                local label = spot.label or spot.short or ShortName(spot.name)
                local name = short and (spot.short or spot.name) or spot.name
                row.spot, row.rowY, row.showCaptures = spot, y, showCaptures
                row.labelText = label
                row.label:ClearAllPoints()
                row.label:SetPoint("TOPLEFT", grid, "TOPLEFT", PAD, y - 4)
                row.label:SetSize(labelW, 14)
                row.label:SetText(label)
                row.label:Show()
                local x = PAD + labelW + 4
                for i = 1, MAX_CALLS do
                    local b, call = row.buttons[i], calls[i]
                    if call then
                        if i > 1 then x = x + (call.split and SPLIT or GAP) end
                        b:ClearAllPoints()
                        b:SetSize(call.width, ROW_H)
                        b:SetPoint("TOPLEFT", grid, "TOPLEFT", x, y)
                        b:SetText(call.label)
                        ColorButton(b, call.color)
                        SetCall(b, FillTemplate(GetMessage(call.msg, FALLBACK[call.msg]), call.count, name), cmd, call)
                        x = x + call.width
                    else
                        b.sendText = nil
                        b:SetAttribute("base-macro", "")
                        b:SetAttribute("macrotext", "")
                        b:Hide()
                    end
                end
                -- The MORE calls: at the end of the row on flag maps, otherwise
                -- on their own line, indented under the row
                local mx, my = PAD + MORE_INDENT, y - ROW_H - GAP
                if inlineMore then mx, my = x + SPLIT, y end
                y = y - ROW_H - GAP
                for i = 1, MAX_MORE do
                    local b, call = row.more[i], more[i]
                    if call then
                        b:ClearAllPoints()
                        b:SetSize(call.width, ROW_H)
                        b:SetPoint("TOPLEFT", grid, "TOPLEFT", mx, my)
                        b:SetText(call.label)
                        ColorButton(b, call.color)
                        SetCall(b, FillTemplate(GetMessage(call.msg, FALLBACK[call.msg]), nil, name), cmd, call)
                        mx = mx + call.width + (inlineMore and SPLIT or GAP)
                    else
                        b.sendText = nil
                        b:SetAttribute("base-macro", "")
                        b:SetAttribute("macrotext", "")
                        b:Hide()
                    end
                end
                row.statusX = (inlineMore and #more > 0) and mx or (x + SPLIT)
                row.rowBottom = y + GAP   -- bottom of the call row (MORE line excluded)
                if #more > 0 and not inlineMore then y = y - ROW_H - GAP - 3 end
            else
                row.spot = nil
                row.hl:Hide() row.bar:Hide() row.status:Hide()
                row.label:Hide()
                for i = 1, MAX_CALLS do
                    local b = row.buttons[i]
                    b.sendText = nil
                    b:SetAttribute("base-macro", "")
                    b:SetAttribute("macrotext", "")
                    b:Hide()
                end
                for i = 1, MAX_MORE do
                    local b = row.more[i]
                    b.sendText = nil
                    b:SetAttribute("base-macro", "")
                    b:SetAttribute("macrotext", "")
                    b:Hide()
                end
            end
        end

        -- Section headers after the last row (a folded last section)
        while sectionsUsed[nextSection] do
            local sec, hb = sectionsUsed[nextSection], sectionButtons[nextSection]
            if hb then
                hb:ClearAllPoints()
                hb:SetPoint("TOPLEFT", grid, "TOPLEFT", PAD, y)
                hb.mapKey, hb.section = layout.key, sec.entry.section
                hb:GetFontString():SetText((sec.folded and "|cffffd100+|r  " or "|cffffd100-|r  ") .. sec.entry.section)
                hb:Show()
                y = y - SECTION_H - GAP
            end
            nextSection = nextSection + 1
        end
        for i = nextSection, MAX_SECTIONS do sectionButtons[i]:Hide() end

        -- Bottom row of map wide calls
        local bottom = layout.bottom or {}
        local bx, bottomW = PAD, 0
        if #bottom > 0 then y = y - 3 end
        for i = 1, MAX_BOTTOM do
            local b, key = bottomButtons[i], bottom[i]
            local call = key and MAP_CALLS[key]
            if call then
                local w = #call.label * 8 + 14
                b:ClearAllPoints()
                b:SetSize(w, ROW_H)
                b:SetPoint("TOPLEFT", grid, "TOPLEFT", bx, y)
                b:SetText(call.label)
                ColorButton(b, "map")
                SetCall(b, call.text, cmd, nil)
                bx = bx + w + GAP
            else
                b.sendText = nil
                b:SetAttribute("base-macro", "")
                b:SetAttribute("macrotext", "")
                b:Hide()
            end
        end
        if #bottom > 0 then
            bottomW = bx - GAP - PAD
            y = y - ROW_H - GAP
        end

        local width = math.max(PAD + labelW + 4 + rowW + PAD, PAD + bottomW + PAD, toolW, 300)
        local timersOn = not (IncDB and IncDB.gridTimers == false)
        if timersOn then timerText:Show() else timerText:Hide() end
        grid:SetSize(width, -y + 4 + MSG_H + (timersOn and TIMER_H or 0))
        for r = 1, MAX_ROWS do
            local row = rows[r]
            if row.spot then
                row.hl:ClearAllPoints()
                row.hl:SetPoint("TOPLEFT", grid, "TOPLEFT", PAD - 3, row.rowY + 2)
                row.hl:SetPoint("BOTTOMRIGHT", grid, "TOPLEFT", width - PAD + 3, row.rowY - ROW_H - 2)
                row.bar:ClearAllPoints()
                row.bar:SetPoint("TOPLEFT", grid, "TOPLEFT", PAD - 5, row.rowY)
                row.bar:SetHeight(ROW_H)
                row.status:ClearAllPoints()
                row.status:SetPoint("LEFT", grid, "TOPLEFT", row.statusX, row.rowY - ROW_H / 2)
                row.status:SetWidth(STATUS_W)
                -- Labels move right a touch to clear the owner bar
                row.label:ClearAllPoints()
                row.label:SetPoint("TOPLEFT", grid, "TOPLEFT", PAD + 2, row.rowY - 4)
            end
        end
        subText:SetWidth(width - PAD * 2)
        moreButton:SetText((IncDB and IncDB.gridMore) and "LESS" or "MORE")
        if IncDB and IncDB.premadeMode then premadeTag:Show() else premadeTag:Hide() end
    end

    function BaseGrid.Refresh(cmd)
        if InCombatLockdown() or not IncDB then return end
        local layout
        if preview then
            layout = LAYOUTS[preview]
        elseif IncDB.windowStyle ~= "classic" and IsInBattleground() and not closedThisMatch then
            layout = CurrentLayout()
        end
        if not layout then
            grid:Hide()
            return
        end
        local wasShown = grid:IsShown()
        grid.layout = layout
        Build(cmd or GetInstanceChatCmd(), layout)
        ApplyLook()
        grid:SetScale(IncDB.gridScale or 1)
        if not wasShown then
            Place()
            SetMsg(MSG_IDLE)
        end
        grid:Show()
        if preview then
            winText:SetText("|cffffd100" .. preview .. "|r  Preview")
            subText:SetText("|cffaaaaaaNothing is sent. Drag to move, X to close.|r")
        end
        -- The grid takes over from the main window when it first appears
        if not wasShown and not preview and IncDB.windowStyle == "grid" and IncCallout:IsShown() then
            IncCallout:Hide()
        end
    end

    -- Header lines, every second from the battleground timer. On flag maps
    -- the second line shows who carries each flag when anyone does.
    function BaseGrid.SetHeader(score, sub)
        if preview then return end
        winText:SetText(score or "")
        local carrier = carrierText:GetText()
        if grid.layout and grid.layout.kind == "flag" and carrier and carrier ~= "" then
            subText:SetText(carrier)
        else
            subText:SetText(sub or "")
        end
    end

    function BaseGrid.IsShown() return grid:IsShown() end

    -- Puts the windows in line with the Window Style setting right away,
    -- rather than waiting for the next match. Out of combat only.
    function BaseGrid.ApplyStyle()
        if InCombatLockdown() or not IncDB then return false end
        if RebuildMacros then RebuildMacros() end
        local style = IncDB.windowStyle
        if style == "grid" and grid:IsShown() and not preview and IncCallout:IsShown() then
            IncCallout:Hide()
        elseif style ~= "grid" and not IncCallout:IsShown() and IsInBattleground()
            and not (IncDB.rememberClosed and IncDB.userClosed) then
            IncCallout:Show()
        end
        return true
    end

    -- Pre-made Mode: one switch for the settings a coordinated group wants.
    -- The MORE line, short base names and the short preset for every grid
    -- call. Turning it off puts back exactly what it changed.
    local PREMADE_KEYS = {
        "gridMore", "gridShortCalls", "gridIncIndex", "gridHelpIndex", "gridSafeIndex", "gridOmwIndex",
        "gridFlagIncIndex", "gridEfcIndex", "gridFcIndex", "gridRogueIndex", "gridStealthIndex",
        "gridDefIndex", "gridLeavingIndex",
    }
    function BaseGrid.SetPremade(on)
        if not IncDB or (IncDB.premadeMode or false) == on then return end
        if on then
            local saved = {}
            for _, key in ipairs(PREMADE_KEYS) do saved[key] = IncDB[key] end
            IncDB.premadeSaved = saved
            IncDB.gridMore = true
            IncDB.gridShortCalls = true
            for _, key in ipairs(PREMADE_KEYS) do
                if key:sub(-5) == "Index" then IncDB[key] = 2 end
            end
        else
            local saved = IncDB.premadeSaved or {}
            for _, key in ipairs(PREMADE_KEYS) do
                if saved[key] ~= nil then IncDB[key] = saved[key] end
            end
            IncDB.premadeSaved = nil
        end
        IncDB.premadeMode = on
        if RebuildMacros then RebuildMacros() end
    end

    function BaseGrid.ResetPosition()
        if not InCombatLockdown() then Place() end
    end

    function BaseGrid.PreviewMaps() return PREVIEW_MAPS end

    -- Shows a map's grid outside a match so you can see and place it.
    -- Buttons send nothing; the bottom line shows what they would send.
    function BaseGrid.TogglePreview(mapName)
        if InCombatLockdown() then
            print(CHAT_TAG .. "The Tactical Grid preview can't open in combat.")
            return
        end
        if preview and (mapName == nil or mapName == preview) then
            preview = nil
            grid:Hide()
            if RebuildMacros then RebuildMacros() end
            return
        end
        -- Only this game's maps; anything else (a choice saved on the other
        -- game) falls back to the first one
        local known = false
        for _, m in ipairs(PREVIEW_MAPS) do if m == mapName then known = true end end
        preview = (known and LAYOUTS[mapName]) and mapName or PREVIEW_MAPS[1]
        grid:Hide()   -- so it re-centers on the saved spot and resets the message line
        BaseGrid.Refresh()
    end
    function BaseGrid.IsPreview() return preview ~= nil end
    function BaseGrid.PreviewName() return preview end

    -- /incgrid: prints what the grid has on this map
    function BaseGrid.Debug()
        print(CHAT_TAG .. "Tactical Grid: " .. (grid:IsShown() and "showing" or "hidden")
            .. ", window style: " .. tostring(IncDB and IncDB.windowStyle)
            .. ", in battleground: " .. tostring(IsInBattleground())
            .. ", map: " .. tostring(GetRealZoneText())
            .. (preview and (", previewing " .. preview) or ""))
        local zone = GetRealZoneText() or ""
        if not preview then
            if LAYOUTS[zone] then
                print("  Using the written layout for " .. zone .. ".")
            else
                local names = BasePicker.Names()
                print("  No written layout. Points on the live map: " .. #names
                    .. ((#names > 0) and (" (" .. table.concat(names, ", ") .. ")") or ""))
            end
        end
        local layout = grid.layout
        if not layout or not grid:IsShown() then return end
        for r = 1, MAX_ROWS do
            if not rows[r].buttons[1]:IsShown() then break end
            local parts = {}
            for i = 1, MAX_CALLS do
                local b = rows[r].buttons[i]
                if b:IsShown() and (i == 1 or i >= MAX_CALLS - 3) then
                    parts[#parts + 1] = (b:GetText() or "?") .. ": " .. tostring(b.sendText)
                end
            end
            print("  " .. tostring(rows[r].label:GetText()) .. "  " .. table.concat(parts, "  |  "))
        end
    end

    -- ========== Capture countdowns ==========
    -- Every base row shows who holds it with a colored bar on the left:
    -- green for your team, red for the enemy. While a base is being taken:
    --   the enemy taking it: the whole row glows and pulses red, the name
    --   turns red, a big red countdown shows at the end of the row, and the
    --   bottom line warns "Horde taking Blacksmith 0:42"
    --   your team taking it: a steady green glow and a green countdown
    -- The countdown is the game's own when it shares one; otherwise it
    -- counts from the moment the base turned contested. Only textures and
    -- text change here, so it all keeps working in combat.
    local GOOD = { 0.15, 0.85, 0.25 }
    local BAD = { 1, 0.15, 0.1 }
    local GOLD = { 1, 0.82, 0 }
    local assaultSeen = {}   -- base name -> { team, t0 }
    -- Who held each base when it was last settled, and bases that just
    -- changed hands: name -> { team, untilT }. A base flipping shows on its
    -- row for a few seconds even when no capture was seen (Eye of the Storm
    -- towers change hands with no contested stage on the map).
    local flipSeen = { owner = {}, flips = {}, layout = nil }
    local previewStart = 0

    local function SameBase(a, b)
        if type(a) ~= "string" or type(b) ~= "string" then return false end
        a, b = a:lower(), b:lower()
        return a == b or a:find(b, 1, true) ~= nil or b:find(a, 1, true) ~= nil
    end

    local function Clock(sec)
        sec = math.max(0, math.floor(sec + 0.5))
        return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
    end

    -- A pretend match for Preview, so you can see what a capture looks like
    local function PreviewStates(layout, mine)
        local enemy = (mine == "Horde") and "Alliance" or "Horde"
        -- Only real bases can be captured, so skip spots like Darkspear's Mid
        local spots = {}
        for _, spot in ipairs(Spots(layout)) do
            if not spot.noCapture then spots[#spots + 1] = spot end
        end
        local cycle = (GetTime() - previewStart) % 50
        local out = {}
        if spots[1] then out[#out + 1] = { name = spots[1].name, team = mine } end
        if spots[2] then out[#out + 1] = { name = spots[2].name, team = enemy } end
        if spots[3] then out[#out + 1] = { name = spots[3].name, team = enemy, assaulted = true, secondsLeft = 50 - cycle } end
        if spots[4] then out[#out + 1] = { name = spots[4].name, team = mine, assaulted = true, secondsLeft = 35 } end
        return out
    end

    local function ClearCapture(row)
        row.alarm = false
        row.pulse = false
        row.hl:Hide()
        row.bar:Hide()
        row.status:Hide()
        row.label:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    end

    local function UpdateCaptures()
        local layout = grid.layout
        if not layout then return end
        local mine = MyTeamName() or (preview and "Alliance") or nil
        if flipSeen.layout ~= layout then
            flipSeen.layout = layout
            wipe(flipSeen.owner)
            wipe(flipSeen.flips)
        end
        local states
        if preview then
            states = (layout.kind ~= "flag") and PreviewStates(layout, mine) or {}
        else
            states = (BGMap.BaseStates and BGMap.BaseStates()) or {}
            -- Eye of the Storm towers: the capture bar while you stand in one
            local T = addonNamespace.Timers
            if T and T.CaptureBar then pcall(T.CaptureBar, states) end
        end
        local now = GetTime()
        local alertText, alertLeft, flipAlertT
        for r = 1, MAX_ROWS do
            local row = rows[r]
            local st
            if row.spot and row.showCaptures and not row.spot.noCapture then
                -- Exact name first, so "Dun Baldar" doesn't grab "Dun Baldar North Bunker"
                local want = row.spot.name:lower()
                for _, candidate in ipairs(states) do
                    if type(candidate.name) == "string" and candidate.name:lower() == want then st = candidate break end
                end
                if not st then
                    for _, candidate in ipairs(states) do
                        if SameBase(candidate.name, row.spot.name) then st = candidate break end
                    end
                end
            end
            if not st or not st.team then
                if row.spot then ClearCapture(row) end
                if row.spot then assaultSeen[row.spot.name] = nil end
            else
                local name = row.spot.name
                local ours = (mine ~= nil and st.team == mine)
                local c = ours and GOOD or BAD
                row.bar:SetColorTexture(c[1], c[2], c[3], 1)
                row.bar:Show()
                if st.assaulted then
                    local rec = assaultSeen[name]
                    if not rec or rec.team ~= st.team then
                        rec = { team = st.team, t0 = now }
                        assaultSeen[name] = rec
                    end
                    local left = st.secondsLeft
                        or ((CAPTURE_TIME[layout.key] or DEFAULT_CAPTURE_TIME) - (now - rec.t0))
                    -- Tug of war towers show how far along the capture is
                    local shown = Clock(left)
                    if st.tugOfWar then shown = st.secondsLeft and Clock(st.secondsLeft) or ((st.percent or 0) .. "%") end
                    row.status:SetText(shown)
                    row.status:SetTextColor(c[1], c[2], c[3])
                    row.status:Show()
                    row.hl:SetColorTexture(c[1], c[2], c[3], 1)
                    row.hl:Show()
                    if ours then
                        -- Your team taking it: a softer green flash
                        row.alarm = false
                        row.pulse = true
                        row.label:SetTextColor(GOOD[1], GOOD[2], GOOD[3])
                    else
                        row.alarm = true
                        row.pulse = false
                        row.label:SetTextColor(BAD[1], BAD[2], BAD[3])
                        if not alertLeft or left < alertLeft then
                            flipAlertT = nil
                            alertLeft = left
                            alertText = st.team .. " taking " .. name .. "  " .. shown
                        end
                    end
                else
                    assaultSeen[name] = nil
                    -- Settled owner: note it, and flash the row if it just changed
                    local was = flipSeen.owner[name]
                    flipSeen.owner[name] = st.team
                    if was and was ~= st.team then
                        flipSeen.flips[name] = { team = st.team, untilT = now + 8, t0 = now }
                    end
                    local flip = flipSeen.flips[name]
                    if flip and flip.team == st.team and now < flip.untilT then
                        row.status:SetText(ours and "TAKEN" or "LOST")
                        row.status:SetTextColor(c[1], c[2], c[3])
                        row.status:Show()
                        row.hl:SetColorTexture(c[1], c[2], c[3], 1)
                        row.hl:Show()
                        row.alarm = not ours
                        row.pulse = ours
                        row.label:SetTextColor(c[1], c[2], c[3])
                        -- A capture in progress comes first; otherwise the newest loss
                        if not ours and (not alertText or (flipAlertT and flip.t0 > flipAlertT)) then
                            alertText = st.team .. " took " .. name
                            alertLeft = 9999
                            flipAlertT = flip.t0
                        end
                    else
                        flipSeen.flips[name] = nil
                        row.alarm = false
                        row.pulse = false
                        row.hl:Hide()
                        row.status:Hide()
                        row.label:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
                    end
                end
            end
        end
        -- The bottom line warns about the enemy capture closest to finishing
        if alertText then
            msgAlert = "|cffff3333" .. alertText .. "|r"
            msgText:SetText(msgAlert)
        elseif msgAlert then
            msgAlert = nil
            msgText:SetText(msgNormal)
        end
    end

    -- Pulse every frame; read the map four times a second
    local captureClock = 0
    grid:SetScript("OnUpdate", function(_, elapsed)
        local wave = 0.5 + 0.5 * math.sin(GetTime() * 6)
        for r = 1, MAX_ROWS do
            local row = rows[r]
            if row.alarm then
                row.hl:SetAlpha(0.22 + 0.38 * wave)
                row.status:SetAlpha(0.6 + 0.4 * wave)
            elseif row.pulse then
                row.hl:SetAlpha(0.12 + 0.28 * wave)
                row.status:SetAlpha(0.7 + 0.3 * wave)
            end
        end
        captureClock = captureClock + elapsed
        if captureClock < 0.25 then return end
        captureClock = 0
        UpdateCaptures()
        local T = addonNamespace.Timers
        if T and timerText:IsShown() then
            T.Tick()
            timerText:SetText(T.Line(preview ~= nil))
        end
    end)
    grid:HookScript("OnShow", function() previewStart = GetTime() end)

    -- Leaving a match: the grid goes away during the loading screen, so the
    -- next map decides for itself whether the main window pops up.
    -- New match: a closed grid comes back, and any preview ends.
    local reset = CreateFrame("Frame")
    reset:RegisterEvent("PLAYER_LEAVING_WORLD")
    reset:RegisterEvent("PLAYER_ENTERING_WORLD")
    reset:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_LEAVING_WORLD" then
            if not InCombatLockdown() then grid:Hide() end
            return
        end
        closedThisMatch = false
        preview = nil
        lastSent = nil
        wipe(assaultSeen)
        wipe(flipSeen.owner)
        wipe(flipSeen.flips)
        if not InCombatLockdown() then
            for _, b in ipairs({ defButton, fromButton }) do
                b:SetAttribute("sel-index", 0)
                b:SetAttribute("sel-suffix", "")
                b:ShowChoice()
            end
            repeatButton:SetAttribute("macrotext", "")
        end
    end)
end)()

local SHARE_MESSAGE = "Try Incoming-BG! It adds a GUI for fast battleground calls, just click a button for INC, Send More, FC, and more. No typing needed. Get it and help your team!"

-- Button context
-- Buttons that don't apply where you are get dimmed and do nothing (their
-- keybinds too), and inside arenas the message buttons become arena calls.
-- All of this is set out of combat along with the macros.

-- Battlegrounds known to have team flags (by instance ID). Any battleground
-- where the game reports a flag on the map also counts, so new maps work.
local FLAG_INSTANCES = {
    [489]  = true,  -- Warsong Gulch (classic ID)
    [2106] = true,  -- Warsong Gulch
    [726]  = true,  -- Twin Peaks
    [566]  = true,  -- Eye of the Storm
    [968]  = true,  -- Eye of the Storm (rated)
}
local flagSeenThisMatch = false
local DIM_ALPHA = 0.3

local function CountFlagsOnMap()
    local ok, count = pcall(GetNumBattlefieldFlagPositions)
    if ok and type(count) == "number" and not IsSecretValue(count) then return count end
    return 0
end

local function HasFlags()
    if flagSeenThisMatch then return true end
    local instanceID = select(8, GetInstanceInfo())
    if instanceID and FLAG_INSTANCES[instanceID] then return true end
    if CountFlagsOnMap() > 0 then
        flagSeenThisMatch = true
        return true
    end
    return false
end

-- "arena", "bg" or "world"
local function GetButtonMode()
    if IsInArena() then return "arena" end
    if IsInBattleground() then return "bg" end
    return "world"
end

local function SetButtonActive(button, active)
    button:SetAlpha(active and 1 or DIM_ALPHA)
    if not active then button:SetAttribute("macrotext", "") end
end

-- Flags can spawn a little after the gates open. Once one shows up, rebuild so
-- the EFC and FC buttons light up. In combat, the rebuild that always runs
-- when combat ends picks it up.
function addonNamespace.OnBGTick()
    if flagSeenThisMatch or not IsInBattleground() then return end
    if CountFlagsOnMap() > 0 then
        flagSeenThisMatch = true
        if not InCombatLockdown() then RebuildMacros() end
    end
end

-- Writes every chat button's macrotext. Only possible out of combat.
RebuildMacros = function()
    if InCombatLockdown() or not IncDB then return false end

    local loc   = GetCurrentLocation()
    local cmd   = GetInstanceChatCmd()
    local adapt = IncDB.adaptButtons ~= false
    local mode  = GetButtonMode()
    local inArena = adapt and mode == "arena"
    local hasFlags = (not adapt) or mode ~= "bg" or HasFlags()

    -- Base call buttons: no bases in arenas
    for i = 1, #locationButtons do
        local spec = locationButtons[i]
        spec.button:SetAttribute("macrotext", ChatMacro(cmd, spec.prefix .. " Incoming at " .. loc))
        SetButtonActive(spec.button, not inArena)
    end

    for i = 1, #messageButtons do
        local spec = messageButtons[i]
        if inArena and spec.arena then
            spec.button:SetText(spec.arena.label)
            spec.button:SetAttribute("macrotext", ChatMacro(cmd, GetMessage(spec.arena.type, spec.arena.fallback)))
            SetButtonActive(spec.button, true)
        else
            spec.button:SetText(spec.label)
            local body = GetMessage(spec.type, spec.fallback)
            if spec.locationJoin then
                body = body .. spec.locationJoin .. loc
            end
            spec.button:SetAttribute("macrotext", ChatMacro(cmd, body))
            SetButtonActive(spec.button, not (spec.flagOnly and not hasFlags))
        end
    end

    if IsInGroup() then
        healerButton:SetAttribute("macrotext", ChatMacro(cmd, BuildHealerMessage()))
    else
        healerButton:SetAttribute("macrotext", "/run print('|cffff9900[Incoming-BG]|r Not in a group.')")
    end

    shareButton:SetAttribute("macrotext", ChatMacro(GetShareChatCmd(), SHARE_MESSAGE))

    BasePicker.Refresh(cmd)

    BaseGrid.Refresh(cmd)

    -- One time tip so people find the Base Picker
    if BasePicker.Count() > 0 and not IncDB.pickerTipShown then
        IncDB.pickerTipShown = true
        print(CHAT_TAG .. "Tip: right click any call button to send that call for a different base, like an inc you can see heading to another base.")
    end

    bakedLocation = loc
    UpdateLocationLabel()
    return true
end

-- Random message mode: after a call goes out, roll new messages for next time.
-- Macros can't change in combat, so in combat the roll waits for combat to end.
do
    local rollPending = false
    local function RollAfterClick()
        if not (IncDB and IncDB.randomMessages) or rollPending then return end
        rollPending = true
        C_Timer.After(0.4, function()
            rollPending = false
            if not InCombatLockdown() then RebuildMacros() end
        end)
    end
    for i = 1, #messageButtons do
        messageButtons[i].button:HookScript("PostClick", function(_, mouse)
            if mouse ~= "RightButton" then RollAfterClick() end
        end)
    end
end


-- Window layouts
-- Standard is the classic tall window. Compact is a slim two row bar with
-- smaller buttons and no score, logo or Share button. Secure buttons can only
-- move out of combat, so a layout change made in combat waits for it to end.

local ApplyLayout
do
    local P = IncCallout

    -- Compact button widths. Every layout is packed from BUTTON_LIST below,
    -- so hidden buttons leave no gaps and the window always fits.
    local PAD = 8
    local COMPACT_WIDTH = {
        [button1] = 20, [button2] = 20, [button3] = 20, [button4] = 20, [buttonZerg] = 40,
        [incButton] = 62, [sendMoreButton] = 76, [allClearButton] = 72,
        [healsButton] = 58, [efcButton] = 50, [fcButton] = 54, [buffButton] = 54,
        [healerButton] = 62, [markHealersButton] = 92, [pvpStatsButton] = 68,
    }

    local currentLayout = nil

    -- Every button the player can hide, in the order the packed layouts use.
    -- grid = the larger buttons that sit two to a row in the standard window.
    local BUTTON_LIST = {
        { id = "b1",          button = button1,           name = "1",            row = "loc" },
        { id = "b2",          button = button2,           name = "2",            row = "loc" },
        { id = "b3",          button = button3,           name = "3",            row = "loc" },
        { id = "b4",          button = button4,           name = "4",            row = "loc" },
        { id = "zerg",        button = buttonZerg,        name = "Zerg",         row = "loc" },
        { id = "inc",         button = incButton,         name = "Inc",          row = "grid", arena = "Go" },
        { id = "sendMore",    button = sendMoreButton,    name = "Send More",    row = "grid", arena = "Swap" },
        { id = "allClear",    button = allClearButton,    name = "All Clear",    row = "grid", arena = "CC Healer" },
        { id = "heals",       button = healsButton,       name = "Heals",        row = "grid" },
        { id = "efc",         button = efcButton,         name = "EFC",          row = "grid", arena = "Trinket" },
        { id = "fc",          button = fcButton,          name = "FC",           row = "grid", arena = "Drinking" },
        { id = "buff",        button = buffButton,        name = "Buffs",        row = "grid" },
        { id = "markHealers", button = markHealersButton, name = "Mark Healers", row = "grid" },
        { id = "healers",     button = healerButton,      name = "Healers",      row = "grid" },
        { id = "pvpStats",    button = pvpStatsButton,    name = "PvP Stats",    row = "grid" },
        { id = "share",       button = shareButton,       name = "Share",        row = "share" },
    }
    addonNamespace.S.CallButtonList = BUTTON_LIST

    -- Row 1 with everything showing: 4x20 + 40 + 62 + 76 + 72 + 58 plus 8 gaps = 420
    local COMPACT_MAX_ROW = 420

    -- Width of a button in the standard window's top row
    local function LocWidth(entry)
        if entry.id == "zerg" then return 40 end
        return 20
    end

    -- The top row gets a tighter gap once it holds six buttons, so it keeps
    -- clear of the window edge
    local function LocGap(count)
        return (count >= 6) and 6 or 10
    end

    local function IsHidden(entry)
        local hidden = IncDB and IncDB.hiddenButtons
        return hidden and hidden[entry.id] and true or false
    end

    -- A short text that changes whenever the layout needs redoing
    local function LayoutKey(mode)
        local parts = { mode, (IncDB and IncDB.buttonsOnly) and "bare" or "box" }
        for _, entry in ipairs(BUTTON_LIST) do
            if IsHidden(entry) then parts[#parts + 1] = entry.id end
        end
        return table.concat(parts, ",")
    end

    local function ShowOrHideButtons(compact)
        for _, entry in ipairs(BUTTON_LIST) do
            local show = not IsHidden(entry)
            if entry.row == "share" and compact then show = false end
            entry.button:SetShown(show)
        end
    end

    -- Standard window with some buttons hidden: the base call row is centered,
    -- the rest sit two to a row with no gaps, and the window shrinks to fit.
    local STD_W, STD_TOP, STD_GAP, STD_H = 225, -65, 10, 22
    local function PackStandard()
        local y = STD_TOP
        local loc = {}
        for _, entry in ipairs(BUTTON_LIST) do
            if entry.row == "loc" and not IsHidden(entry) then loc[#loc + 1] = entry end
        end
        if #loc > 0 then
            local total, gap = 0, LocGap(#loc)
            for i, entry in ipairs(loc) do
                total = total + LocWidth(entry) + ((i > 1) and gap or 0)
            end
            local x = math.floor((STD_W - total) / 2)
            for _, entry in ipairs(loc) do
                local w = LocWidth(entry)
                entry.button:ClearAllPoints()
                entry.button:SetSize(w, STD_H)
                entry.button:SetPoint("TOPLEFT", P, "TOPLEFT", x, y)
                x = x + w + gap
            end
            y = y - STD_H - STD_GAP
        end

        local grid = {}
        for _, entry in ipairs(BUTTON_LIST) do
            if entry.row == "grid" and not IsHidden(entry) then grid[#grid + 1] = entry end
        end
        local colX = { 12, 118 }
        for i, entry in ipairs(grid) do
            local col = (i % 2 == 1) and 1 or 2
            local x = colX[col]
            -- A lone button on the last row sits in the middle
            if col == 1 and i == #grid then x = math.floor((STD_W - 95) / 2) end
            entry.button:ClearAllPoints()
            entry.button:SetSize(95, STD_H)
            entry.button:SetPoint("TOPLEFT", P, "TOPLEFT", x, y)
            if col == 2 or i == #grid then y = y - STD_H - STD_GAP end
        end

        local shareShown = not IsHidden(BUTTON_LIST[#BUTTON_LIST])
        locationArea:ClearAllPoints()
        locationArea:SetSize(200, 16)
        if shareShown then
            shareButton:ClearAllPoints()
            shareButton:SetSize(95, STD_H)
            shareButton:SetPoint("BOTTOM", P, "BOTTOM", 0, 10)
            locationArea:SetPoint("BOTTOM", P, "BOTTOM", 0, 38)
            P:SetSize(STD_W, -y + 54)
        else
            locationArea:SetPoint("BOTTOM", P, "BOTTOM", 0, 10)
            P:SetSize(STD_W, -y + 26)
        end
    end

    -- Compact bar with some buttons hidden: buttons sit in a line and wrap to
    -- a new row at the usual bar width, and the bar shrinks to fit.
    local CMP_GAP, CMP_PAD, CMP_H = 4, 8, 20
    local function PackCompact()
        local x, y, rows, widest = CMP_PAD, -CMP_PAD, 0, 0
        for _, entry in ipairs(BUTTON_LIST) do
            if entry.row ~= "share" and not IsHidden(entry) then
                local w = COMPACT_WIDTH[entry.button] or 60
                if rows == 0 then rows = 1 end
                if x > CMP_PAD and (x - CMP_PAD) + w > COMPACT_MAX_ROW then
                    x = CMP_PAD
                    y = y - CMP_H - CMP_GAP
                    rows = rows + 1
                end
                entry.button:ClearAllPoints()
                entry.button:SetSize(w, CMP_H)
                entry.button:SetPoint("TOPLEFT", P, "TOPLEFT", x, y)
                x = x + w + CMP_GAP
                widest = math.max(widest, x - CMP_GAP - CMP_PAD)
            end
        end
        -- Wide enough for the location line and close button
        local width = math.max(CMP_PAD + widest + CMP_PAD, 160)
        local height = CMP_PAD + rows * (CMP_H + CMP_GAP) + 14 + 6
        if rows == 0 then height = CMP_PAD + 14 + 6 end
        P:SetSize(width, height)
        return width
    end

    -- Buttons Only: the buttons packed tight with a 2 pixel edge, and nothing else
    local BARE_PAD = 2
    local function PackBareStandard()
        local loc, grid = {}, {}
        local shareEntry
        for _, entry in ipairs(BUTTON_LIST) do
            if not IsHidden(entry) then
                if entry.row == "loc" then loc[#loc + 1] = entry
                elseif entry.row == "grid" then grid[#grid + 1] = entry
                else shareEntry = entry end
            end
        end
        local locW, locGap = 0, LocGap(#loc)
        for i, entry in ipairs(loc) do
            locW = locW + LocWidth(entry) + ((i > 1) and locGap or 0)
        end
        local gridW = (#grid >= 2) and (95 * 2 + STD_GAP) or ((#grid == 1) and 95 or 0)
        local inner = math.max(locW, gridW, shareEntry and 95 or 0, 20)
        local width = inner + BARE_PAD * 2
        local y = -BARE_PAD

        if #loc > 0 then
            local x = BARE_PAD + math.floor((inner - locW) / 2)
            for _, entry in ipairs(loc) do
                local w = LocWidth(entry)
                entry.button:ClearAllPoints()
                entry.button:SetSize(w, STD_H)
                entry.button:SetPoint("TOPLEFT", P, "TOPLEFT", x, y)
                x = x + w + locGap
            end
            y = y - STD_H - STD_GAP
        end
        local left = BARE_PAD + math.floor((inner - gridW) / 2)
        for i, entry in ipairs(grid) do
            local col = (i % 2 == 1) and 1 or 2
            local x = (col == 1) and left or (left + 95 + STD_GAP)
            if col == 1 and i == #grid then x = BARE_PAD + math.floor((inner - 95) / 2) end
            entry.button:ClearAllPoints()
            entry.button:SetSize(95, STD_H)
            entry.button:SetPoint("TOPLEFT", P, "TOPLEFT", x, y)
            if col == 2 or i == #grid then y = y - STD_H - STD_GAP end
        end
        if shareEntry then
            shareButton:ClearAllPoints()
            shareButton:SetSize(95, STD_H)
            shareButton:SetPoint("TOPLEFT", P, "TOPLEFT", BARE_PAD + math.floor((inner - 95) / 2), y)
            y = y - STD_H - STD_GAP
        end
        local height = (y == -BARE_PAD) and (BARE_PAD * 2 + STD_H) or (-y - STD_GAP + BARE_PAD)
        P:SetSize(width, height)
    end

    local function PackBareCompact()
        local x, y, rows, widest = BARE_PAD, -BARE_PAD, 0, 0
        for _, entry in ipairs(BUTTON_LIST) do
            if entry.row ~= "share" and not IsHidden(entry) then
                local w = COMPACT_WIDTH[entry.button] or 60
                if rows == 0 then rows = 1 end
                if x > BARE_PAD and (x - BARE_PAD) + w > COMPACT_MAX_ROW then
                    x = BARE_PAD
                    y = y - CMP_H - CMP_GAP
                    rows = rows + 1
                end
                entry.button:ClearAllPoints()
                entry.button:SetSize(w, CMP_H)
                entry.button:SetPoint("TOPLEFT", P, "TOPLEFT", x, y)
                x = x + w + CMP_GAP
                widest = math.max(widest, x - CMP_GAP - BARE_PAD)
            end
        end
        local width = math.max(widest, 20) + BARE_PAD * 2
        local height = (rows == 0) and (BARE_PAD * 2 + CMP_H) or (BARE_PAD * 2 + rows * (CMP_H + CMP_GAP) - CMP_GAP)
        P:SetSize(width, height)
    end

    -- Move handle for Buttons Only. It sits just left of the buttons and fades
    -- in while your mouse is over them, since there's no window left to drag.
    local grip = CreateFrame("Frame", nil, P)
    grip:SetSize(16, 16)
    grip:SetPoint("TOPRIGHT", P, "TOPLEFT", -2, 0)
    grip:SetFrameStrata(P:GetFrameStrata())
    grip:EnableMouse(true)
    grip:RegisterForDrag("LeftButton")
    grip.icon = grip:CreateTexture(nil, "OVERLAY")
    grip.icon:SetAllPoints(grip)
    grip.icon:SetTexture("Interface\\CURSOR\\UI-Cursor-Move")
    grip:SetAlpha(0)
    grip:Hide()

    -- In Buttons Only the close X sits just right of the buttons and fades in
    -- with the move handle, so there's always a way to close the window.
    local bareMode = false
    local fadeToken = 0
    local function GripShow()
        if not bareMode then return end
        fadeToken = fadeToken + 1
        if IncDB and not IncDB.isLocked then grip:SetAlpha(1) end
        closeButton:SetAlpha(1)
    end
    local function GripFadeSoon()
        if not bareMode then return end
        fadeToken = fadeToken + 1
        local token = fadeToken
        C_Timer.After(1.5, function()
            if token ~= fadeToken or not bareMode then return end
            if grip:IsMouseOver() or closeButton:IsMouseOver() then return end
            grip:SetAlpha(0)
            closeButton:SetAlpha(0)
        end)
    end
    closeButton:HookScript("OnEnter", GripShow)
    closeButton:HookScript("OnLeave", GripFadeSoon)
    grip:SetScript("OnEnter", function(self)
        GripShow()
        if TipsOff() then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Incoming-BG", 1, 1, 1)
        GameTooltip:AddLine("Drag to move the buttons.", 1, 0.82, 0)
        GameTooltip:AddLine("Lock the window in settings to hide this handle.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function()
        GameTooltip_Hide()
        GripFadeSoon()
    end)
    grip:SetScript("OnDragStart", function() P:GetScript("OnDragStart")(P) end)
    grip:SetScript("OnDragStop", function() P:GetScript("OnDragStop")(P) end)
    for _, entry in ipairs(BUTTON_LIST) do
        entry.button:HookScript("OnEnter", GripShow)
        entry.button:HookScript("OnLeave", GripFadeSoon)
    end

    function IncCallout:IsCompact()
        return currentLayout == "compact"
    end

    ApplyLayout = function()
        if InCombatLockdown() or not IncDB then return false end
        local mode = IncDB.compactMode and "compact" or "standard"
        local want = LayoutKey(mode)
        if want == currentLayout then return true end
        currentLayout = want

        if IncDB.buttonsOnly then
            -- Share follows its checkbox in the standard sizes, never in compact
            ShowOrHideButtons(mode == "compact")
            timerArea:Hide()
            locationArea:Hide()
            logo:Hide()
            if mode == "compact" then PackBareCompact() else PackBareStandard() end
            -- The empty space between buttons lets clicks through to the world
            P:EnableMouse(false)
            bareMode = true
            grip:Show()
            grip:SetAlpha(0)
            closeButton:ClearAllPoints()
            closeButton:SetSize(20, 20)
            closeButton:SetPoint("TOPLEFT", P, "TOPRIGHT", 0, 2)
            closeButton:Show()
            closeButton:SetAlpha(0)
            return true
        end
        bareMode = false
        P:EnableMouse(true)
        grip:Hide()
        locationArea:Show()
        closeButton:Show()
        closeButton:SetAlpha(1)
        ShowOrHideButtons(mode == "compact")

        if mode == "compact" then
            local width = PackCompact()
            shareButton:Hide()
            timerArea:Hide()
            logo:Hide()

            closeButton:ClearAllPoints()
            closeButton:SetSize(20, 20)
            closeButton:SetPoint("BOTTOMRIGHT", P, "BOTTOMRIGHT", -2, 2)

            -- Location line along the bottom, next to the close button
            locationArea:ClearAllPoints()
            locationArea:SetPoint("BOTTOMLEFT", P, "BOTTOMLEFT", PAD, 6)
            locationArea:SetSize(width - PAD - 28, 14)
            locationText:SetJustifyH("LEFT")
        else
            timerArea:Show()
            closeButton:ClearAllPoints()
            closeButton:SetSize(24, 24)
            closeButton:SetPoint("TOPRIGHT", P, "TOPRIGHT", -5, -5)
            locationText:SetJustifyH("CENTER")

            PackStandard()
        end
        return true
    end
end

-- Appearance

local function ApplyButtonColor()
    if not IncDB then return end
    for i = 1, #winCallButtons do winCallButtons[i]:UpdateBadge() end
    if InCombatLockdown() then return end
    local c = IncDB.buttonColor or defaults.profile.buttonColor
    local bg = LSM:Fetch("statusbar", IncDB.statusbarTexture or "Blizzard")
    for i = 1, #buttons do
        local button = buttons[i]
        button:SetBackdrop({
            bgFile = bg, edgeFile = nil, tile = false, tileSize = 0, edgeSize = 16,
            insets = { left = 0, right = 0, top = 0, bottom = 0 },
        })
        button:SetBackdropColor(c.r, c.g, c.b, c.a)
        button:SetBackdropBorderColor(0, 0, 0, 0)
    end
end

local function ApplyFontSettings()
    if not IncDB then return end
    local path = LSM:Fetch("font", IncDB.font or "Friz Quadrata TT") or STANDARD_TEXT_FONT
    local size = IncDB.fontSize or 14
    -- Compact mode uses smaller buttons, so the label size is capped to fit
    if IncDB.compactMode then size = math.min(size, 11) end
    local c = IncDB.fontColor or defaults.profile.fontColor
    -- If the chosen font fails to load, fall back to the game's default font
    if buttonFont:SetFont(path, size, "") == false then
        buttonFont:SetFont(STANDARD_TEXT_FONT, size, "")
    end
    for i = 1, #buttonTexts do
        local label = buttonTexts[i]
        label:SetFontObject(buttonFont)
        label:SetTextColor(c.r, c.g, c.b, c.a or 1)
        label:SetText(label:GetText())  -- forces a redraw with the new font
    end
end

local function ApplyBorder()
    if InCombatLockdown() or not IncDB then return end
    if IncDB.buttonsOnly then
        -- Buttons Only: no background and no border at all
        IncCallout:SetBackdrop(nil)
        BGMap.ApplyLook()
        return
    end
    local option = borderOptions[IncDB.selectedBorderIndex or 1] or borderOptions[1]
    IncCallout:SetBackdrop({
        bgFile   = "Interface/Tooltips/UI-Tooltip-Background",
        edgeFile = option.file,
        tile     = false, tileSize = 16, edgeSize = 8,
        insets   = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    local color = (colorOptions[IncDB.selectedColorIndex or 1] or colorOptions[1]).color
    IncCallout:SetBackdropColor(unpack(color))
    BGMap.ApplyLook()
end

local function ApplyScale()
    if InCombatLockdown() or not IncDB then return end
    IncCallout:SetScale(IncDB.scale or 1)
end

local function ApplyLogo()
    if not IncDB then return end
    IncCallout:SetLogo(IncDB.selectedLogo or "None")
    local c = IncDB.logoColor or defaults.profile.logoColor
    logo:SetVertexColor(c.r, c.g, c.b, c.a)
end

local appearancePending = false

local function ApplyAllAppearance()
    if not IncDB then return end
    ApplyFontSettings()
    ApplyLogo()
    if InCombatLockdown() then
        appearancePending = true
        return
    end
    appearancePending = false
    ApplyLayout()
    ApplyLogo()
    ApplyBorder()
    ApplyScale()
    ApplyButtonColor()
end

IncCallout:SetScript("OnShow", function()
    if not InCombatLockdown() then ApplyButtonColor() end
    UpdateLocationLabel()
end)


-- Healer nameplate marks
-- Client side textures on friendly healer nameplates. Only you can see them.

local healerMark = {
    icon     = "Interface\\AddOns\\IncCallout\\res\\Heal.png",
    enabled  = false,
    textures = {},
}
local forbiddenPlateWarned = false

-- Reads a value only when the game lets us: nil when blocked or secret
local function Plain(f, ...)
    local ok, v = pcall(f, ...)
    if not ok or v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- Healers on my team from the scoreboard, refreshed at most every 3 seconds
local scoreHealers, scoreHealersAt = nil, 0
local function ScoreboardHealers()
    local now = GetTime()
    if now - scoreHealersAt > 3 then
        scoreHealersAt = now
        local EP = addonNamespace.EnemyPanel
        if EP and EP.FriendlyHealers then
            local ok, set = pcall(EP.FriendlyHealers)
            if ok and set then scoreHealers = set end
        end
    end
    return scoreHealers
end

-- Inside a battleground Midnight can lock a nameplate's role and even
-- whether it's a friend. So this tries, in order: the role the game gives,
-- the healer list built out of combat, and the scoreboard. A name on the
-- scoreboard's healer list for my team is a friend by definition.
local function IsFriendlyHealer(unit)
    if Plain(UnitIsPlayer, unit) == false then return false end
    local friend = Plain(UnitIsFriend, "player", unit)
    if friend == false then return false end
    if friend == true and Plain(UnitGroupRolesAssigned, unit) == "HEALER" then return true end
    local okN, name, realm = pcall(UnitName, unit)
    if not okN or type(name) ~= "string" or (issecretvalue and issecretvalue(name)) then return false end
    if type(realm) ~= "string" or (issecretvalue and issecretvalue(realm)) or realm == "" then realm = nil end
    local full = realm and (name .. "-" .. realm) or name
    if healerNameCache[full] or healerNameCache[name] then return true end
    local set = ScoreboardHealers()
    if set and (set[full] or set[name]) then return true end
    return false
end

local function GetOrCreateMark(unitFrame)
    local tex = healerMark.textures[unitFrame]
    if not tex then
        tex = unitFrame:CreateTexture(nil, "OVERLAY")
        tex:SetSize(36, 36)
        tex:SetPoint("TOP", unitFrame, "TOP", 0, 14)
        tex:SetTexture(healerMark.icon)
        tex:Hide()
        healerMark.textures[unitFrame] = tex
    end
    return tex
end

local function WarnForbiddenPlate(unit)
    if forbiddenPlateWarned then return end
    local ok, friendly = pcall(function()
        if UnitIsFriend("player", unit) then return true end
        return false
    end)
    if ok and friendly then
        forbiddenPlateWarned = true
        print(CHAT_TAG .. "Blizzard doesn't allow addons to mark friendly nameplates here, so healer marks can't be shown in this zone.")
    end
end

local function UpdateNameplateMark(unit)
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate or not plate.UnitFrame then
        if healerMark.enabled then WarnForbiddenPlate(unit) end
        return
    end
    local tex = GetOrCreateMark(plate.UnitFrame)
    tex:SetShown(healerMark.enabled and IsInPvP() and IsFriendlyHealer(unit))
end

local function ClearAllHealerMarks()
    for _, tex in pairs(healerMark.textures) do
        tex:Hide()
    end
end

local function RefreshAllHealerMarks()
    if not healerMark.enabled or not IsInPvP() then
        ClearAllHealerMarks()
        return
    end
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if C_NamePlate.GetNamePlateForUnit(unit) then
            pcall(UpdateNameplateMark, unit)
        end
    end
end

-- The game only shows nameplates out of combat when "Always Show Nameplates"
-- (nameplateShowAll) is on. With it off, a teammate's plate, and so the mark,
-- only appears in combat or when you target them. While marking is on we turn
-- it on and put the player's own setting back when marking turns off.
-- Nameplate settings can't be changed in combat, so that waits for combat to end.
local plateCVarFrame = CreateFrame("Frame")
local plateCVarPending = nil   -- "on" or "off" when a change waits for combat to end
local plateCVarToldUser = false

local function ApplyPlateCVars(turnOn)
    if InCombatLockdown() then
        plateCVarPending = turnOn and "on" or "off"
        plateCVarFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    plateCVarPending = nil
    if not IncDB then return end
    if turnOn then
        local changed = {}
        -- Friendly nameplates: without them there's nothing to put a mark on
        local cvar = FriendlyPlateCVar()
        local friends = cvar and GetCVar(cvar)
        if cvar and friends ~= "1" then
            if IncDB.markSavedShowFriends == nil then IncDB.markSavedShowFriends = friends or "0" end
            pcall(SetCVar, cvar, "1")
            changed[#changed + 1] = "Friendly Nameplates"
        end
        local current = GetCVar("nameplateShowAll")
        if current ~= "1" then
            if IncDB.markSavedShowAll == nil then IncDB.markSavedShowAll = current or "0" end
            pcall(SetCVar, "nameplateShowAll", "1")
            changed[#changed + 1] = "Always Show Nameplates"
        end
        if #changed > 0 and not plateCVarToldUser then
            plateCVarToldUser = true
            print(CHAT_TAG .. "Turned on " .. table.concat(changed, " and ") .. " so healer marks can show. Your settings come back when you unmark or leave.")
        end
    else
        if IncDB.markSavedShowFriends ~= nil then
            local cvar = FriendlyPlateCVar()
            if cvar then pcall(SetCVar, cvar, IncDB.markSavedShowFriends) end
            IncDB.markSavedShowFriends = nil
        end
        if IncDB.markSavedShowAll ~= nil then
            pcall(SetCVar, "nameplateShowAll", IncDB.markSavedShowAll)
            IncDB.markSavedShowAll = nil
        end
    end
end

plateCVarFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
plateCVarFrame:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_REGEN_ENABLED" then
        self:UnregisterEvent("PLAYER_REGEN_ENABLED")
        if plateCVarPending then ApplyPlateCVars(plateCVarPending == "on") end
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Safety net: a setting saved by an earlier session that never got put back.
        if not healerMark.enabled and IncDB and (IncDB.markSavedShowAll ~= nil or IncDB.markSavedShowFriends ~= nil) then
            ApplyPlateCVars(false)
        end
    end
end)

local function SetHealerMarking(enabled)
    healerMark.enabled = enabled
    markHealersButton:SetText(enabled and "Unmark" or "Mark Healers")
    if enabled then
        ApplyPlateCVars(true)
        RefreshAllHealerMarks()
        -- Plates that appear because of the setting change get marked by
        -- NAME_PLATE_UNIT_ADDED; this catches any that were already up.
        C_Timer.After(0.5, RefreshAllHealerMarks)
    else
        ClearAllHealerMarks()
        ApplyPlateCVars(false)
    end
end

-- /incmarks: what the healer mark code sees for every nameplate on screen.
-- For bug reports; it changes nothing.
local function DebugHealerMarks()
    local function Show(v)
        if v == nil then return "nil" end
        if issecretvalue and issecretvalue(v) then return "SECRET" end
        return tostring(v)
    end
    local function Try(f, ...)
        local ok, v = pcall(f, ...)
        if not ok then return "BLOCKED" end
        return Show(v)
    end
    print(CHAT_TAG .. "Healer marks: " .. (healerMark.enabled and "ON" or "OFF") .. "  in PvP: " .. tostring(IsInPvP())
        .. "  known healers: " .. #healerNameList)
    if #healerNameList > 0 then print("  healers: " .. table.concat(healerNameList, ", ")) end
    scoreHealersAt = 0
    local set = ScoreboardHealers()
    local names = {}
    for n in pairs(set or {}) do names[#names + 1] = n end
    table.sort(names)
    print("  scoreboard healers on my team: " .. (set and (#names > 0 and table.concat(names, ", ") or "none") or "scoreboard not readable"))
    local plateVar = FriendlyPlateCVar()
    print("  friendly nameplates setting (" .. tostring(plateVar or "not found") .. "): " .. (plateVar and Try(GetCVar, plateVar) or "?")
        .. "  always show nameplates: " .. Try(GetCVar, "nameplateShowAll"))
    local seen = 0
    for i = 1, 40 do
        local unit = "nameplate" .. i
        local plate = C_NamePlate.GetNamePlateForUnit(unit)
        local exists = Try(UnitExists, unit)
        if plate or (exists ~= "false" and exists ~= "nil") then
            seen = seen + 1
            local frame = (plate and plate.UnitFrame) and "yes" or "NO"
            local tex = plate and plate.UnitFrame and healerMark.textures[plate.UnitFrame]
            print(string.format("  %s  exists=%s  friend=%s  role=%s  name=%s  frame=%s  healer=%s  mark=%s",
                unit, exists, Try(UnitIsFriend, "player", unit), Try(UnitGroupRolesAssigned, unit),
                Try(GetUnitName, unit, true), frame, Try(IsFriendlyHealer, unit),
                (tex and tex:IsShown()) and "shown" or "hidden"))
        end
    end
    if seen == 0 then print("  No nameplates of any kind on screen.") end
end

SLASH_INCMARKS1 = "/incmarks"
SLASH_INCGRID1 = "/incgrid"
SlashCmdList["INCGRID"] = function() BaseGrid.Debug() end
SlashCmdList["INCMARKS"] = DebugHealerMarks

local nameplateFrame = CreateFrame("Frame")
nameplateFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
nameplateFrame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
nameplateFrame:RegisterEvent("UPDATE_BATTLEFIELD_SCORE")
local scoreMarkAt = 0
nameplateFrame:SetScript("OnEvent", function(_, event, unit)
    if event == "UPDATE_BATTLEFIELD_SCORE" then
        -- New scoreboard data can name healers the plates on screen missed
        if healerMark.enabled and IsInPvP() and GetTime() - scoreMarkAt > 2 then
            scoreMarkAt = GetTime()
            scoreHealersAt = 0
            RefreshAllHealerMarks()
        end
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        if healerMark.enabled and IsInPvP() then
            pcall(UpdateNameplateMark, unit)
        end
    else
        local plate = C_NamePlate.GetNamePlateForUnit(unit)
        local tex = plate and plate.UnitFrame and healerMark.textures[plate.UnitFrame]
        if tex then tex:Hide() end
    end
end)

markHealersButton:SetScript("OnClick", function()
    if not IsInPvP() then
        print(CHAT_TAG .. "Healer marking only works in battlegrounds and arenas.")
        return
    end
    SetHealerMarking(not healerMark.enabled)
end)

markHealersButton:SetScript("OnEnter", function(self)
    if TipsOff() then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Mark Healers", 1, 1, 1)
    GameTooltip:AddLine("Shows a healer icon over friendly healers' nameplates. Only you can see it.", 1, 1, 1, true)
    GameTooltip:AddLine("Turns on friendly nameplates while marking, and puts your setting back after.", 1, 0.82, 0, true)
    GameTooltip:Show()
end)
markHealersButton:SetScript("OnLeave", GameTooltip_Hide)

-- ============================================================
-- Button tooltips
-- Hovering a call button shows exactly what it will send and where, its
-- keybind, and the right click hint. Reading the button's own macro means the
-- tooltip is always right, including arena calls, random messages and base names.
-- ============================================================

do
    local CHANNEL_NAMES = {
        ["/i"]    = "instance chat",
        ["/raid"] = "raid chat",
        ["/p"]    = "party chat",
        ["/s"]    = "say",
        ["/say"]  = "say",
    }

    local usesLocation = {}
    for i = 1, #locationButtons do usesLocation[locationButtons[i].button] = true end
    for i = 1, #messageButtons do
        if messageButtons[i].locationJoin then usesLocation[messageButtons[i].button] = true end
    end
    local isMessageButton = {}
    for i = 1, #messageButtons do isMessageButton[messageButtons[i].button] = true end

    local function ShowButtonTooltip(self)
        if not IncDB or IncDB.showButtonTooltips == false then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self:GetText() or "", 1, 1, 1)

        local macro = self:GetAttribute("macrotext") or ""
        local cmd, message = macro:match("^(/%S+)%s+(.+)$")
        if macro == "" then
            GameTooltip:AddLine("This call doesn't apply here, so the button sends nothing.", 0.6, 0.6, 0.6, true)
        elseif cmd == "/run" then
            GameTooltip:AddLine("You're not in a group, so there's no one to send this to.", 0.6, 0.6, 0.6, true)
        elseif message then
            GameTooltip:AddLine("Sends to " .. (CHANNEL_NAMES[cmd] or "chat") .. ":", 1, 0.82, 0)
            GameTooltip:AddLine(message, 1, 1, 1, true)
            if usesLocation[self] and not IsInArena() and locationStale then
                GameTooltip:AddLine("You moved during combat. The location updates as soon as combat ends.", 1, 0.3, 0.3, true)
            end
            if isMessageButton[self] and IncDB.randomMessages then
                GameTooltip:AddLine("Random Messages is on, so this changes after each call.", 0.6, 0.6, 0.6, true)
            end
        end

        if self:GetAttribute("pick-label") and macro ~= "" and not IsInArena() then
            GameTooltip:AddLine("Right click to send this for any base on the map.", 0.4, 0.8, 1, true)
        end

        local name = self:GetName()
        local key = name and GetBindingKey and GetBindingKey("CLICK " .. name .. ":LeftButton")
        if key then
            local text = GetBindingText and GetBindingText(key) or key
            GameTooltip:AddLine("Keybind: " .. text, 0.5, 1, 0.5)
        end
        GameTooltip:Show()
    end

    local function Hook(button)
        button:HookScript("OnEnter", ShowButtonTooltip)
        button:HookScript("OnLeave", GameTooltip_Hide)
    end
    for i = 1, #locationButtons do Hook(locationButtons[i].button) end
    for i = 1, #messageButtons do Hook(messageButtons[i].button) end
    Hook(healerButton)
end

-- ============================================================
-- Your team on the scoreboard
-- The faction APIs can disagree with the team you're actually playing for in
-- cross-faction and mercenary matches. Your own scoreboard row never does, so
-- the enemy list and spec labels take your team from it. The answer is kept
-- for the rest of the match in case names turn secret later.
-- ============================================================

do
    local cachedTeam = nil

    local function MyNames()
        local ok, name = pcall(UnitName, "player")
        if not ok or type(name) ~= "string" or IsSecretValue(name) then return nil end
        local okR, realm = pcall(GetNormalizedRealmName)
        if not okR or type(realm) ~= "string" or IsSecretValue(realm) then realm = nil end
        return name, realm
    end

    -- True when a scoreboard name is you ("Name" or "Name-Realm")
    function addonNamespace.IsMyScoreboardName(fullName)
        if type(fullName) ~= "string" or IsSecretValue(fullName) then return false end
        local me, myRealm = MyNames()
        if not me then return false end
        local short, realm = fullName:match("^([^%-]+)%-?(.*)$")
        if short ~= me then return false end
        if realm == nil or realm == "" or not myRealm then return true end
        return realm == myRealm
    end

    -- Your team index on the scoreboard (0 or 1), or nil if it can't be read
    function addonNamespace.GetMyScoreboardTeam()
        if cachedTeam ~= nil then return cachedTeam end
        local okN, count = pcall(GetNumBattlefieldScores)
        if not okN or type(count) ~= "number" or IsSecretValue(count) then return nil end
        for i = 1, count do
            local team
            pcall(function()
                local info = C_PvP.GetScoreInfo(i)
                if type(info) ~= "table" then return end
                if not addonNamespace.IsMyScoreboardName(info.name) then return end
                local faction = info.faction
                if IsSecretValue(faction) or type(faction) ~= "number" then return end
                team = faction
            end)
            if team ~= nil then
                cachedTeam = team
                return team
            end
        end
        return nil
    end

    local reset = CreateFrame("Frame")
    reset:RegisterEvent("PLAYER_ENTERING_WORLD")
    reset:SetScript("OnEvent", function() cachedTeam = nil end)
end

-- Small state the event code resets on each loading screen
function addonNamespace.ResetFlagSeen() flagSeenThisMatch = false end
function addonNamespace.ResetPlateWarning() forbiddenPlateWarned = false end
function addonNamespace.IsAppearancePending() return appearancePending end

-- Shared with the files that load after this one
addonNamespace.S.APP_NAME = APP_NAME
addonNamespace.S.AceConfig = AceConfig
addonNamespace.S.AceConfigDialog = AceConfigDialog
addonNamespace.S.AceConfigRegistry = AceConfigRegistry
addonNamespace.S.AceDB = AceDB
addonNamespace.S.AceDBOptions = AceDBOptions
addonNamespace.S.ApplyAllAppearance = ApplyAllAppearance
addonNamespace.S.ApplyButtonColor = ApplyButtonColor
addonNamespace.S.ApplyFontSettings = ApplyFontSettings
addonNamespace.S.ApplyLogo = ApplyLogo
addonNamespace.S.BGMap = BGMap
addonNamespace.S.BasePicker = BasePicker
addonNamespace.S.BaseGrid = BaseGrid
addonNamespace.S.CHAT_TAG = CHAT_TAG
addonNamespace.S.CONQUEST_CURRENCY_ID = CONQUEST_CURRENCY_ID
addonNamespace.S.ClearAllHealerMarks = ClearAllHealerMarks
addonNamespace.S.GetCharacterKey = GetCharacterKey
addonNamespace.S.GetRezSeconds = GetRezSeconds
addonNamespace.S.HONOR_CURRENCY_ID = HONOR_CURRENCY_ID
addonNamespace.S.ICON_NAME = ICON_NAME
addonNamespace.S.IncCallout = IncCallout
addonNamespace.S.IsInArena = IsInArena
addonNamespace.S.IsInBattleground = IsInBattleground
addonNamespace.S.IsInPvP = IsInPvP
addonNamespace.S.IsSecretValue = IsSecretValue
addonNamespace.S.LDB = LDB
addonNamespace.S.LDBIcon = LDBIcon
addonNamespace.S.LSM = LSM
addonNamespace.S.LocalAlert = LocalAlert
addonNamespace.S.AlertMove = AlertMove
addonNamespace.S.AlertsMoving = AlertsMoving
addonNamespace.S.ApplyAlertLayout = ApplyAlertLayout
addonNamespace.S.AlertReset = AlertReset
addonNamespace.S.AlertTest = AlertTest
addonNamespace.S.RebuildHealerCache = RebuildHealerCache
addonNamespace.S.RebuildMacros = RebuildMacros
addonNamespace.S.RefreshAllHealerMarks = RefreshAllHealerMarks
addonNamespace.S.SOLO_RBG_INDEX = SOLO_RBG_INDEX
addonNamespace.S.SOLO_SHUFFLE_INDEX = SOLO_SHUFFLE_INDEX
addonNamespace.S.SetHealerMarking = SetHealerMarking
addonNamespace.S.UpdateLocationLabel = UpdateLocationLabel
addonNamespace.S.borderOptions = borderOptions
addonNamespace.S.buttonMessages = buttonMessages
addonNamespace.S.buttons = buttons
addonNamespace.S.colorOptions = colorOptions
addonNamespace.S.defaults = defaults
addonNamespace.S.healerNameCache = healerNameCache
addonNamespace.S.logoValues = logoValues
addonNamespace.S.pvpStatsButton = pvpStatsButton
addonNamespace.S.shareButton = shareButton
addonNamespace.S.timerScoreText = timerScoreText
