-- Incoming-BG: SpecLabels.lua
-- Enemy spec labels on nameplates.

local addonName, addonNamespace = ...
local UnitName = addonNamespace.S.UnitName
local T, TF = addonNamespace.T, addonNamespace.TF   -- translations
local S = addonNamespace.S

local CHAT_TAG = S.CHAT_TAG
local IsInPvP = S.IsInPvP

-- Enemy spec labels
-- Shows each enemy player's spec above their nameplate in their class color, taken
-- from the battleground scoreboard. Blizzard keeps enemy specs secret in Midnight,
-- so the addon never reads the spec. It matches the plate to the scoreboard by name
-- and hands the secret value straight to a text label, which the game then draws.

do -- kept in a block so these locals don't count toward the file's 200 local limit

local SPEC_SCORE_REFRESH = 10

local enemyScoreCache   = {}  -- short name -> { spec = <secret value>, class = class token }
local ambiguousNames    = {}  -- short names shared by two enemies, skipped to avoid wrong labels
local specLabels        = {}  -- keyed by nameplate UnitFrame
local specLabelsBlocked = false
local scoreTicker

local function SpecLabelsActive()
    return addonNamespace.IncDB and addonNamespace.IncDB.enemySpecLabels and not specLabelsBlocked and IsInPvP()
end

local function SpecMyFaction()
    -- Your own scoreboard row is the most reliable answer
    local team = addonNamespace.GetMyScoreboardTeam and addonNamespace.GetMyScoreboardTeam()
    if team ~= nil then return team end
    if GetBattlefieldArenaFaction then
        local ok, faction = pcall(GetBattlefieldArenaFaction)
        if ok and type(faction) == "number" then return faction end
    end
    return (UnitFactionGroup("player") == "Alliance") and 1 or 0
end

-- Builds a fresh cache and only swaps it in if it found enemies, so a read that
-- fails mid combat never wipes good data.
local function RebuildEnemyScoreCache()
    local okCount, count = pcall(GetNumBattlefieldScores)
    if not okCount or type(count) ~= "number" or (issecretvalue and issecretvalue(count)) or count == 0 then return false end
    local myFaction = SpecMyFaction()
    local fresh, dupes, added = {}, {}, 0
    for i = 1, count do
        pcall(function()
            local info = C_PvP.GetScoreInfo(i)
            if type(info) ~= "table" then return end
            local faction = info.faction
            if (issecretvalue and issecretvalue(faction)) or faction == myFaction then return end
            -- Never treat yourself as an enemy, whatever the faction fields say
            if addonNamespace.IsMyScoreboardName and addonNamespace.IsMyScoreboardName(info.name) then return end
            local short = info.name:gsub("%-.*$", "")
            if short == "" then return end
            if fresh[short] then dupes[short] = true end
            fresh[short] = { spec = info.talentSpec, class = info.classToken, className = info.className }
            added = added + 1
        end)
    end
    if added == 0 then return false end
    enemyScoreCache = fresh
    ambiguousNames = dupes
    return true
end

local function GetSpecLabel(unitFrame)
    local label = specLabels[unitFrame]
    if not label then
        label = unitFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        label:SetPoint("BOTTOM", unitFrame, "TOP", 0, 2)
        local font, size = label:GetFont()
        if font then label:SetFont(font, (size or 10) + 1, "OUTLINE") end
        label:Hide()
        specLabels[unitFrame] = label
    end
    return label
end

local function HideSpecLabel(unitFrame)
    local label = specLabels[unitFrame]
    if label then label:Hide() end
end

local function UpdateSpecLabel(unit)
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate or not plate.UnitFrame then return end
    local unitFrame = plate.UnitFrame

    if not SpecLabelsActive() then
        HideSpecLabel(unitFrame)
        return
    end

    local okEnemy, isEnemy = pcall(function()
        if UnitIsPlayer(unit) and UnitCanAttack("player", unit) then return true end
        return false
    end)
    if not okEnemy or not isEnemy then
        HideSpecLabel(unitFrame)
        return
    end

    -- Fails quietly if the name is ever secret, for example during combat
    local okName, short = pcall(function()
        local name = UnitName(unit)
        if type(name) ~= "string" or (issecretvalue and issecretvalue(name)) then return nil end
        return (name:gsub("%-.*$", ""))
    end)
    if not okName or not short or short == "" then
        HideSpecLabel(unitFrame)
        return
    end

    local entry = enemyScoreCache[short]
    if not entry or ambiguousNames[short] then
        HideSpecLabel(unitFrame)
        return
    end

    local label = GetSpecLabel(unitFrame)
    local okSet = pcall(function()
        label:SetText(entry.spec)
        local c = entry.class and RAID_CLASS_COLORS[entry.class]
        if c then
            label:SetTextColor(c.r, c.g, c.b)
        else
            label:SetTextColor(1, 1, 1)
        end
    end)
    if not okSet then
        -- Only happens if a future patch blocks displaying enemy specs
        specLabelsBlocked = true
        label:Hide()
        print(CHAT_TAG .. "Blizzard blocks showing enemy specs, so spec labels have been turned off.")
        return
    end
    label:Show()
end

local function HideAllSpecLabels()
    for _, label in pairs(specLabels) do
        label:Hide()
    end
end

local function RefreshAllSpecLabels()
    if not SpecLabelsActive() then
        HideAllSpecLabels()
        return
    end
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if UnitExists(unit) then
            UpdateSpecLabel(unit)
        end
    end
end
addonNamespace.RefreshSpecLabels = RefreshAllSpecLabels

-- Used by the map and main window to name and label flag carriers
function addonNamespace.GetEnemyScoreEntries() return enemyScoreCache end
function addonNamespace.IsAmbiguousEnemy(short) return ambiguousNames[short] and true or false end
function addonNamespace.GetEnemySpec(short)
    if not short or ambiguousNames[short] then return nil end
    local entry = enemyScoreCache[short]
    return entry and entry.spec or nil
end

local function RequestScores()
    if IsInPvP() and RequestBattlefieldScoreData then
        pcall(RequestBattlefieldScoreData)
    end
end

local specFrame = CreateFrame("Frame")
specFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
specFrame:RegisterEvent("UPDATE_BATTLEFIELD_SCORE")
specFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
specFrame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
specFrame:SetScript("OnEvent", function(_, event, unit)
    if event == "NAME_PLATE_UNIT_ADDED" then
        UpdateSpecLabel(unit)
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        local plate = C_NamePlate.GetNamePlateForUnit(unit)
        if plate and plate.UnitFrame then HideSpecLabel(plate.UnitFrame) end
    elseif event == "UPDATE_BATTLEFIELD_SCORE" then
        if RebuildEnemyScoreCache() then
            RefreshAllSpecLabels()
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        wipe(enemyScoreCache)
        wipe(ambiguousNames)
        HideAllSpecLabels()
        specLabelsBlocked = false
        if scoreTicker then
            scoreTicker:Cancel()
            scoreTicker = nil
        end
        if IsInPvP() then
            RequestScores()
            scoreTicker = C_Timer.NewTicker(SPEC_SCORE_REFRESH, RequestScores)
        end
    end
end)

SLASH_INCSPEC1 = "/incspec"
SlashCmdList["INCSPEC"] = function()
    if not addonNamespace.IncDB then return end
    addonNamespace.IncDB.enemySpecLabels = not addonNamespace.IncDB.enemySpecLabels
    print(CHAT_TAG .. (addonNamespace.IncDB.enemySpecLabels and T("Enemy spec labels ON.") or T("Enemy spec labels OFF.")))
    RefreshAllSpecLabels()
end

end
