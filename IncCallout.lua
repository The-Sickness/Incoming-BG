-- Incoming-BG
-- Made by Sharpedge_Gaming
-- v12.0.7

local addonName, addonNamespace = ...

-- Saved profile table (AceDB profile). Kept local so it never collides with
-- another addon's globals. The other files read it as addonNamespace.IncDB.
local IncDB

-- Values the addon's other files share. Each file adds what it provides to
-- this table at its end, and later files copy what they need at their top.
addonNamespace.S = {}

-- Translations. Locale\enUS.lua lists every piece of text players see and
-- the other Locale files translate it. T() gives back the player's language,
-- or the English text when there's no translation. Chat callouts never go
-- through T, so teams always read the same thing.
local T
do
    local ok, L = pcall(function() return LibStub("AceLocale-3.0"):GetLocale("IncCallout", true) end)
    if not ok then L = nil end
    T = function(s)
        if type(s) ~= "string" or s == "" or not L then return s end
        local v = L[s]
        return type(v) == "string" and v or s
    end
end
addonNamespace.T = T
-- string.format on the translated text: TF("Took %s", base)
addonNamespace.TF = function(fmt, ...) return string.format(T(fmt), ...) end
local TF = addonNamespace.TF

-- ============================================================
-- English place names
-- The game names bases and battlegrounds in the player's own language
-- (a French client says Forge, not Blacksmith). Calls go out in English by
-- default so every player in the battleground understands them, and the
-- grid finds its layouts on every client. Names come from the bundled
-- LibBabble-SubZone tables; anything it doesn't know stays as the game says.
-- ============================================================
do
    local S = addonNamespace.S
    local loc = GetLocale and GetLocale() or "enUS"
    local english = (loc == "enUS" or loc == "enGB")
    local exact, folded

    -- Map labels sometimes omit accents found in LibBabble. Only fold
    -- for comparisons. Leave the original strings intact for local calls.
    local latin = {}
    for plain, letters in pairs({
        a = "ÀÁÂÃÄÅàáâãäå", c = "Çç", e = "ÈÉÊËèéêë",
        i = "ÌÍÎÏìíîï", n = "Ññ", o = "ÒÓÔÕÖØòóôõöø",
        u = "ÙÚÛÜùúûü", y = "ÝŸýÿ", oe = "Œœ", ae = "Ææ", ss = "ß",
    }) do
        for ch in letters:gmatch("[\194-\223][\128-\191]") do latin[ch] = plain end
    end
    local function Fold(text)
        text = text:gsub("[\194-\223][\128-\191]", latin)
        text = text:gsub("\204[\128-\136\138\167]", "")
        text = string.lower(text)
        text = text:gsub("\226\128\153", "'"):gsub("\226\128\152", "'"):gsub("`", "'")
        text = text:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
        return text
    end

    local function Load()
        if exact or english then return end
        exact, folded = {}, {}
        local ok, lib = pcall(function() return LibStub("LibBabble-SubZone-3.0", true) end)
        if not ok or not lib or not lib.GetUnstrictLookupTable then return end
        local okT, forward = pcall(lib.GetUnstrictLookupTable, lib)
        if not okT or type(forward) ~= "table" then return end
        -- forward is English -> local; turn it around. Battleground names
        -- go first, so a word shared with some far off subzone still means
        -- the base it means in a battleground.
        local function Add(en, here)
            if type(en) == "string" and type(here) == "string" and here ~= "" then
                if exact[here] == nil then exact[here] = en end
                local f = Fold(here)
                if folded[f] == nil then folded[f] = en end
            end
        end
        for _, en in ipairs(S.PlaceNames or {}) do Add(en, forward[en]) end
        for en, here in pairs(forward) do
            if type(en) == "string" and type(here) == "string" and here ~= "" then
                if exact[here] == nil then exact[here] = en end
                local f = Fold(here)
                if folded[f] == nil then folded[f] = en end
            end
        end
    end

    -- English name for a place, or the name unchanged when unknown
    function S.EnglishPlace(name)
        if english or type(name) ~= "string" then return name end
        if issecretvalue and issecretvalue(name) then return name end
        if name == "" then return name end
        Load()
        return exact[name] or folded[Fold(name)] or name
    end

    -- Grid rows can be either English or localized. Resolve both sides
    -- independently of the outgoing chat setting.
    function S.BaseKey(name)
        if type(name) ~= "string" or (issecretvalue and issecretvalue(name)) then return nil end
        local key = Fold(S.EnglishPlace(name))
        if key ~= "" then return key end
    end

    -- Exact matches beat partial ones. Never guess between two bunkers.
    function S.MatchBase(states, key)
        if not key then return nil end
        local partial
        for _, state in ipairs(states) do
            local other = state.matchKey
            if other == key then return state end
            if other and (key:find(other, 1, true) or other:find(key, 1, true)) then
                if partial == nil then partial = state else partial = false end
            end
        end
        return partial or nil
    end

    -- The name a call should send: English unless the player turned that off
    function S.SendPlace(name)
        local db = addonNamespace.IncDB
        if db and db.englishPlaces == false then return name end
        return S.EnglishPlace(name)
    end

    -- Battlegrounds by instance, for names the library doesn't know
    local BY_INSTANCE = {
        [2997] = "Darkspear Islands",
        [30] = "Alterac Valley", [489] = "Warsong Gulch", [2106] = "Warsong Gulch",
        [529] = "Arathi Basin", [2107] = "Arathi Basin", [1681] = "Arathi Blizzard",
        [566] = "Eye of the Storm", [968] = "Eye of the Storm", [628] = "Isle of Conquest",
        [761] = "Battle for Gilneas", [726] = "Twin Peaks", [2197] = "Korrak's Revenge",
    }

    -- The current battleground's English name, used to pick grid layouts
    function S.EnglishZone()
        local zone = GetRealZoneText and GetRealZoneText() or ""
        if english then return zone end
        local en = S.EnglishPlace(zone)
        if en ~= zone then return en end
        local okI, id = pcall(function() return select(8, GetInstanceInfo()) end)
        if okI and type(id) == "number" and not (issecretvalue and issecretvalue(id)) and BY_INSTANCE[id] then return BY_INSTANCE[id] end
        return zone
    end
end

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
        gamepadCompat    = true,   -- only does something with the game's gamepad interface on (Gamepad.lua)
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
        englishPlaces    = true,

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
        carrierHealth      = true,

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

-- Forever uses the second name field for a surname. Retail callers need
-- the original name and realm separately. Never join restricted values.
function addonNamespace.S.UnitName(unit)
    if not addonNamespace.S.IS_FOREVER then return UnitName(unit) end
    local first, last = UnitName(unit)
    if IsSecretValue(first) or IsSecretValue(last) then return nil end
    if type(first) ~= "string" or first == "" then return nil end
    if type(last) ~= "string" or last == "" then return first end
    return first .. " " .. last
end

-- The healer list uses realm-qualified names on Retail.
function addonNamespace.S.GroupName(unit)
    if addonNamespace.S.IS_FOREVER then return addonNamespace.S.UnitName(unit) end
    return GetUnitName(unit, true)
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
    f.moverText:SetText(T("Drag to move Incoming-BG alerts. Right click when done."))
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
        print(CHAT_TAG .. T("Alerts can't be moved during combat."))
        return
    end
    local f = AlertFrame()
    f.moving = on and true or false
    f:EnableMouse(f.moving)
    f.mover:SetShown(f.moving)
    f.moverText:SetShown(f.moving)
    if f.moving then
        -- Sample lines so you can see the size while placing it
        LocalAlert(T("Incoming-BG alerts show here"), 1, 0.82, 0)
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
    LocalAlert(T("Farm is being taken by Horde!"), 1, 0.25, 0.25, SOUNDKIT.RAID_WARNING or 8959)
end

local function GetCurrentLocation()
    local S = addonNamespace.S
    local subzone = GetSubZoneText()
    if subzone and subzone ~= "" then return S.SendPlace(subzone) end
    local zone = GetZoneText()
    if zone and zone ~= "" then return S.SendPlace(zone) end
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
    local name = addonNamespace.S.UnitName("player")
    if IsSecretValue(name) or type(name) ~= "string" or name == "" then return nil end
    local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    if IsSecretValue(realm) then return nil end
    if type(realm) ~= "string" or realm == "" then
        realm = GetRealmName and GetRealmName()
        if IsSecretValue(realm) then return nil end
        realm = type(realm) == "string" and realm:gsub("%s+", "") or ""
    end
    if realm == "" then
        if not addonNamespace.S.IS_FOREVER then return nil end
        realm = "Forever"
    end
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
        print(CHAT_TAG .. T("The window can't be closed during combat."))
        return
    end
    PlaySound(SOUNDKIT.IG_MAINMENU_OPEN)
    if IncDB then IncDB.userClosed = true end
    IncCallout:Hide()
end)
closeButton:SetScript("OnEnter", function(self)
    if TipsOff() then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(T("Close the Window"), nil, nil, nil, nil, true)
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
        locationText:SetText("|cffffffff" .. T("Calling:") .. "|r |cff00ff00" .. bakedLocation .. "|r")
    else
        locationStale = true
        locationText:SetText("|cffff3333" .. T("Outdated:") .. "|r |cffffaa00" .. bakedLocation .. "|r")
    end
end

locationArea:SetScript("OnEnter", function(self)
    if TipsOff() then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(T("Callout Location"), 1, 1, 1)
    if locationStale then
        GameTooltip:AddLine(T("You moved during combat. WoW locks button messages while you are in combat, so your callouts will still say:"), 1, 0.3, 0.3, true)
        GameTooltip:AddLine(bakedLocation or "", 1, 0.67, 0, true)
        GameTooltip:AddLine(T("This updates automatically as soon as combat ends."), 1, 1, 1, true)
    else
        GameTooltip:AddLine(T("This is the location your buttons will send to your team."), 1, 1, 1, true)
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

-- The carrier's health as a bar behind the carrier line. The bar sits on its
-- own frame and the two texts move to a frame above it, so the bar never
-- covers them. Health may be secret: it's only handed to the bar.
local carrierHealthBar = CreateFrame("StatusBar", nil, timerArea)
carrierHealthBar:SetPoint("TOPLEFT", timerSeparator, "BOTTOMLEFT", -2, -1)
carrierHealthBar:SetSize(194, 15)
carrierHealthBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
carrierHealthBar:SetMinMaxValues(0, 1)
carrierHealthBar:SetValue(0)
carrierHealthBar:SetAlpha(0)
carrierHealthBar.bg = carrierHealthBar:CreateTexture(nil, "BACKGROUND")
carrierHealthBar.bg:SetAllPoints()
carrierHealthBar.bg:SetColorTexture(0, 0, 0, 0.35)
local carrierTextFrame = CreateFrame("Frame", nil, timerArea)
carrierTextFrame:SetAllPoints(timerArea)
carrierTextFrame:SetFrameLevel(carrierHealthBar:GetFrameLevel() + 2)
carrierText:SetParent(carrierTextFrame)
carrierSpecText:SetParent(carrierTextFrame)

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
local function WinsIn(winner, eta)
    local color = (winner == "Alliance") and "|cff00aaff" or "|cffff4444"
    local who = (winner == "Alliance") and T("Alliance wins") or T("Horde wins")
    return color .. who .. "|r " .. TF("in ~%s", FormatDuration(eta))
end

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

-- Returns the text and whether it's a prediction (not just the raw score)
local function FormatWinDisplay(leftVal, rightVal, leftMax, rightMax)
    local winner, eta = PredictWin(leftVal, rightVal, leftMax, rightMax)
    if not winner or eta == math.huge then return RawScore(leftVal, rightVal), false end
    if eta <= 0 then
        return ((winner == "Alliance") and ("|cff00aaff" .. T("Alliance wins!") .. "|r") or ("|cffff4444" .. T("Horde wins!") .. "|r")), true
    end
    return WinsIn(winner, eta), true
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
    if n > of then return "|cffff5555" .. T("Can't win on bases alone") .. "|r" end
    return "|cffffd100" .. TF("Hold ~%d of %d to win", n, of) .. "|r"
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
        GameTooltip:AddLine(T("Ready once the score has been moving for about 20 seconds."), 0.7, 0.7, 0.7, true)
    end
    if InCombatLockdown() then
        GameTooltip:AddLine(T("In combat the call keeps the numbers from when combat started."), 0.7, 0.7, 0.7, true)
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

-- A teammate's unit token by name, for our own carrier's health
local function FriendlyUnitFor(name)
    if type(name) ~= "string" or IsSecretValue(name) then return nil end
    local function Is(unit)
        local ok, n = pcall(addonNamespace.S.UnitName, unit)
        return ok and not IsSecretValue(n) and n == name
    end
    if Is("player") then return "player" end
    local prefix, count = "party", 4
    if IsInRaid() then prefix, count = "raid", 40 end
    for i = 1, count do
        if Is(prefix .. i) then return prefix .. i end
    end
    return nil
end

local function UpdateCarrierHealth(info)
    if not info or info.dropped or not info.name or (IncDB and IncDB.carrierHealth == false) then
        carrierHealthBar:SetAlpha(0)
        return
    end
    local hp, maxHP, live
    if info.enemy then
        if addonNamespace.EnemyHealthFor then hp, maxHP, live = addonNamespace.EnemyHealthFor(info.name) end
    else
        local unit = FriendlyUnitFor(info.name)
        if unit then
            local ok, h, m = pcall(function() return UnitHealth(unit), UnitHealthMax(unit) end)
            if ok then hp, maxHP, live = h, m, true end
        end
    end
    local ok = (hp ~= nil or IsSecretValue(hp)) and (maxHP ~= nil or IsSecretValue(maxHP)) and pcall(function()
        carrierHealthBar:SetMinMaxValues(0, maxHP)
        carrierHealthBar:SetValue(hp)
    end)
    if not ok then
        carrierHealthBar:SetAlpha(0)
        return
    end
    if info.enemy then
        carrierHealthBar:SetStatusBarColor(0.75, 0.12, 0.12)
    else
        carrierHealthBar:SetStatusBarColor(0.12, 0.62, 0.22)
    end
    carrierHealthBar:SetAlpha(live and 0.55 or 0.25)
end

local function UpdateCarrierLine()
    local info = IsInBattleground() and BGMap.GetCarrierInfo and BGMap.GetCarrierInfo() or nil
    UpdateCarrierHealth(info)
    if not info then
        carrierText:SetText("")
        carrierSpecText:SetText("")
        return
    end
    local tag = info.enemy and "|cffff4040EFC:|r " or "|cff33ff55FC:|r "
    local name = info.name or (info.enemy and T("Enemy has your flag") or T("Your team has the flag"))
    local color = "|cffffffff"
    if info.class then
        local ok, c = pcall(function() return RAID_CLASS_COLORS[info.class] end)
        if ok and c and c.colorStr then color = "|c" .. c.colorStr end
    end
    local held = ""
    if info.dropped then
        held = "  |cffffd100" .. T("dropped") .. "|r"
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
        carrierHealthBar:SetAlpha(0)
        return
    end
    UpdateCarrierLine()

    if bgScore.leftVal ~= nil and bgScore.rightVal ~= nil then
        local display, predicted = FormatWinDisplay(bgScore.leftVal, bgScore.rightVal, bgScore.leftMax, bgScore.rightMax)
        -- If FormatWinDisplay returned a raw score (no rate yet), keep the last
        -- prediction if we have one so the display doesn't flicker back.
        if predicted then
            bgScore.lastPrediction = display
        elseif bgScore.lastPrediction then
            display = bgScore.lastPrediction
        end
        timerScoreText:SetText(display)
    elseif IsInBattleground() then
        timerScoreText:SetText("|cff888888" .. T("Waiting for score...") .. "|r")
    else
        timerScoreText:SetText("")
    end

    -- Second line: rez countdown while dead, otherwise match time plus the
    -- bases needed to win when that applies
    local rez = GetRezSeconds()
    if rez then
        timerDurationText:SetText("|cffff6666" .. TF("Rez in %s", FormatDuration(rez)) .. "|r")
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
    button:SetText(T(text))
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
        _G["BINDING_NAME_CLICK " .. buttonName .. ":LeftButton"] = T(text)
    end
    BINDING_NAME_INCOMINGBG_TOGGLE    = T("Toggle Main Window")
    BINDING_NAME_INCOMINGBG_TOGGLEMAP = T("Toggle Battleground Map")
    BINDING_NAME_INCOMINGBG_TOGGLESTATS = T("Toggle PvP Stats")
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
        local name = addonNamespace.S.GroupName(unit)
        if not IsSecretValue(name) and name and not healerNameCache[name] then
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
-- Shared with Picker.lua and Grid.lua, which load right after this file
addonNamespace.Core = {
    AttachLabel = AttachLabel,
    ChatMacro = ChatMacro,
    GetMessage = GetMessage,
    IncCallout = IncCallout,
    IsInBattleground = IsInBattleground,
    StyleButton = StyleButton,
    TipsOff = TipsOff,
    locationArea = locationArea,
    locationButtons = locationButtons,
    messageButtons = messageButtons,
    BGMap = BGMap,
    CHAT_TAG = CHAT_TAG,
    CreateWinCallButton = CreateWinCallButton,
    GetInstanceChatCmd = GetInstanceChatCmd,
    LSM = LSM,
    MAX_CHAT_BYTES = MAX_CHAT_BYTES,
    MyTeamName = MyTeamName,
    Utf8Truncate = Utf8Truncate,
    borderOptions = borderOptions,
    buttonTexts = buttonTexts,
    buttons = buttons,
    carrierText = carrierText,
    colorOptions = colorOptions,
    BaseGrid = BaseGrid,
    BasePicker = BasePicker,
}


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
            spec.button:SetText(T(spec.arena.label))
            if addonNamespace.S.FitLabel then addonNamespace.S.FitLabel(spec.button:GetFontString()) end
            spec.button:SetAttribute("macrotext", ChatMacro(cmd, GetMessage(spec.arena.type, spec.arena.fallback)))
            SetButtonActive(spec.button, true)
        else
            spec.button:SetText(T(spec.label))
            if addonNamespace.S.FitLabel then addonNamespace.S.FitLabel(spec.button:GetFontString()) end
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
        print(CHAT_TAG .. T("Tip: right click any call button to send that call for a different base, like an inc you can see heading to another base."))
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
        GameTooltip:AddLine(T("Drag to move the buttons."), 1, 0.82, 0)
        GameTooltip:AddLine(T("Lock the window in settings to hide this handle."), 0.7, 0.7, 0.7, true)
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

-- Shrinks a button label until it fits its button, so longer translated
-- labels don't run past the edges. The font object itself is left alone.
local function FitLabel(label)
    if not label or not label.GetParent then return end
    local parent = label:GetParent()
    if not parent or not parent.GetWidth then return end
    local maxW = (parent:GetWidth() or 0) - 6
    if maxW <= 0 then return end
    local path, size, flags = buttonFont:GetFont()
    if not path or not size then return end
    label:SetFontObject(buttonFont)
    local s = math.floor(size + 0.5)
    while s > 8 and (label:GetStringWidth() or 0) > maxW do
        s = s - 1
        label:SetFont(path, s, flags or "")
    end
end
addonNamespace.S.FitLabel = FitLabel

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
        FitLabel(label)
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
    local okN, name, realm = pcall(addonNamespace.S.UnitName, unit)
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
        print(CHAT_TAG .. T("Blizzard doesn't allow addons to mark friendly nameplates here, so healer marks can't be shown in this zone."))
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
            changed[#changed + 1] = T("Friendly Nameplates")
        end
        local current = GetCVar("nameplateShowAll")
        if current ~= "1" then
            if IncDB.markSavedShowAll == nil then IncDB.markSavedShowAll = current or "0" end
            pcall(SetCVar, "nameplateShowAll", "1")
            changed[#changed + 1] = T("Always Show Nameplates")
        end
        if #changed > 0 and not plateCVarToldUser then
            plateCVarToldUser = true
            print(CHAT_TAG .. TF("Turned on %s so healer marks can show. Your settings come back when you unmark or leave.", table.concat(changed, T(" and "))))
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
    markHealersButton:SetText(enabled and T("Unmark") or T("Mark Healers"))
    FitLabel(markHealersButton:GetFontString())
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
        print(CHAT_TAG .. T("Healer marking only works in battlegrounds and arenas."))
        return
    end
    SetHealerMarking(not healerMark.enabled)
end)

markHealersButton:SetScript("OnEnter", function(self)
    if TipsOff() then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(T("Mark Healers"), 1, 1, 1)
    GameTooltip:AddLine(T("Shows a healer icon over friendly healers' nameplates. Only you can see it."), 1, 1, 1, true)
    GameTooltip:AddLine(T("Turns on friendly nameplates while marking, and puts your setting back after."), 1, 0.82, 0, true)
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
        ["/i"]    = T("instance chat"),
        ["/raid"] = T("raid chat"),
        ["/p"]    = T("party chat"),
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
            GameTooltip:AddLine(T("This call doesn't apply here, so the button sends nothing."), 0.6, 0.6, 0.6, true)
        elseif cmd == "/run" then
            GameTooltip:AddLine(T("You're not in a group, so there's no one to send this to."), 0.6, 0.6, 0.6, true)
        elseif message then
            GameTooltip:AddLine(TF("Sends to %s:", CHANNEL_NAMES[cmd] or T("chat")), 1, 0.82, 0)
            GameTooltip:AddLine(message, 1, 1, 1, true)
            if usesLocation[self] and not IsInArena() and locationStale then
                GameTooltip:AddLine(T("You moved during combat. The location updates as soon as combat ends."), 1, 0.3, 0.3, true)
            end
            if isMessageButton[self] and IncDB.randomMessages then
                GameTooltip:AddLine(T("Random Messages is on, so this changes after each call."), 0.6, 0.6, 0.6, true)
            end
        end

        if self:GetAttribute("pick-label") and macro ~= "" and not IsInArena() then
            GameTooltip:AddLine(T("Right click to send this for any base on the map."), 0.4, 0.8, 1, true)
        end

        local name = self:GetName()
        local key = name and GetBindingKey and GetBindingKey("CLICK " .. name .. ":LeftButton")
        if key then
            local text = GetBindingText and GetBindingText(key) or key
            GameTooltip:AddLine(TF("Keybind: %s", text), 0.5, 1, 0.5)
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
        local ok, name = pcall(addonNamespace.S.UnitName, "player")
        if not ok or type(name) ~= "string" or IsSecretValue(name) then return nil end
        if addonNamespace.S.IS_FOREVER then return name, nil end
        local okR, realm = pcall(GetNormalizedRealmName)
        if not okR or type(realm) ~= "string" or IsSecretValue(realm) then realm = nil end
        return name, realm
    end

    -- True when a scoreboard name is you ("Name" or "Name-Realm")
    function addonNamespace.IsMyScoreboardName(fullName)
        if type(fullName) ~= "string" or IsSecretValue(fullName) then return false end
        local me, myRealm = MyNames()
        if not me then return false end
        if addonNamespace.S.IS_FOREVER then return fullName == me end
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
addonNamespace.S.TipsOff = TipsOff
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
