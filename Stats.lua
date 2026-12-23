-- Incoming-BG: Stats.lua
-- PvP stats window, match history, session tracking and the end of match summary.

local addonName, addonNamespace = ...
local UnitName = addonNamespace.S.UnitName
local T, TF = addonNamespace.T, addonNamespace.TF   -- translations
local S = addonNamespace.S

local CHAT_TAG = S.CHAT_TAG
local CONQUEST_CURRENCY_ID = S.CONQUEST_CURRENCY_ID
local GetCharacterKey = S.GetCharacterKey
local HONOR_CURRENCY_ID = S.HONOR_CURRENCY_ID
local IsInPvP = S.IsInPvP
local IsSecretValue = S.IsSecretValue
local LSM = S.LSM
local SOLO_RBG_INDEX = S.SOLO_RBG_INDEX
local SOLO_SHUFFLE_INDEX = S.SOLO_SHUFFLE_INDEX
local borderOptions = S.borderOptions
local colorOptions = S.colorOptions

-- PvP stats window
-- The whole stats system lives in one block (its locals stay out of the
-- file's 200 local limit). Everything the rest of the file uses is on Stats.

local Stats = {}
do


-- The window itself is built in StatsWindow.lua; it sets Stats.frame and
-- Stats.Render. Until then these stand in.
-- A stand in until StatsWindow.lua replaces it, so nothing errors if it can't load
Stats.frame = CreateFrame("Frame")
Stats.frame:Hide()
local function WindowShown() return Stats.frame ~= nil and Stats.frame:IsShown() end
local function RenderWindow() if Stats.Render and WindowShown() then pcall(Stats.Render) end end

-- This login's results for the character you're playing. Not saved.
local session = { wins = 0, losses = 0, honor = 0, conquest = 0, startedAt = time() }

local function FormatMatchTime(seconds)
    if type(seconds) ~= "number" or seconds <= 0 then return "?" end
    return string.format("%d:%02d", math.floor(seconds / 60), math.floor(seconds % 60))
end

-- Confirmation for the Match History page's Reset History button
StaticPopupDialogs["INCOMINGBG_RESET_HISTORY"] = {
    text = T("Clear all match history for %s?\n\nThis can't be undone. Other characters and your other stats are not touched."),
    button1 = YES,
    button2 = NO,
    OnAccept = function(self, key)
        local stats = key and addonNamespace.DB and addonNamespace.DB.global.characters[key]
        if stats then stats.history, stats.matches = {}, {} end
        if key == GetCharacterKey() and addonNamespace.DB and addonNamespace.DB.char then
            addonNamespace.DB.char.lastSummary, addonNamespace.DB.char.pendingSummary = nil, nil
        end
        print(CHAT_TAG .. T("Match history cleared."))
        RenderWindow()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- Stats collection

local function GetPvpRank(rating)
    if rating < 1000 then return "Unranked"
    elseif rating < 1200 then return "Combatant I"
    elseif rating < 1400 then return "Combatant II"
    elseif rating < 1600 then return "Challenger I"
    elseif rating < 1800 then return "Challenger II"
    elseif rating < 1950 then return "Rival I"
    elseif rating < 2100 then return "Rival II"
    elseif rating < 2400 then return "Duelist"
    else return "Elite" end
end

local function GetSpecName(specID)
    if specID and specID > 0 then
        return GetSpecializationNameForSpecID(specID) or "N/A"
    end
    return "N/A"
end

local function Stat(id)
    return GetStatistic(id) or "N/A"
end

local function CollectCurrencyStats(s)
    local conquest = C_CurrencyInfo.GetCurrencyInfo(CONQUEST_CURRENCY_ID)
    local honor    = C_CurrencyInfo.GetCurrencyInfo(HONOR_CURRENCY_ID)
    s.conquestValue = conquest and conquest.quantity or "N/A"
    if conquest then
        local cap = (conquest.maxQuantity and conquest.maxQuantity > 0) and conquest.maxQuantity or T("No Cap")
        s.conquestCapValue = (conquest.totalEarned or 0) .. " / " .. cap
        s.conquestEarned = conquest.totalEarned or 0
        s.conquestMax    = (conquest.maxQuantity and conquest.maxQuantity > 0) and conquest.maxQuantity or 0
    else
        s.conquestCapValue = "N/A"
        s.conquestEarned, s.conquestMax = nil, nil
    end
    s.honorValue      = honor and honor.quantity or "N/A"
    s.honorLevelValue = UnitHonorLevel("player")

    local shuffleRating = GetPersonalRatedInfo(SOLO_SHUFFLE_INDEX)
    s.soloShuffleRatingValue = shuffleRating or "N/A"

    local weekly = C_WeeklyRewards.GetConquestWeeklyProgress()
    s.greatVaultSlots = weekly and weekly.unlocksCompleted or 0
end

local function CollectBGStats(s)
    local played, won = Stat(839), Stat(840)
    s.bgPlayed = played
    s.bgWon    = won
    if tonumber(played) and tonumber(won) then
        s.bgLost = tonumber(played) - tonumber(won)
    else
        s.bgLost = "N/A"
    end
    s.totalHonorableKills        = Stat(588)
    s.battlegroundHonorableKills = Stat(382)
end

local function CollectRatedStats(s)
    s.gamesPlayedValue = Stat(40199)
    s.gamesWonValue    = Stat(40201)
    s.playedMostValue  = Stat(40200)

    local rbgRating, rbgSeasonBest = GetPersonalRatedInfo(SOLO_RBG_INDEX)
    if rbgRating then
        local specStats = C_PvP.GetPersonalRatedBGBlitzSpecStats() or {}
        s.bestRatingValue     = rbgSeasonBest or "N/A"
        s.mostPlayedSpecValue = GetSpecName(specStats.seasonMostPlayedSpecID)
        s.currentRankValue    = GetPvpRank(rbgRating)
    else
        s.bestRatingValue, s.mostPlayedSpecValue, s.currentRankValue = "N/A", "N/A", "N/A"
    end

    local _, shuffleSeasonBest, _, _, _, _, _, _, _, _, _, roundsPlayed, roundsWon = GetPersonalRatedInfo(SOLO_SHUFFLE_INDEX)
    local shuffleSpecStats = C_PvP.GetPersonalRatedSoloShuffleSpecStats() or {}
    s.shuffleBestRatingValue     = shuffleSeasonBest or "N/A"
    s.shuffleRoundsPlayedValue   = roundsPlayed or "N/A"
    s.shuffleRoundsWonValue      = roundsWon or "N/A"
    s.shuffleMostPlayedSpecValue = GetSpecName(shuffleSpecStats.seasonMostPlayedSpecID)
end

local function CollectMiscStats(s)
    s.totalKillsValue               = Stat(1198)
    s.totalKillingBlowsValue        = Stat(1487)
    s.battlegroundKillingBlowsValue = Stat(1491)
    s.totalDeathsValue              = Stat(60)
    s.battlegroundDeathsValue       = Stat(14786)
end

local pvpUILoaded = false
local statsErrorReported = false

-- A missing optional API on Forever should only affect its own group.
-- Keep diagnostic group names in memory, never secret error values.
local collectors = {
    { "currency", CollectCurrencyStats }, { "battleground", CollectBGStats },
    { "rated", CollectRatedStats }, { "misc", CollectMiscStats },
}
Stats.unavailableGroups = {}

local function CharacterStore()
    local global = addonNamespace.DB.global
    global.characters = global.characters or {}
    return global.characters
end

local function SavePvPStats()
    if InCombatLockdown() or not addonNamespace.DB then return false end
    local key = GetCharacterKey()
    if not key then return false end

    if not S.IS_FOREVER and not pvpUILoaded then
        local _, loaded = C_AddOns.IsAddOnLoaded("Blizzard_PVPUI")
        if not loaded then C_AddOns.LoadAddOn("Blizzard_PVPUI") end
        pvpUILoaded = true
    end

    local chars = CharacterStore()
    local s = chars[key] or {}
    chars[key] = s

    local ok, err = pcall(function()
        local _, class = UnitClass("player")
        s.class = class
        local cc = RAID_CLASS_COLORS[class]
        s.classColor = { r = cc and cc.r or 1, g = cc and cc.g or 1, b = cc and cc.b or 1 }
        for _, group in ipairs(collectors) do
            if S.IS_FOREVER then
                local success = pcall(group[2], s)
                Stats.unavailableGroups[group[1]] = not success or nil
            else
                group[2](s)
            end
        end
        s.level = UnitLevel("player")
        s.faction = UnitFactionGroup("player")
        local okSpec, specIndex = pcall(GetSpecialization)
        if okSpec and type(specIndex) == "number" and not IsSecretValue(specIndex) then
            local okI, _, specName = pcall(GetSpecializationInfo, specIndex)
            if okI and type(specName) == "string" and not IsSecretValue(specName) then
                s.specName = specName
            end
        end
        -- Readable is defined further down the file, so check here directly
        local function Plain(v) return type(v) == "number" and not IsSecretValue(v) end
        local okXP, xp, xpMax = pcall(function() return UnitHonor("player"), UnitHonorMax("player") end)
        if okXP and Plain(xp) and Plain(xpMax) then s.honorXP, s.honorXPMax = xp, xpMax end
        local okR, blitz = pcall(GetPersonalRatedInfo, SOLO_RBG_INDEX)
        if okR and Plain(blitz) then s.blitzRating = blitz end
        s.lastUpdated = time()
    end)
    if not ok and not statsErrorReported then
        statsErrorReported = true
        geterrorhandler()(err)
    end
    return ok
end

-- Character list and migration

local characterList = {}

local function RebuildCharacterList()
    wipe(characterList)
    if not addonNamespace.DB then return end
    for key in pairs(CharacterStore()) do
        characterList[#characterList + 1] = key
    end
    table.sort(characterList)
end

-- Older versions stored stats directly in IncCalloutDB, keyed by name only.
-- Move them into AceDB's global section, and give the current character its realm.
local ACEDB_KEYS = {
    profileKeys = true, profiles = true, global = true, char = true, realm = true,
    class = true, race = true, faction = true, factionrealm = true, locale = true,
    namespaces = true, settings = true,
}

local function MigrateOldStats()
    if not addonNamespace.DB or type(IncCalloutDB) ~= "table" then return end
    local chars = CharacterStore()
    for key, value in pairs(IncCalloutDB) do
        if type(key) == "string" and type(value) == "table" and not ACEDB_KEYS[key]
            and (value.class ~= nil or value.conquestValue ~= nil or value.bgPlayed ~= nil) then
            if not chars[key] then chars[key] = value end
            IncCalloutDB[key] = nil
        end
    end
    local shortName = UnitName("player")
    local fullKey = GetCharacterKey()
    if shortName and fullKey and chars[shortName] and not chars[fullKey] then
        chars[fullKey] = chars[shortName]
        chars[shortName] = nil
    end
end

-- Throttled stats refresh
-- Collapses bursts of events into one save, and defers until combat ends.

local statsRefreshPending = false
local statsSaveDeferred   = false

local function RequestStatsRefresh(delay)
    if statsRefreshPending then return end
    statsRefreshPending = true
    C_Timer.After(delay or 1, function()
        statsRefreshPending = false
        if InCombatLockdown() then
            statsSaveDeferred = true
            return
        end
        statsSaveDeferred = false
        SavePvPStats()
        RebuildCharacterList()
        RenderWindow()
    end)
end

-- Match history, session tracking and the end of match summary
-- Each finished battleground or arena is saved per character (last 200).
-- Honor is counted from the honor currency changes the game reports. The end
-- of match reward can land a few seconds after the match ends, even after you
-- leave, so honor keeps going to the match that just ended for a short time.
--
-- The summary is captured when the match ends, saved (so it survives the
-- loading screen, a reload or a disconnect), and shown once you are back in
-- the world.

local MAX_HISTORY_ENTRIES = 200
local HONOR_GRACE         = 45    -- seconds after the match ends that honor still counts toward it
local SUMMARY_MAX_AGE     = 900   -- a saved summary older than this (15 min) is dropped
local SUMMARY_SHOW_DELAY  = 2     -- seconds to let the UI settle after the loading screen

local matchHonor        = 0
local lastMatchEntry    = nil
local matchCompleteTime = nil

-- Only plain numbers can be shown or saved. Midnight hands some PvP values
-- back as secret values, which are skipped.
local function Readable(v)
    return type(v) == "number" and not IsSecretValue(v)
end

local function FormatBig(n)
    if not Readable(n) then return nil end
    if n >= 1000000 then return string.format("%.1fM", n / 1000000) end
    if n >= 10000   then return string.format("%.0fK", n / 1000) end
    if BreakUpLargeNumbers then
        local ok, s = pcall(BreakUpLargeNumbers, n)
        if ok and type(s) == "string" then return s end
    end
    return tostring(n)
end

local function CharStore()
    return addonNamespace.DB and addonNamespace.DB.char
end

-- Win and loss record for one map, and the current streak, from history
local function MapRecord(history, map)
    local w, l = 0, 0
    for _, e in ipairs(history or {}) do
        if e.map == map then
            if e.won == true then w = w + 1 elseif e.won == false then l = l + 1 end
        end
    end
    return w, l
end

local function Streak(history)
    local n, kind = 0, nil
    for i = #(history or {}), 1, -1 do
        local w = history[i].won
        if w == nil then break end
        if kind == nil then kind = w end
        if w ~= kind then break end
        n = n + 1
    end
    return n, kind
end

-- ========== Summary window ==========

local summaryFrame = CreateFrame("Frame", "IncCalloutMatchSummary", UIParent, "BackdropTemplate")
summaryFrame:SetSize(290, 200)
summaryFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
summaryFrame:SetFrameStrata("DIALOG")
summaryFrame:SetClampedToScreen(true)
summaryFrame:SetMovable(true)
summaryFrame:EnableMouse(true)
summaryFrame:RegisterForDrag("LeftButton")
summaryFrame:Hide()
summaryFrame:SetScript("OnDragStart", summaryFrame.StartMoving)
summaryFrame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if addonNamespace.IncDB then
        local point, _, relPoint, x, y = self:GetPoint(1)
        addonNamespace.IncDB.summaryPos = { point = point, relPoint = relPoint, x = x, y = y }
    end
end)

local sumTitle = summaryFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
sumTitle:SetPoint("TOP", summaryFrame, "TOP", 0, -10)
sumTitle:SetText(T("Incoming BG  |  Match Summary"))

local sumClose = CreateFrame("Button", nil, summaryFrame, "UIPanelCloseButton")
sumClose:SetSize(22, 22)
sumClose:SetPoint("TOPRIGHT", summaryFrame, "TOPRIGHT", -3, -3)
sumClose:SetScript("OnClick", function() summaryFrame:Hide() end)

local sumResult = summaryFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
sumResult:SetPoint("TOP", sumTitle, "BOTTOM", 0, -8)

local sumMap = summaryFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
sumMap:SetPoint("TOP", sumResult, "BOTTOM", 0, -4)

local sumDivider = summaryFrame:CreateTexture(nil, "ARTWORK")
sumDivider:SetPoint("TOP", sumMap, "BOTTOM", 0, -8)
sumDivider:SetSize(250, 1)
sumDivider:SetColorTexture(0.5, 0.5, 0.5, 0.5)

local ROW_H = 16
local sumRows = {}
local function GetRow(i)
    local r = sumRows[i]
    if r then return r end
    r = {}
    r.label = summaryFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.label:SetPoint("TOPLEFT", summaryFrame, "TOPLEFT", 20, 0)
    r.label:SetJustifyH("LEFT")
    r.value = summaryFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.value:SetPoint("TOPRIGHT", summaryFrame, "TOPRIGHT", -20, 0)
    r.value:SetJustifyH("RIGHT")
    sumRows[i] = r
    return r
end

local shownSummary = nil   -- the summary table currently on screen

local sumHistoryBtn = CreateFrame("Button", nil, summaryFrame, "UIPanelButtonTemplate")
sumHistoryBtn:SetSize(110, 22)
sumHistoryBtn:SetPoint("BOTTOMLEFT", summaryFrame, "BOTTOMLEFT", 14, 12)
sumHistoryBtn:SetText(T("Full Match"))
sumHistoryBtn:SetScript("OnClick", function()
    summaryFrame:Hide()
    if Stats.OpenMatch then Stats.OpenMatch(shownSummary and shownSummary.time) end
end)

local sumCountdown = summaryFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
sumCountdown:SetPoint("BOTTOMRIGHT", summaryFrame, "BOTTOMRIGHT", -16, 18)

local closeAt      = nil   -- seconds left before auto close, or nil

local function ApplySummaryLook()
    local option = borderOptions[addonNamespace.IncDB and addonNamespace.IncDB.selectedBorderIndex or 1] or borderOptions[1]
    summaryFrame:SetBackdrop({
        bgFile   = "Interface/Tooltips/UI-Tooltip-Background",
        edgeFile = option.file,
        tile     = false, tileSize = 16, edgeSize = 8,
        insets   = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    local color = (colorOptions[addonNamespace.IncDB and addonNamespace.IncDB.selectedColorIndex or 1] or colorOptions[1]).color
    summaryFrame:SetBackdropColor(unpack(color))
end

local function RestoreSummaryPosition()
    local pos = addonNamespace.IncDB and addonNamespace.IncDB.summaryPos
    if pos and pos.point then
        summaryFrame:ClearAllPoints()
        summaryFrame:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
    end
end

local function RenderSummary(sum)
    if sum.won == true then
        sumResult:SetText(T("Victory"))
        sumResult:SetTextColor(0.2, 1, 0.33)
    elseif sum.won == false then
        sumResult:SetText(T("Defeat"))
        sumResult:SetTextColor(1, 0.3, 0.3)
    else
        sumResult:SetText(T("Match Over"))
        sumResult:SetTextColor(1, 0.82, 0)
    end
    local kind = (sum.kind == "arena") and T("Arena") or T("Battleground")
    sumMap:SetText(sum.map .. "  |cff888888(" .. kind .. ")|r")

    local rows = {}
    local function Add(label, value)
        if value ~= nil and value ~= "" then rows[#rows + 1] = { T(label), value } end
    end

    Add(T("Match Length"), sum.duration and FormatMatchTime(sum.duration) or nil)
    if sum.honor and sum.honor > 0 then
        Add(T("Honor Earned"), "|cff40c0ff+" .. FormatBig(sum.honor) .. "|r")
    end
    if Readable(sum.ratingChange) and sum.ratingChange ~= 0 then
        local color = sum.ratingChange > 0 and "|cff33ff55+" or "|cffff5555"
        local now = Readable(sum.rating) and (" (" .. sum.rating .. ")") or ""
        Add(T("Rating"), color .. sum.ratingChange .. "|r" .. now)
    end
    Add(T("Killing Blows"), FormatBig(sum.killingBlows))
    Add(T("Honorable Kills"), FormatBig(sum.honorableKills))
    Add(T("Deaths"), FormatBig(sum.deaths))
    Add(T("Damage Done"), FormatBig(sum.damageDone))
    Add(T("Healing Done"), FormatBig(sum.healingDone))

    if sum.mapWins or sum.mapLosses then
        local w, l = sum.mapWins or 0, sum.mapLosses or 0
        local games = w + l
        if games > 0 then
            local pct = math.floor(w / games * 100 + 0.5)
            Add(T("Record Here"), string.format("|cff33ff55%d %s|r  |cffff5555%d %s|r  (%d%%)", w, T("W"), l, T("L"), pct))
        end
    end
    if sum.streak and sum.streak >= 2 then
        Add(T("Streak"), sum.streakWon and ("|cff33ff55" .. TF("%d wins in a row", sum.streak) .. "|r")
                                    or ("|cffff5555" .. TF("%d losses in a row", sum.streak) .. "|r"))
    end
    if sum.sessionWins or sum.sessionLosses then
        local text = (sum.sessionWins or 0) .. " " .. T("W") .. " / " .. (sum.sessionLosses or 0) .. " " .. T("L")
        if sum.sessionHonor and sum.sessionHonor > 0 then
            text = text .. ", |cff40c0ff" .. TF("+%s honor", FormatBig(sum.sessionHonor)) .. "|r"
        end
        Add(T("This Session"), text)
    end

    local top = 92
    for i, row in ipairs(rows) do
        local r = GetRow(i)
        r.label:ClearAllPoints()
        r.label:SetPoint("TOPLEFT", summaryFrame, "TOPLEFT", 20, -(top + (i - 1) * ROW_H))
        r.value:ClearAllPoints()
        r.value:SetPoint("TOPRIGHT", summaryFrame, "TOPRIGHT", -20, -(top + (i - 1) * ROW_H))
        r.label:SetText(row[1])
        r.value:SetText(row[2])
        r.label:Show()
        r.value:Show()
    end
    for i = #rows + 1, #sumRows do
        sumRows[i].label:Hide()
        sumRows[i].value:Hide()
    end
    summaryFrame:SetHeight(top + #rows * ROW_H + 46)
end

summaryFrame:SetScript("OnUpdate", function(self, elapsed)
    if not closeAt then
        sumCountdown:SetText("")
        return
    end
    -- Hovering the window pauses the countdown
    if not self:IsMouseOver() then closeAt = closeAt - elapsed end
    if closeAt <= 0 then
        closeAt = nil
        self:Hide()
        return
    end
    sumCountdown:SetText(TF("Closes in %ds", math.ceil(closeAt)))
end)

local function ShowSummary(sum, ignoreFilters)
    if not sum or not addonNamespace.IncDB then return end
    if not ignoreFilters then
        if not addonNamespace.IncDB.matchSummary then return end
        if sum.kind == "arena" and not addonNamespace.IncDB.summaryArena then return end
        if sum.kind ~= "arena" and not addonNamespace.IncDB.summaryBG then return end
    end
    shownSummary = sum
    ApplySummaryLook()
    RestoreSummaryPosition()
    RenderSummary(sum)
    local secs = tonumber(addonNamespace.IncDB.summaryAutoClose) or 30
    closeAt = (secs > 0) and secs or nil
    summaryFrame:Show()
end

-- Copies the readable parts of your own scoreboard line into the summary
local function CaptureScoreboard(sum)
    if not (C_PvP and C_PvP.GetScoreInfoByPlayerGuid) then return end
    local okGuid, guid = pcall(UnitGUID, "player")
    if not okGuid or IsSecretValue(guid) or not guid then return end
    local ok, info = pcall(C_PvP.GetScoreInfoByPlayerGuid, guid)
    if not ok or type(info) ~= "table" then return end
    local fields = { "killingBlows", "honorableKills", "deaths", "damageDone", "healingDone", "rating", "ratingChange" }
    for _, f in ipairs(fields) do
        local v = info[f]
        if Readable(v) then sum[f] = v end
    end
    -- A snapshot may already include rewards still in the event queue.
    if Readable(info.honorGained) then return info.honorGained end
end

-- ========== Full scoreboard ==========
-- Every player in the match with every column the game gives: kills,
-- deaths, damage, healing, honor and the map's own objective columns (flag
-- captures, bases assaulted, carts and so on). Fields are read one at a time,
-- never looped over, and anything the game locks is left out.

-- Full scoreboards kept per character, from the PvP Stats settings
local function MaxMatchDetails()
    local n = addonNamespace.IncDB and tonumber(addonNamespace.IncDB.statsKeepMatches)
    if not n then return 50 end
    return math.max(10, math.min(100, math.floor(n)))
end

local function Num(v)
    if type(v) ~= "number" or IsSecretValue(v) then return nil end
    return v
end

local function Str(v)
    if type(v) ~= "string" or IsSecretValue(v) or v == "" then return nil end
    return v
end

-- The map's own columns, in the scoreboard's order: { id =, name = }
local function ReadColumns()
    local cols = {}
    if C_PvP and C_PvP.GetMatchPVPStatColumns then
        local ok, list = pcall(C_PvP.GetMatchPVPStatColumns)
        if ok and type(list) == "table" then
            for i = 1, 12 do
                local okC, c = pcall(function() return list[i] end)
                if not okC or type(c) ~= "table" then break end
                local id, name, order = Num(c.pvpStatID), Str(c.name), Num(c.orderIndex)
                if id and name then cols[#cols + 1] = { id = id, name = name, order = order or i } end
            end
            table.sort(cols, function(a, b) return a.order < b.order end)
        end
    elseif GetNumBattlefieldStats then
        -- Older clients: columns by index
        local okN, n = pcall(GetNumBattlefieldStats)
        for i = 1, (okN and Num(n)) or 0 do
            local okI, text = pcall(GetBattlefieldStatInfo, i)
            if okI and Str(text) then cols[#cols + 1] = { id = i, name = text, order = i } end
        end
    end
    return cols
end

local function ReadPlayer(i, cols)
    local p
    if C_PvP and C_PvP.GetScoreInfo then
        local info = C_PvP.GetScoreInfo(i)
        if type(info) ~= "table" then return nil end
        p = {
            name = Str(info.name), class = Str(info.classToken), spec = Str(info.talentSpec),
            faction = Num(info.faction), kb = Num(info.killingBlows), hk = Num(info.honorableKills),
            deaths = Num(info.deaths), dmg = Num(info.damageDone), heal = Num(info.healingDone),
            honor = Num(info.honorGained), rating = Num(info.rating), ratingChange = Num(info.ratingChange),
            obj = {},
        }
        local stats = info.stats
        if type(stats) == "table" then
            for j = 1, 12 do
                local okS, st = pcall(function() return stats[j] end)
                if not okS or type(st) ~= "table" then break end
                local id, value = Num(st.pvpStatID), Num(st.pvpStatValue)
                if id and value then
                    for c, col in ipairs(cols) do
                        if col.id == id then p.obj[c] = value end
                    end
                end
            end
        end
    elseif GetBattlefieldScore then
        local name, kb, hk, deaths, honor, faction, _, _, _, classToken, dmg, heal = GetBattlefieldScore(i)
        p = {
            name = Str(name), class = Str(classToken), faction = Num(faction), kb = Num(kb), hk = Num(hk),
            deaths = Num(deaths), dmg = Num(dmg), heal = Num(heal), honor = Num(honor), obj = {},
        }
        if GetBattlefieldStatData then
            for c = 1, #cols do
                local okD, v = pcall(GetBattlefieldStatData, i, c)
                if okD then p.obj[c] = Num(v) end
            end
        end
    end
    if not (p and p.name) then return nil end
    p.short = p.name:gsub("%-.*$", "")
    if addonNamespace.IsMyScoreboardName then
        local okMe, me = pcall(addonNamespace.IsMyScoreboardName, p.name)
        if okMe and me then p.me = true end
    end
    return p
end

-- Everything about the match on screen right now, or nil outside a match
local function ReadMatch()
    local okCount, count = pcall(GetNumBattlefieldScores)
    count = okCount and Num(count) or 0
    local name, instanceType = GetInstanceInfo()
    local m = {
        map = Str(name) or "Unknown", kind = instanceType, players = {},
        columns = {}, live = true,
    }
    local cols = ReadColumns()
    for c, col in ipairs(cols) do m.columns[c] = col.name end
    for i = 1, count do
        local ok, p = pcall(ReadPlayer, i, cols)
        if ok and p then m.players[#m.players + 1] = p end
    end
    -- Your team: your own row first, then the game's answer
    for _, p in ipairs(m.players) do
        if p.me then m.myFaction = p.faction end
    end
    if m.myFaction == nil then
        local okF, f = pcall(GetBattlefieldArenaFaction)
        m.myFaction = okF and Num(f) or ((UnitFactionGroup("player") == "Alliance") and 1 or 0)
    end
    local okD, d = pcall(C_PvP and C_PvP.GetActiveMatchDuration)
    m.duration = okD and Num(d) or nil
    if S.GetBGScore then
        local a, h, amax, hmax = S.GetBGScore()
        m.scoreA, m.scoreH, m.scoreMax = Num(a), Num(h), Num(amax) or Num(hmax)
    end
    local okSpec, specIndex = pcall(GetSpecialization)
    if okSpec and Num(specIndex) then
        local okI, _, specName = pcall(GetSpecializationInfo, specIndex)
        if okI then m.mySpec = Str(specName) end
    end
    return m
end

-- Copies a fresh read into a saved match, keeping numbers the game has since
-- locked again
local function MergeMatch(saved, fresh)
    if not (saved and fresh) then return end
    if #fresh.players >= #(saved.players or {}) then
        local old = {}
        for _, p in ipairs(saved.players or {}) do old[p.name] = p end
        for _, p in ipairs(fresh.players) do
            local o = old[p.name]
            if o then
                for _, f in ipairs({ "kb", "hk", "deaths", "dmg", "heal", "honor", "rating", "ratingChange", "spec", "class" }) do
                    if p[f] == nil then p[f] = o[f] end
                end
                for c, v in pairs(o.obj or {}) do
                    if p.obj[c] == nil then p.obj[c] = v end
                end
            end
        end
        saved.players = fresh.players
    end
    if #fresh.columns > 0 then saved.columns = fresh.columns end
    saved.scoreA = fresh.scoreA or saved.scoreA
    saved.scoreH = fresh.scoreH or saved.scoreH
    saved.scoreMax = fresh.scoreMax or saved.scoreMax
    saved.myFaction = fresh.myFaction or saved.myFaction
end

local lastMatchDetail = nil
-- Keep the two cumulative observations separate. Never add a currency
-- delta to the scoreboard total. The summary can outlive the loading screen.
local finishedSummary, eventHonor, boardHonor = nil, 0, 0

local function SyncHonor(snapshot)
    if not finishedSummary or not lastMatchEntry then return end
    if Readable(snapshot) then boardHonor = math.max(boardHonor, snapshot) end
    local total = math.max(eventHonor, boardHonor)
    lastMatchEntry.honor = total
    if lastMatchDetail then lastMatchDetail.honor = total end
    finishedSummary.honor = total
    -- Session totals measure currency actually received this login.
    finishedSummary.sessionHonor = session.honor
    if shownSummary == finishedSummary and summaryFrame:IsShown() then
        RenderSummary(finishedSummary)
    end
end

-- ========== Events from the rest of the file ==========

function Stats.OnCurrencyChanged(currencyType, quantity, quantityChange)
    if currencyType == CONQUEST_CURRENCY_ID and Readable(quantityChange) and quantityChange > 0 then
        session.conquest = session.conquest + quantityChange
        local afterMatch = lastMatchDetail and matchCompleteTime and (GetTime() - matchCompleteTime) < HONOR_GRACE
        if afterMatch then lastMatchDetail.conquest = (lastMatchDetail.conquest or 0) + quantityChange end
        return
    end
    if currencyType ~= HONOR_CURRENCY_ID then return end
    if not Readable(quantityChange) or quantityChange <= 0 then return end
    session.honor = session.honor + quantityChange

    local afterMatch = lastMatchEntry and matchCompleteTime and (GetTime() - matchCompleteTime) < HONOR_GRACE
    if afterMatch then
        eventHonor = eventHonor + quantityChange
        SyncHonor()
        RenderWindow()
    elseif IsInPvP() then
        matchHonor = matchHonor + quantityChange
    end
end

-- Forever can provide the player's indexed row even when GUID lookup
-- isn't available. Feed the snapshot into the same reconciliation path.
local function SyncForeverRow(match)
    if not S.IS_FOREVER then return end
    for _, row in ipairs(match.players) do
        if row.me and Readable(row.honor) then
            SyncHonor(row.honor)
            return
        end
    end
end

-- Scoreboard numbers settle a moment after the match ends
function Stats.OnScoreUpdate()
    if not (lastMatchEntry and matchCompleteTime and IsInPvP()) then return end
    if GetTime() - matchCompleteTime >= HONOR_GRACE then return end
    if finishedSummary then SyncHonor(CaptureScoreboard(finishedSummary)) end
    -- Damage and healing often unlock once the match is over
    if lastMatchDetail then
        local ok, fresh = pcall(ReadMatch)
        if ok and fresh then
            SyncForeverRow(fresh)
            MergeMatch(lastMatchDetail, fresh)
        end
        RenderWindow()
    end
end

function Stats.OnEnteringWorld()
    local inPvP = IsInPvP()
    if inPvP then
        -- A new match: start fresh and close any summary still on screen
        matchHonor = 0
        lastMatchEntry, matchCompleteTime, lastMatchDetail = nil, nil, nil
        finishedSummary, eventHonor, boardHonor = nil, 0, 0
        summaryFrame:Hide()
        return
    end

    local store = CharStore()
    local pending = store and store.pendingSummary
    if not pending then return end
    if not pending.savedAt or time() - pending.savedAt > SUMMARY_MAX_AGE then
        store.pendingSummary = nil
        return
    end
    C_Timer.After(SUMMARY_SHOW_DELAY, function()
        if IsInPvP() then return end
        local s = CharStore()
        local p = s and s.pendingSummary
        if not p then return end
        s.pendingSummary = nil
        ShowSummary(p)
    end)
end

function Stats.OnLeavingWorld()
    -- Kept on purpose: honor that lands after you click Leave still counts
end

-- /incsummary: show the last match summary again
function Stats.ShowLastSummary()
    local store = CharStore()
    local last = store and (store.pendingSummary or store.lastSummary)
    if not last then
        print(CHAT_TAG .. T("No match summary yet. Finish a battleground or arena first."))
        return
    end
    ShowSummary(last, true)
end

function Stats.ApplySummaryLook()
    if summaryFrame:IsShown() then ApplySummaryLook() end
end

function Stats.OnMatchComplete(winner, duration)
    if not addonNamespace.DB or not IsInPvP() then return end
    local key = GetCharacterKey()
    if not key then return end
    local chars = CharacterStore()
    local s = chars[key] or {}
    chars[key] = s
    s.history = s.history or {}

    local name, instanceType = GetInstanceInfo()
    local won
    local okTeam, myTeam = pcall(GetBattlefieldArenaFaction)
    if S.IS_FOREVER and addonNamespace.GetMyScoreboardTeam then
        local team = addonNamespace.GetMyScoreboardTeam()
        if team == 0 or team == 1 then okTeam, myTeam = true, team end
    end
    if Readable(winner) and okTeam and Readable(myTeam) then
        if winner == myTeam then
            won = true
        elseif winner == 0 or winner == 1 then
            won = false
        end
    end
    if not Readable(duration) then
        local ok, d = pcall(C_PvP and C_PvP.GetActiveMatchDuration)
        duration = (ok and Readable(d)) and d or nil
    end

    local entry = {
        map      = (type(name) == "string" and not IsSecretValue(name) and name ~= "") and name or "Unknown",
        kind     = instanceType,
        won      = won,
        duration = duration,
        honor    = matchHonor,
        time     = time(),
    }
    -- The spec you played, for the Trends page
    do
        local okS, specIndex = pcall(GetSpecialization)
        if okS and type(specIndex) == "number" and not IsSecretValue(specIndex) then
            local okI, _, specName = pcall(GetSpecializationInfo, specIndex)
            if okI and type(specName) == "string" and not IsSecretValue(specName) and specName ~= "" then entry.spec = specName end
        end
    end
    table.insert(s.history, entry)
    while #s.history > MAX_HISTORY_ENTRIES do table.remove(s.history, 1) end
    lastMatchEntry, lastMatchDetail = entry, nil
    eventHonor, boardHonor = matchHonor, 0
    matchCompleteTime = GetTime()
    matchHonor        = 0

    if won == true then
        session.wins = session.wins + 1
    elseif won == false then
        session.losses = session.losses + 1
    end

    -- Build and save the summary now, so the loading screen can't lose it
    local mapW, mapL = MapRecord(s.history, entry.map)
    local streak, streakWon = Streak(s.history)
    local summary = {
        map = entry.map, kind = entry.kind, won = won, duration = duration,
        honor = entry.honor, time = entry.time, savedAt = time(),
        mapWins = mapW, mapLosses = mapL,
        streak = streak, streakWon = streakWon,
        sessionWins = session.wins, sessionLosses = session.losses, sessionHonor = session.honor,
    }
    finishedSummary = summary
    SyncHonor(CaptureScoreboard(summary))

    -- The full scoreboard for the PvP Stats window, last 50 matches
    local okM, detail = pcall(ReadMatch)
    if okM and detail then
        SyncForeverRow(detail)
        detail.live = nil
        detail.map, detail.kind, detail.won = entry.map, entry.kind, won
        detail.duration = duration or detail.duration
        detail.honor, detail.time = entry.honor, entry.time
        if not entry.spec and detail.mySpec then entry.spec = detail.mySpec end
        detail.winner = Readable(winner) and winner or nil
        s.matches = s.matches or {}
        table.insert(s.matches, detail)
        while #s.matches > MaxMatchDetails() do table.remove(s.matches, 1) end
        lastMatchDetail = detail
    end

    local store = CharStore()
    if store then
        store.pendingSummary = summary
        store.lastSummary    = summary
    end
    -- Publish all three records before requesting another scoreboard event.
    pcall(RequestBattlefieldScoreData)
    RenderWindow()
end

-- What the rest of the file needs from this section
Stats.RequestRefresh       = RequestStatsRefresh
Stats.ReadMatch            = ReadMatch
-- Lowering Full Scoreboards to Keep drops the oldest right away
Stats.TrimMatches          = function()
    local max = MaxMatchDetails()
    for _, c in pairs(addonNamespace.DB and addonNamespace.DB.global.characters or {}) do
        if type(c.matches) == "table" then
            while #c.matches > max do table.remove(c.matches, 1) end
        end
    end
    RenderWindow()
end
Stats.Session              = function() return session end
Stats.CharacterList        = function() RebuildCharacterList() return characterList end
Stats.FormatBig            = FormatBig
Stats.FormatMatchTime      = FormatMatchTime
Stats.ResetHistory         = function(key)
    local stats = key and addonNamespace.DB and addonNamespace.DB.global.characters[key]
    if not (stats and type(stats.history) == "table" and #stats.history > 0) then
        print(CHAT_TAG .. T("There's no match history to clear for this character."))
        return
    end
    local dialog = StaticPopup_Show("INCOMINGBG_RESET_HISTORY", key:match("^[^%-]+") or key)
    if dialog then dialog.data = key end
end
Stats.RebuildCharacterList = RebuildCharacterList
Stats.Migrate              = MigrateOldStats
function Stats.IsSaveDeferred() return statsSaveDeferred end

end -- PvP stats block

-- Shared with the files that load after this one
addonNamespace.S.Stats = Stats
