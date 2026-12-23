-- Incoming-BG: EnemyPanel.lua
-- Enemy Team panel: the enemy team with class icons, class colored health
-- bars and their specs, healers
-- on top, click to target, a health bar when the game can see that enemy,
-- and a flag on whoever is carrying your flag. Battlegrounds only.
--
-- How it stays inside Midnight's rules:
--  * The list comes from the scoreboard. Roles and specs are secret once the
--    match is active, so they're read during the prep time before the gates
--    open (and at the end of a match) and remembered. Each enemy's role is
--    saved as a dated hint. Only this match can confirm a healer.
--  * Specs and health are never read. They're handed straight to the text and
--    the health bar, which the game allows.
--  * Likely healers are guessed from scoreboard healing done when the game
--    shares those numbers mid match. Deaths come from the scoreboard death
--    count and from dead enemies the game can see.
--  * Health color mode uses Blizzard's color curve, so a secret health value
--    is turned into a color by the game, never read by the addon.
--  * Rows are secure buttons, so the target macros are written out of combat.
--    A roster change during combat waits for combat to end.
--  * Live health shows while the enemy is your target, focus or mouseover, on a
--    visible nameplate, carrying a flag, or targeted by a teammate. When they
--    go out of view, their last known health stays up dimmed for 30 seconds.
--    The server doesn't send health for enemies far from you, so no addon can
--    show live health for the whole team at once.

local addonName, addonNamespace = ...
local UnitName = addonNamespace.S.UnitName
local T, TF = addonNamespace.T, addonNamespace.TF   -- translations
local S = addonNamespace.S

local BGMap = S.BGMap
local CHAT_TAG = S.CHAT_TAG
local IsInBattleground = S.IsInBattleground
local IsSecretValue = S.IsSecretValue
local LSM = S.LSM
local borderOptions = S.borderOptions
local colorOptions = S.colorOptions

local EnemyPanel = {}
addonNamespace.EnemyPanel = EnemyPanel

do

local ROW_W, ROW_H, ROW_GAP = 210, 18, 2
local HEADER_H = 24
local MAX_ROWS_LIMIT = 40
local SCAN_EVERY = 0.5          -- seconds between checks of which enemies are visible
local STALE_FOR  = 30           -- seconds a last known health bar stays up, dimmed
local LIVE_ALPHA, STALE_ALPHA = 0.85, 0.35
local HISTORY_MAX = 3000        -- remembered enemy roles
local DEAD_FOR    = 35          -- seconds a row stays marked dead unless seen alive sooner

-- Likely healer guess from the scoreboard: healing done must be well above
-- their own damage done and near the top of the enemy team's healing.
-- Once flagged, a player stays flagged until their healing drops below
-- their damage, so the icon doesn't flicker as the numbers move.
local GUESS_HEAL_VS_DAMAGE = 1.5
local GUESS_SHARE_OF_TOP   = 0.25

local function Opts() return addonNamespace.IncDB end

local function Secret(v)
    return IsSecretValue(v)
end

-- Secret values can't be compared with anything, not even nil, so every
-- check looks at "is it secret" first.
local function Readable(v)
    return not Secret(v) and v ~= nil
end

local function Has(v)
    return Secret(v) or v ~= nil
end

-- ========== Roster ==========

local roster  = {}   -- full name -> { name, short, class, spec, role }
local byShort = {}   -- short name -> full name, only when unique
local order   = {}   -- sorted list of roster entries, as shown
local rosterDirty = false

local function MyFactionIndex()
    -- Your own scoreboard row is the most reliable answer
    local team = addonNamespace.GetMyScoreboardTeam and addonNamespace.GetMyScoreboardTeam()
    if team ~= nil then return team end
    if GetBattlefieldArenaFaction then
        local ok, faction = pcall(GetBattlefieldArenaFaction)
        if ok and type(faction) == "number" and not Secret(faction) then return faction end
    end
    return (UnitFactionGroup("player") == "Alliance") and 1 or 0
end

-- roleAssigned is a bitmask: 1 leader, 2 tank, 4 healer, 8 damage
local function RoleFromMask(mask)
    if type(mask) == "string" then
        if mask == "HEALER" or mask == "TANK" or mask == "DAMAGER" then return mask end
        return nil
    end
    if type(mask) ~= "number" then return nil end
    if math.floor(mask / 4) % 2 == 1 then return "HEALER" end
    if math.floor(mask / 2) % 2 == 1 then return "TANK" end
    if math.floor(mask / 8) % 2 == 1 then return "DAMAGER" end
    return nil
end

local function History()
    local g = addonNamespace.DB and addonNamespace.DB.global
    if not g then return nil end
    g.enemyRoles = g.enemyRoles or {}
    return g.enemyRoles
end

local function RememberRole(name, role)
    local h = History()
    if not h or not role then return end
    local entry = h[name]
    if entry and entry.role == role then
        entry.t = time()
        return
    end
    h[name] = { role = role, t = time() }
    -- Keep the list from growing forever: drop the oldest when it's too big
    local count = 0
    for _ in pairs(h) do count = count + 1 end
    if count > HISTORY_MAX then
        local oldestName, oldestT
        for n, e in pairs(h) do
            if not oldestT or (e.t or 0) < oldestT then oldestName, oldestT = n, e.t or 0 end
        end
        if oldestName then h[oldestName] = nil end
    end
end

-- History is advisory only. Reading a hint never renews its lifetime.
local ROLE_TTL = 24 * 60 * 60
local function HistoricalHealer(name)
    local h = History()
    local entry = h and h[name]
    if type(entry) ~= "table" or type(entry.t) ~= "number" then return nil end
    local age = time() - entry.t
    if age < 0 or age >= ROLE_TTL then
        h[name] = nil
        return nil
    end
    if entry.role == "HEALER" then return entry.t + ROLE_TTL end
end

-- Keep historical hints out of e.role, sorting, healer totals and nameplates.
local function HealerSource(e)
    if e.role == "HEALER" then return "live" end
    if e.roleLive or e.dismissed then return nil end
    if e.manualHealer then return "manual" end
    if e.likelyHealer then return "likely" end
    if e.historyUntil and time() < e.historyUntil then return "history" end
end

local colors = {
    live = {0.2, 1, 0.3}, manual = {0.3, 0.65, 1},
    history = {1, 0.48, 0.1}, likely = {1, 0.85, 0.3},
}
local function TintHealer(tex, source)
    local c = colors[source]
    tex:SetVertexColor(c[1], c[2], c[3], 1)
end

local function ApplyRole(e, role)
    local before, oldRole = HealerSource(e), e.role
    if role then
        e.role, e.roleLive = role, true
        e.manualHealer, e.likelyHealer, e.historyUntil, e.dismissed = nil, nil, nil, nil
        RememberRole(e.name, role)
    elseif not e.roleLive and not e.manualHealer and not e.dismissed then
        e.historyUntil = HistoricalHealer(e.name)
    end
    return oldRole ~= e.role or before ~= HealerSource(e)
end

local function TagHealer(e, alt)
    if e.roleLive then return false end
    if alt and HealerSource(e) then
        e.dismissed, e.manualHealer, e.likelyHealer, e.historyUntil = true, nil, nil, nil
        local h = History()
        if h then h[e.name] = nil end
    else
        e.manualHealer, e.dismissed, e.likelyHealer, e.historyUntil = true, nil, nil, nil
        RememberRole(e.name, "HEALER")
    end
    return true
end

-- Reads the enemy side of the scoreboard. Fields are read one by one, never
-- looped over, because looping over a scoreboard row is blocked in 12.0.5.
-- Returns the readable enemies and how many enemy rows couldn't be read.
local function ReadScoreboard()
    local okCount, count = pcall(GetNumBattlefieldScores)
    if not okCount or type(count) ~= "number" or Secret(count) or count == 0 then return nil, 0 end
    local myFaction = MyFactionIndex()
    local found, unreadable = {}, 0
    for i = 1, count do
        local ok = pcall(function()
            local info = C_PvP.GetScoreInfo(i)
            if type(info) ~= "table" then return end
            local faction = info.faction
            if Secret(faction) then unreadable = unreadable + 1 return end
            if faction == myFaction then return end
            local name = info.name
            if type(name) ~= "string" or Secret(name) or name == "" then
                unreadable = unreadable + 1
                return
            end
            -- Never list yourself, whatever the faction fields say
            if addonNamespace.IsMyScoreboardName and addonNamespace.IsMyScoreboardName(name) then return end
            local short = name:gsub("%-.*$", "")
            local class = info.classToken
            if type(class) ~= "string" or Secret(class) then class = nil end
            local roleMask = info.roleAssigned
            local role = Readable(roleMask) and RoleFromMask(roleMask) or nil
            -- Stats may be secret during a match; only plain numbers are kept
            local function Num(v)
                if Secret(v) or type(v) ~= "number" then return nil end
                return v
            end
            found[#found + 1] = {
                name = name, short = short, class = class, spec = info.talentSpec, role = role,
                deaths = Num(info.deaths), heal = Num(info.healingDone), dmg = Num(info.damageDone),
            }
        end)
        if not ok then unreadable = unreadable + 1 end
    end
    return found, unreadable
end

-- My own team's healers from the scoreboard, for the healer nameplate
-- marks. The scoreboard keeps working in a battleground when the game locks
-- the role of a raid member or nameplate. Returns a set with both
-- "Name-Realm" and "Name" as keys, or nil when nothing could be read.
local healerSpecNames
local function HealerSpecNames()
    if healerSpecNames then return healerSpecNames end
    -- The healer spec names in the player's own language
    local names, any = {}, false
    if GetSpecializationInfoByID then
        for _, id in ipairs({ 65, 105, 256, 257, 264, 270, 1468 }) do
            local ok, _, specName = pcall(GetSpecializationInfoByID, id)
            if ok and type(specName) == "string" and not Secret(specName) then
                names[specName] = true
                any = true
            end
        end
    end
    if any then healerSpecNames = names end
    return names
end

function EnemyPanel.FriendlyHealers()
    local okCount, count = pcall(GetNumBattlefieldScores)
    if not okCount or type(count) ~= "number" or Secret(count) or count == 0 then return nil end
    local myFaction = MyFactionIndex()
    local set, any = {}, false
    for i = 1, count do
        pcall(function()
            local info = C_PvP.GetScoreInfo(i)
            if type(info) ~= "table" then return end
            local faction = info.faction
            if Secret(faction) or faction ~= myFaction then return end
            local name = info.name
            if type(name) ~= "string" or Secret(name) or name == "" then return end
            local roleMask = info.roleAssigned
            local role = Readable(roleMask) and RoleFromMask(roleMask) or nil
            local healer = role == "HEALER"
            if role == nil then
                -- No role given: go by spec. Holy and Restoration are only
                -- healer specs, so the name alone is enough.
                local spec = info.talentSpec
                healer = type(spec) == "string" and not Secret(spec) and HealerSpecNames()[spec] == true
            end
            any = true
            if healer then
                set[name] = true
                set[(name:gsub("%-.*$", ""))] = true
            end
        end)
    end
    return any and set or nil
end

local function RebuildIndex()
    wipe(byShort)
    local seen = {}
    for full, e in pairs(roster) do
        if seen[e.short] then
            byShort[e.short] = false   -- two enemies share this short name
        else
            seen[e.short] = true
            byShort[e.short] = full
        end
    end
end

local function IsHealerish(e)
    return e.role == "HEALER" or e.manualHealer == true or e.likelyHealer == true
end

local function SortRoster()
    wipe(order)
    for _, e in pairs(roster) do order[#order + 1] = e end
    table.sort(order, function(a, b)
        local ah, bh = IsHealerish(a), IsHealerish(b)
        if ah ~= bh then return ah end
        local ac, bc = a.class or "ZZZ", b.class or "ZZZ"
        if ac ~= bc then return ac < bc end
        return a.name < b.name
    end)
end

-- Flags likely healers from healing done. Skips anyone whose role was read
-- from this match's scoreboard, since that's the real answer. Returns true
-- when any flag changed, so the list can re-sort.
function EnemyPanel.GuessHealers()
    local o = Opts()
    local on = not (o and o.enemyPanelGuessHealers == false)
    local top = 0
    for _, e in pairs(roster) do
        if e.heal and e.heal > top then top = e.heal end
    end
    local changed = false
    for _, e in pairs(roster) do
        local likely = e.test and e.likelyHealer or false
        if on and not e.test and not e.roleLive and not e.manualHealer
            and not e.dismissed and e.heal and e.dmg and top > 0 then
            if e.likelyHealer then
                likely = e.heal >= e.dmg
            else
                likely = e.heal >= e.dmg * GUESS_HEAL_VS_DAMAGE and e.heal >= top * GUESS_SHARE_OF_TOP
            end
        end
        if (e.likelyHealer or false) ~= likely then
            e.likelyHealer = likely or nil
            changed = true
        end
    end
    return changed
end

-- Merges a scoreboard read into the roster. Players are only removed when
-- every enemy row was readable, so a partly hidden scoreboard never wipes
-- good data.
local function UpdateRoster()
    local found, unreadable = ReadScoreboard()
    if not found or #found == 0 then return false end
    local changed = false
    local present = {}
    for _, f in ipairs(found) do
        present[f.name] = true
        local e = roster[f.name]
        if not e then
            e = { name = f.name, short = f.short }
            roster[f.name] = e
            changed = true
        end
        if f.class and e.class ~= f.class then e.class = f.class; changed = true end
        -- The spec may be a secret value, which can't be compared. A readable
        -- spec always replaces what's stored; a secret one only replaces
        -- nothing or another secret, so a readable spec is never lost.
        if Has(f.spec) then
            if not Secret(f.spec) then
                e.spec = f.spec
            elseif Secret(e.spec) or e.spec == nil then
                e.spec = f.spec
            end
        end
        -- A death count that went up means they just died, even out of view
        if f.deaths then
            if e.deaths and f.deaths > e.deaths then e.deadAt = GetTime() end
            e.deaths = f.deaths
        end
        e.heal, e.dmg = f.heal, f.dmg
        if ApplyRole(e, f.role) then changed = true end
    end
    if unreadable == 0 then
        for name in pairs(roster) do
            if not present[name] then roster[name] = nil; changed = true end
        end
    end
    if EnemyPanel.GuessHealers() then changed = true end
    if changed then
        RebuildIndex()
        rosterDirty = true
    end
    return changed
end

local function ClearRoster()
    wipe(roster)
    wipe(byShort)
    wipe(order)
    rosterDirty = true
end

-- ========== Test mode ==========
-- A pretend enemy team so players can see, move and size the panel before a
-- match. Clicks do nothing in test mode, and it ends on the next loading screen.

local testMode = false
local TEST_TEAM = {
    { "Lightweaver", "PRIEST",      "Holy",         "HEALER",  72 },
    { "Sproutmend",  "DRUID",       "Restoration",  "HEALER",  64, nil, true },
    { "Tidecaller",  "SHAMAN",      "Restoration",  nil,       35, nil, nil, true },
    { "Ironwall",    "WARRIOR",     "Protection",   "TANK",    90 },
    { "Shadowstep",  "ROGUE",       "Subtlety",     "DAMAGER", 55, true },
    { "Frostbyte",   "MAGE",        "Frost",        "DAMAGER", nil },
    { "Felblaze",    "WARLOCK",     "Destruction",  "DAMAGER", nil },
    { "Arrowstorm",  "HUNTER",      "Marksmanship", "DAMAGER", 100 },
    { "Doomblade",   "DEATHKNIGHT", "Unholy",       "DAMAGER", nil, nil, nil, nil, true },
    { "Dawnsworn",   "PALADIN",     "Retribution",  "DAMAGER", nil },
}
local testCarrier = nil

local function FillTestRoster()
    wipe(roster)
    testCarrier = nil
    for _, t in ipairs(TEST_TEAM) do
        local e = { name = t[1], short = t[1], class = t[2], spec = t[3], role = t[4], test = true }
        if t[5] then e.fakeHP, e.fakeDir = t[5], (math.random(2) == 1) and 1 or -1 end
        if t[6] then testCarrier = t[1] end
        if t[7] then e.fakeStale = true end
        if t[8] then e.likelyHealer = true end
        if t[9] then e.fakeDead = true end
        roster[e.name] = e
    end
    RebuildIndex()
    rosterDirty = true
end

-- Gently moves the pretend health bars so they look alive
local function AnimateTestHealth()
    for _, e in pairs(roster) do
        if e.fakeHP and not e.fakeStale then
            e.fakeHP = e.fakeHP + e.fakeDir * math.random(2, 7)
            if e.fakeHP >= 100 then e.fakeHP, e.fakeDir = 100, -1 end
            if e.fakeHP <= 15 then e.fakeHP, e.fakeDir = 15, 1 end
        end
    end
end

local function EntryForName(name, realm)
    if type(name) ~= "string" or Secret(name) then return nil end
    if Secret(realm) then realm = nil end
    if type(realm) == "string" and realm ~= "" then
        local e = roster[name .. "-" .. realm]
        if e then return e end
    end
    local e = roster[name]
    if e then return e end
    local full = byShort[name]
    return full and roster[full] or nil
end

-- ========== Window ==========

local panel = CreateFrame("Frame", "IncCalloutEnemyPanel", UIParent, "BackdropTemplate")
panel:SetSize(ROW_W + 12, HEADER_H + 8)
panel:SetPoint("LEFT", UIParent, "LEFT", 40, 0)
panel:SetFrameStrata("MEDIUM")
panel:SetClampedToScreen(true)
panel:SetMovable(true)
panel:EnableMouse(true)
panel:RegisterForDrag("LeftButton")
panel:Hide()

local dragging = false
panel:SetScript("OnDragStart", function(self)
    local o = Opts()
    if (o and o.enemyPanelLocked) or InCombatLockdown() then return end
    self:StartMoving()
    dragging = true
end)
panel:SetScript("OnDragStop", function(self)
    if dragging and not InCombatLockdown() then self:StopMovingOrSizing() end
    dragging = false
    local o = Opts()
    if o then
        local point, _, relPoint, x, y = self:GetPoint(1)
        o.enemyPanelPos = { point = point, relPoint = relPoint, x = x, y = y }
    end
end)

local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -7)
title:SetJustifyH("LEFT")

local subtitle = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
subtitle:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -8)
subtitle:SetJustifyH("RIGHT")

local stopTest = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
stopTest:SetSize(70, 18)
stopTest:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -5, -4)
stopTest:SetText(T("End Test"))
stopTest:Hide()

local rows = {}

local ENEMY_MARK_ICON = "Interface\\AddOns\\IncCallout\\res\\Heal.png"
local TANK_ATLAS   = "roleicon-tiny-tank"

-- Reuse the addon healer artwork so its tint matches the nameplate.
local function SetRoleIcon(tex, e)
    local source = HealerSource(e)
    if source then
        tex:SetTexture(ENEMY_MARK_ICON)
        TintHealer(tex, source)
        tex:SetAlpha(source == "history" and 0.75 or 1)
    elseif e.role == "TANK" then
        tex:SetVertexColor(1, 1, 1, 1)
        if not pcall(tex.SetAtlas, tex, TANK_ATLAS) then
            tex:SetColorTexture(0.4, 0.6, 1, 1)
        end
        tex:SetAlpha(1)
    else
        tex:SetAlpha(0)
    end
end

local function CreateRow(i)
    local b = CreateFrame("Button", "IncCalloutEnemyRow" .. i, panel, "SecureActionButtonTemplate")
    b:SetSize(ROW_W, ROW_H)
    b:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -(HEADER_H + (i - 1) * (ROW_H + ROW_GAP)))
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("type1", "macro")
    b:SetAttribute("type2", "macro")
    -- A modified click looks for "shift-type1" or "*type1", never plain "type1",
    -- so the modified clicks need their own action type or they do nothing
    b:SetAttribute("*type1", "macro")
    b:SetAttribute("shift-type1", "macro")
    b:SetAttribute("ctrl-type1", "macro")
    b:SetAttribute("alt-type1", "macro")
    b:SetAttribute("macrotext1", "")
    b:SetAttribute("alt-macrotext1", "")
    b:SetAttribute("macrotext2", "")
    b:SetAttribute("shift-macrotext1", "")
    b:SetAttribute("ctrl-macrotext1", "")

    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    b.bg:SetColorTexture(0, 0, 0, 0.45)

    -- Health bar fills the row behind the text. Its visibility is set with
    -- alpha, which is always allowed, so it can change in combat.
    b.health = CreateFrame("StatusBar", nil, b)
    b.health:SetAllPoints(b)
    b.health:SetStatusBarTexture(LSM and LSM:Fetch("statusbar", "Blizzard") or "Interface\\TargetingFrame\\UI-StatusBar")
    b.health:SetMinMaxValues(0, 1)
    b.health:SetValue(1)
    b.health:SetAlpha(0)
    b.health:SetFrameLevel(b:GetFrameLevel())

    b.text = CreateFrame("Frame", nil, b)
    b.text:SetAllPoints(b)
    b.text:SetFrameLevel(b:GetFrameLevel() + 2)

    -- Class icon on the left edge of the row
    b.classIcon = b.text:CreateTexture(nil, "ARTWORK")
    b.classIcon:SetSize(ROW_H - 2, ROW_H - 2)
    b.classIcon:SetPoint("LEFT", b, "LEFT", 1, 0)
    b.classIcon:SetAlpha(0)

    -- Healer or tank badge sits on the class icon's lower right corner
    b.role = b.text:CreateTexture(nil, "OVERLAY")
    b.role:SetSize(11, 11)
    b.role:SetPoint("CENTER", b.classIcon, "BOTTOMRIGHT", -1, 2)
    b.role:SetAlpha(0)

    b.name = b.text:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.name:SetPoint("LEFT", b, "LEFT", ROW_H + 3, 0)
    b.name:SetWidth(112)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b.name:SetShadowColor(0, 0, 0, 1)
    b.name:SetShadowOffset(1, -1)

    b.spec = b.text:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.spec:SetPoint("RIGHT", b, "RIGHT", -20, 0)
    b.spec:SetWidth(74)
    b.spec:SetJustifyH("RIGHT")
    b.spec:SetWordWrap(false)
    b.spec:SetShadowColor(0, 0, 0, 1)
    b.spec:SetShadowOffset(1, -1)

    b.flag = b.text:CreateTexture(nil, "OVERLAY")
    b.flag:SetSize(16, 16)
    b.flag:SetPoint("RIGHT", b, "RIGHT", -2, 0)
    b.flag:SetAlpha(0)

    b.dead = b.text:CreateTexture(nil, "OVERLAY")
    b.dead:SetSize(14, 14)
    b.dead:SetPoint("RIGHT", b, "RIGHT", -3, 0)
    b.dead:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
    b.dead:SetAlpha(0)

    b.hover = b.text:CreateTexture(nil, "HIGHLIGHT")
    b.hover:SetAllPoints(b)
    b.hover:SetColorTexture(1, 1, 1, 0.08)

    b:HookScript("OnEnter", function(self)
        local e = self.entry
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(e.short, 1, 1, 1)
        local source = HealerSource(e)
        if source == "live" then
            GameTooltip:AddLine(T("Healer"), 0.2, 1, 0.3)
        elseif source == "manual" then
            GameTooltip:AddLine(T("Manually marked healer"), 0.3, 0.65, 1)
        elseif source == "history" then
            GameTooltip:AddLine(T("Past healer mark. Current role unknown."), 1, 0.48, 0.1, true)
        elseif source == "likely" then
            GameTooltip:AddLine(T("Likely healer: heals far more than they damage"), 1, 0.85, 0.3, true)
        elseif e.role == "TANK" then
            GameTooltip:AddLine(T("Tank"), 0.4, 0.6, 1)
        end
        if self.isDead then GameTooltip:AddLine(T("Dead"), 0.7, 0.7, 0.7) end
        if e.heal and e.dmg then
            local Abbr = AbbreviateLargeNumbers or tostring
            GameTooltip:AddLine(TF("Damage %s   Healing %s", Abbr(e.dmg), Abbr(e.heal)), 0.8, 0.8, 0.8)
        end
        if self.isCarrier then GameTooltip:AddLine(T(self.carrierText or T("Carrying your flag")), 1, 0.3, 0.3) end
        if not e.test then
            if self.live then
                GameTooltip:AddLine(T("Health is live"), 0.5, 1, 0.5)
            elseif e.seenAt and (GetTime() - e.seenAt) < STALE_FOR then
                GameTooltip:AddLine(TF("Last seen %d seconds ago", math.floor(GetTime() - e.seenAt)), 0.8, 0.8, 0.5)
            end
        end
        if e.test then
            GameTooltip:AddLine(T("Test player. In a battleground:"), 0.6, 0.6, 0.6)
        end
        GameTooltip:AddLine(T("Left click: target"), 0.8, 0.8, 0.8)
        GameTooltip:AddLine(T("Right click: target and focus"), 0.8, 0.8, 0.8)
        GameTooltip:AddLine(T("Shift click: call them out as a healer"), 0.8, 0.8, 0.8)
        if not e.roleLive then
            GameTooltip:AddLine(T("Alt click: mark or unmark them as a healer, no chat message"), 0.8, 0.8, 0.8)
        end
        GameTooltip:AddLine(T("Ctrl click: call them as a kill target"), 0.8, 0.8, 0.8)
        GameTooltip:AddLine(T("You can only target enemies the game can see."), 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", GameTooltip_Hide)

    -- Shift click calls them a healer. You read the spec on screen and decide,
    -- so the panel takes your word for it: it tags them as a healer and
    -- remembers it. The healer sort waits for combat to end.
    -- Alt click does the same tagging quietly, with no chat message.
    b:HookScript("PostClick", function(self, button, down)
        if down or button ~= "LeftButton" then return end
        if IsControlKeyDown() then return end
        local alt = IsAltKeyDown and IsAltKeyDown()
        if not IsShiftKeyDown() and not alt then return end
        local e = self.entry
        local o = Opts()
        if not e or e.test then return end
        if not alt and o and o.enemyPanelTagHealer == false then return end
        if TagHealer(e, alt) then
            rosterDirty = true
            if EnemyPanel.Refresh then EnemyPanel.Refresh() end
            if EnemyPanel.RefreshPlateMarks then EnemyPanel.RefreshPlateMarks() end
        end
    end)

    b:Hide()
    rows[i] = b
    return b
end

local function MaxRows()
    local o = Opts()
    local n = tonumber(o and o.enemyPanelRows) or 15
    if n < 5 then n = 5 elseif n > MAX_ROWS_LIMIT then n = MAX_ROWS_LIMIT end
    return n
end

local function ClassColor(class)
    local c = class and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 0.8, 0.8, 0.8
end

-- Health color mode: red at low health, yellow at half, green at full.
-- Live health is secret in Midnight, so the game evaluates the curve and
-- hands back a color the addon passes straight to the bar without reading it.
local healthCurve = nil
local function HealthCurve()
    if healthCurve == nil then
        healthCurve = false
        if C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor then
            local ok, curve = pcall(function()
                local c = C_CurveUtil.CreateColorCurve()
                c:AddPoint(0.0, CreateColor(0.9, 0.1, 0.1, 1))
                c:AddPoint(0.5, CreateColor(0.95, 0.85, 0.1, 1))
                c:AddPoint(1.0, CreateColor(0.1, 0.85, 0.2, 1))
                return c
            end)
            if ok and curve then healthCurve = curve end
        end
    end
    return healthCurve or nil
end

-- The same gradient worked out in Lua, for test mode and for clients where
-- health isn't secret
local function GradientColor(pct)
    if pct < 0 then pct = 0 elseif pct > 1 then pct = 1 end
    if pct < 0.5 then
        local t = pct / 0.5
        return 0.9 + (0.95 - 0.9) * t, 0.1 + (0.85 - 0.1) * t, 0.1
    end
    local t = (pct - 0.5) / 0.5
    return 0.95 + (0.1 - 0.95) * t, 0.85, 0.1 + (0.2 - 0.1) * t
end

local function HealthColorMode()
    local o = Opts()
    return o and o.enemyPanelHealthColor == "health"
end

-- Colors the bar by health for a visible unit. Returns true when it did.
local function ColorByHealth(b, e, unit)
    local curve = HealthCurve()
    if curve and UnitHealthPercent then
        local ok = pcall(function()
            local color = UnitHealthPercent(unit, true, curve)
            if color == nil then error("no color") end
            b.health:SetStatusBarColor(color:GetRGB())
            e.lastColor = color
        end)
        if ok then return true end
    end
    -- No curve support: work it out directly when health is plain numbers
    local ok = pcall(function()
        local hp, maxHP = UnitHealth(unit), UnitHealthMax(unit)
        if Secret(hp) or Secret(maxHP) or type(hp) ~= "number" or type(maxHP) ~= "number" or maxHP <= 0 then error("unreadable") end
        local r, g, bl = GradientColor(hp / maxHP)
        b.health:SetStatusBarColor(r, g, bl, 1)
        e.lastColor = { r, g, bl }
    end)
    return ok
end

local function ApplyStoredColor(b, e)
    local c = e.lastColor
    if not c then return end
    pcall(function()
        if c.GetRGB then
            b.health:SetStatusBarColor(c:GetRGB())
        else
            b.health:SetStatusBarColor(c[1], c[2], c[3], 1)
        end
    end)
end

-- Class icons: the round class atlas when the client has it, otherwise the
-- character create class sheet, which both Retail and Forever ship
local CLASS_SHEET = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
local function SetClassIcon(tex, class)
    if type(class) ~= "string" then
        tex:SetAlpha(0)
        return
    end
    local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    local okAtlas = false
    if C_Texture and C_Texture.GetAtlasInfo then
        local atlas = "classicon-" .. string.lower(class)
        if C_Texture.GetAtlasInfo(atlas) then
            okAtlas = pcall(tex.SetAtlas, tex, atlas)
        end
    end
    if not okAtlas then
        if not coords then
            tex:SetAlpha(0)
            return
        end
        tex:SetTexture(CLASS_SHEET)
        tex:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
    end
    tex:SetAlpha(1)
end

local function ApplyLook()
    local o = Opts()
    local option = borderOptions[o and o.selectedBorderIndex or 1] or borderOptions[1]
    panel:SetBackdrop({
        bgFile   = "Interface/Tooltips/UI-Tooltip-Background",
        edgeFile = option.file,
        tile     = false, tileSize = 16, edgeSize = 8,
        insets   = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    local color = (colorOptions[o and o.selectedColorIndex or 1] or colorOptions[1]).color
    panel:SetBackdropColor(color[1], color[2], color[3], color[4] or 0.8)
    panel:SetScale((o and o.enemyPanelScale) or 1)
end

local function RestorePosition()
    local o = Opts()
    local pos = o and o.enemyPanelPos
    if pos and pos.point then
        panel:ClearAllPoints()
        panel:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
    end
end

-- Call messages for Shift click and Ctrl click. %s becomes the enemy's name.
local DEFAULT_HEALER_MSG = "Enemy healer: %s! Kill the healer!"
local DEFAULT_KILL_MSG   = "Kill %s!"

local function CallText(template, fallback, name)
    local t = (type(template) == "string" and template ~= "") and template or fallback
    t = t:gsub("[\r\n]", " ")   -- one line only, so a message can never add macro commands
    local a, b = t:find("%s", 1, true)
    if a then
        t = t:sub(1, a - 1) .. name .. t:sub(b + 1)
    else
        t = t .. " " .. name
    end
    if #t > 250 then t = t:sub(1, 250) end
    return "/i " .. t
end

-- Writes the rows and their target and call macros. Out of combat only.
local function Layout()
    if InCombatLockdown() then return false end
    rosterDirty = false
    SortRoster()
    local maxRows = MaxRows()
    local shown = math.min(#order, maxRows)
    for i = 1, shown do
        local b = rows[i] or CreateRow(i)
        local e = order[i]
        b.entry = e
        if e.test then
            b:SetAttribute("macrotext1", "")
            b:SetAttribute("macrotext2", "")
            b:SetAttribute("shift-macrotext1", "")
            b:SetAttribute("ctrl-macrotext1", "")
            b:SetAttribute("alt-macrotext1", "")
        else
            local o = Opts()
            b:SetAttribute("macrotext1", "/targetexact " .. e.name)
            b:SetAttribute("macrotext2", "/targetexact " .. e.name .. "\n/focus")
            b:SetAttribute("shift-macrotext1", CallText(o and o.enemyHealerMsg, DEFAULT_HEALER_MSG, e.short))
            b:SetAttribute("ctrl-macrotext1", CallText(o and o.enemyKillMsg, DEFAULT_KILL_MSG, e.short))
            b:SetAttribute("alt-macrotext1", "/targetexact " .. e.name)
        end
        b:Show()
    end
    for i = shown + 1, #rows do
        rows[i].entry = nil
        rows[i]:SetAttribute("macrotext1", "")
        rows[i]:SetAttribute("macrotext2", "")
        rows[i]:SetAttribute("shift-macrotext1", "")
        rows[i]:SetAttribute("ctrl-macrotext1", "")
        rows[i]:SetAttribute("alt-macrotext1", "")
        rows[i]:Hide()
    end
    panel:SetHeight(HEADER_H + math.max(shown, 1) * (ROW_H + ROW_GAP) + 4)
    return true
end

-- ========== What the game can see ==========

local unitOf = {}          -- roster full name -> unit token currently showing it
local FIXED_UNITS = { "target", "focus", "mouseover", "arena1", "arena2", "arena3", "arena4", "arena5" }
local nameplateUnits = {}  -- nameplate tokens currently on screen

local function UnitEntry(unit)
    local okE, exists = pcall(UnitExists, unit)
    if not okE or Secret(exists) or not exists then return nil end
    local okP, isPlayer = pcall(UnitIsPlayer, unit)
    if not okP or Secret(isPlayer) or not isPlayer then return nil end
    local ok, name, realm = pcall(UnitName, unit)
    if not ok then return nil end
    return EntryForName(name, realm)
end

-- Teammates' targets: raid1target to raid40target (party1target to
-- party4target in a party). The game may not give health for these in
-- Midnight; when it doesn't, the bar falls back to the last known health.
local allyTargetUnits = {}
for i = 1, 40 do allyTargetUnits[#allyTargetUnits + 1] = "raid" .. i .. "target" end
local partyTargetUnits = { "party1target", "party2target", "party3target", "party4target" }

-- Health for one enemy by name, for the flag carrier bar on the main window.
-- Returns health, max and whether it is live. The values may be secret:
-- callers only hand them to a status bar, never read them.
function addonNamespace.EnemyHealthFor(name)
    local e = EntryForName(name)
    if not e then return nil end
    local unit = unitOf[e.name]
    if not unit then
        for i = 1, 5 do
            if UnitEntry("arena" .. i) == e then unit = "arena" .. i break end
        end
    end
    if unit then
        local ok, hp, maxHP = pcall(function() return UnitHealth(unit), UnitHealthMax(unit) end)
        if ok and (Secret(hp) or hp ~= nil) and (Secret(maxHP) or maxHP ~= nil) then
            e.lastHP, e.lastMax, e.seenAt = hp, maxHP, GetTime()
            return hp, maxHP, true
        end
    end
    if e.seenAt and (GetTime() - e.seenAt) < STALE_FOR then return e.lastHP, e.lastMax, false end
    return nil
end

local function ScanVisible()
    wipe(unitOf)
    for _, unit in ipairs(FIXED_UNITS) do
        local e = UnitEntry(unit)
        if e and not unitOf[e.name] then unitOf[e.name] = unit end
    end
    for unit in pairs(nameplateUnits) do
        local e = UnitEntry(unit)
        if e and not unitOf[e.name] then unitOf[e.name] = unit end
    end
    local o = Opts()
    if not (o and o.enemyPanelAllyTargets == false) then
        local list = IsInRaid() and allyTargetUnits or partyTargetUnits
        local okN, members = pcall(GetNumGroupMembers)
        local limit = (okN and type(members) == "number" and not Secret(members)) and members or #list
        for i = 1, math.min(limit, #list) do
            local e = UnitEntry(list[i])
            if e and not unitOf[e.name] then unitOf[e.name] = list[i] end
        end
    end
    -- Dead or alive, for every enemy the game can see right now
    for name, unit in pairs(unitOf) do
        local e = roster[name]
        local ok, dead = pcall(UnitIsDeadOrGhost, unit)
        if e and ok and not Secret(dead) then
            if dead then e.deadAt = GetTime() else e.deadAt = nil end
        end
    end
end

local function IsDead(e)
    if e.test then return e.fakeDead == true end
    return e.deadAt ~= nil and (GetTime() - e.deadAt) < DEAD_FOR
end

-- ========== Enemy healer nameplate marks ==========
-- Puts a healer icon over the nameplate of every enemy the panel knows is a
-- healer: confirmed this match, tagged with Shift click, or guessed
-- from healing done (gold). The spec itself is never needed: the plate is
-- matched to the roster by name, which the game shares for nameplates.

local enemyMarks = {}   -- nameplate UnitFrame -> texture

local function PlateMarksOn()
    local o = Opts()
    return not (o and o.enemyPlateMarks == false) and IsInBattleground() and not testMode
end

local function UpdateEnemyPlateMark(unit)
    local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit(unit)
    local uf = plate and plate.UnitFrame
    if not uf then return end   -- forbidden or gone: nothing an addon can touch
    local tex = enemyMarks[uf]
    local e = PlateMarksOn() and UnitEntry(unit) or nil
    local show = e and IsHealerish(e)
    if not show then
        if tex then tex:Hide() end
        return
    end
    if not tex then
        tex = uf:CreateTexture(nil, "OVERLAY")
        tex:SetSize(32, 32)
        tex:SetPoint("BOTTOM", uf, "TOP", 0, 2)
        tex:SetTexture(ENEMY_MARK_ICON)
        enemyMarks[uf] = tex
    end
    TintHealer(tex, HealerSource(e))
    tex:Show()
end

local function RefreshEnemyPlateMarks()
    if not PlateMarksOn() then
        for _, tex in pairs(enemyMarks) do tex:Hide() end
        return
    end
    for unit in pairs(nameplateUnits) do UpdateEnemyPlateMark(unit) end
end

function EnemyPanel.RefreshPlateMarks() RefreshEnemyPlateMarks() end

-- Every enemy carrying something: the one with your flag from the map's
-- carrier tracking, and every flag or orb carrier from the arena units the
-- game hands out in battlegrounds (Temple of Kotmogu can have three or four
-- at once). Returns name -> "flag" (has your flag) or "orb" (a flag or orb).
local function EnemyCarriers()
    local found = {}
    local info = BGMap.GetCarrierInfo and BGMap.GetCarrierInfo() or nil
    if info and info.enemy and info.name then
        local full = roster[info.name] and info.name or byShort[info.name]
        if full then found[full] = "flag" end
    end
    local noted = false
    for i = 1, 5 do
        local e = UnitEntry("arena" .. i)
        if e then
            if not noted and BGMap.NoteArenaCarrier then
                BGMap.NoteArenaCarrier(e.short, e.class)
                noted = true
            end
            found[e.name] = found[e.name] or "orb"
        end
    end
    return found
end

-- Live health when the game has it. Otherwise the last health seen for this
-- enemy, dimmed, for up to 30 seconds. The values may be secret: they're only
-- stored and handed back to the bar, never read.
local function UpdateHealth(b, unit)
    local o = Opts()
    local e = b.entry
    if not e or b.isDead or (o and o.enemyPanelHealth == false) then
        b.health:SetAlpha(0)
        return
    end
    if unit then
        local ok = pcall(function()
            local maxHP = UnitHealthMax(unit)
            local hp = UnitHealth(unit)
            -- Health is secret: check that first, never compare it
            if (not Secret(maxHP) and maxHP == nil) or (not Secret(hp) and hp == nil) then error("no health") end
            b.health:SetMinMaxValues(0, maxHP)
            b.health:SetValue(hp)
            e.lastHP, e.lastMax, e.seenAt = hp, maxHP, GetTime()
        end)
        if ok then
            if HealthColorMode() then ColorByHealth(b, e, unit) end
            b.health:SetAlpha(LIVE_ALPHA)
            return
        end
    end
    local keep = not (o and o.enemyPanelKeepHealth == false)
    if keep and e.seenAt and (GetTime() - e.seenAt) < STALE_FOR then
        local ok = pcall(function()
            b.health:SetMinMaxValues(0, e.lastMax)
            b.health:SetValue(e.lastHP)
        end)
        if ok and HealthColorMode() then ApplyStoredColor(b, e) end
        b.health:SetAlpha(ok and STALE_ALPHA or 0)
        return
    end
    b.health:SetAlpha(0)
end

-- Possible premade: five or more enemies from the same realm. WoW Forever
-- realms don't mix, so the check is off there. It also needs at least three
-- realms on the enemy team, so a scoreboard without realms never trips it.
local premadeInfo = nil
local function PremadeCheck(total)
    premadeInfo = nil
    local o = Opts()
    if (o and o.enemyPanelPremade == false) or addonNamespace.S.IS_FOREVER or total < 8 then return nil end
    local counts, realms = {}, 0
    for full in pairs(roster) do
        local realm = type(full) == "string" and full:match("%-(.+)$")
        if realm and realm ~= "" then
            if not counts[realm] then realms = realms + 1 end
            counts[realm] = (counts[realm] or 0) + 1
        end
    end
    if realms < 3 then return nil end
    local bestRealm, bestCount = nil, 0
    for realm, n in pairs(counts) do
        if n > bestCount then bestRealm, bestCount = realm, n end
    end
    if bestCount >= 5 then
        premadeInfo = { realm = bestRealm, count = bestCount }
        return premadeInfo
    end
    return nil
end

panel:HookScript("OnEnter", function(self)
    if not premadeInfo or (addonNamespace.S.TipsOff and addonNamespace.S.TipsOff()) then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(T("Possible premade"), 1, 0.55, 0.1)
    GameTooltip:AddLine(TF("%d enemies are from %s. They may be queued together.", premadeInfo.count, premadeInfo.realm), 1, 1, 1, true)
    GameTooltip:Show()
end)
panel:HookScript("OnLeave", GameTooltip_Hide)

local carriers = {}
-- While you're dead the game stops giving out the carriers' units, so the
-- carriers seen while you were alive are kept until you're back up
local aliveCarriers = {}

-- Refreshes names, colors, specs, health and markers. Safe in combat: only
-- text, textures, colors and alpha change.
local function Refresh()
    if not panel:IsShown() then return end
    local healers, likely, manual, deadCount, total = 0, 0, 0, 0, 0
    for _, e in pairs(roster) do
        total = total + 1
        if e.role == "HEALER" then healers = healers + 1 elseif e.likelyHealer then likely = likely + 1 end
        if e.manualHealer then manual = manual + 1 end
        if IsDead(e) then deadCount = deadCount + 1 end
    end
    local parts = {}
    if healers > 0 then parts[#parts + 1] = "|cff33ff55" .. (healers == 1 and T("1 healer") or TF("%d healers", healers)) .. "|r" end
    if likely > 0 then parts[#parts + 1] = "|cffffd94d" .. TF("+%d likely", likely) .. "|r" end
    if manual > 0 then parts[#parts + 1] = "|cff4da6ff" .. TF("+%d marked", manual) .. "|r" end
    if deadCount > 0 then parts[#parts + 1] = "|cffaaaaaa" .. TF("%d dead", deadCount) .. "|r" end
    local premade = (not testMode) and PremadeCheck(total) or nil
    if premade then parts[#parts + 1] = "|cffff8c1a" .. T("Premade?") .. "|r" end
    local healerText = table.concat(parts, "  ")
    if testMode then
        title:SetText(T("Enemy Team") .. " |cffffd100(" .. T("Test") .. ")|r")
        subtitle:SetText(healerText)
        carriers = testCarrier and { [testCarrier] = "flag" } or {}
    else
        title:SetText(T("Enemy Team") .. " |cffaaaaaa(" .. total .. ")|r")
        subtitle:SetText(healerText)
        local okDead, meDead = pcall(UnitIsDeadOrGhost, "player")
        if okDead and meDead == true then
            carriers = aliveCarriers
        else
            carriers = EnemyCarriers()
            aliveCarriers = carriers
        end
    end
    local faction = UnitFactionGroup("player")
    local flagTexture = (faction == "Horde") and "Interface\\WorldStateFrame\\HordeFlag" or "Interface\\WorldStateFrame\\AllianceFlag"
    local o = Opts()
    local showSpec = not (o and o.enemyPanelSpec == false)

    for i = 1, #rows do
        local b = rows[i]
        local e = b.entry
        if e then
            local r, g, bl = ClassColor(e.class)
            SetClassIcon(b.classIcon, e.class)
            b.name:SetText(e.short)
            -- The bar is in full class color, so the name is white to stay
            -- readable over it. The class icon shows the class at a glance.
            b.name:SetTextColor(1, 1, 1, 1)
            b.health:SetStatusBarColor(r, g, bl, 1)
            SetRoleIcon(b.role, e)
            if showSpec and Has(e.spec) then
                -- Near white so it reads clearly over the class colored health bar
                b.spec:SetTextColor(0.92, 0.92, 0.92, 1)
                local okSpec = pcall(b.spec.SetText, b.spec, e.spec)
                if not okSpec then b.spec:SetText("") end
            else
                b.spec:SetText("")
            end
            local carrying = carriers[e.name]
            b.isCarrier = carrying ~= nil
            b.carrierText = (carrying == "flag") and T("Carrying your flag") or T("Carrying a flag or orb")
            b.isDead = (not b.isCarrier) and IsDead(e)
            b.classIcon:SetDesaturated(b.isDead)
            if b.isCarrier then
                b.flag:SetTexture(flagTexture)
                b.flag:SetAlpha(1)
                b.dead:SetAlpha(0)
                b.bg:SetColorTexture(0.45, 0.05, 0.05, 0.6)
            elseif b.isDead then
                -- Dead: greyed out with a skull until they're seen alive or respawn time passes
                b.flag:SetAlpha(0)
                b.dead:SetAlpha(1)
                b.bg:SetColorTexture(0.15, 0.15, 0.15, 0.7)
                b.name:SetTextColor(0.55, 0.55, 0.55, 1)
                b.spec:SetText("")
            else
                b.flag:SetAlpha(0)
                b.dead:SetAlpha(0)
                b.bg:SetColorTexture(0, 0, 0, 0.45)
            end
            if b.isDead then
                b.live = false
                b.health:SetAlpha(0)
            elseif e.test then
                if e.fakeHP and not (o and o.enemyPanelHealth == false) then
                    b.health:SetMinMaxValues(0, 100)
                    b.health:SetValue(e.fakeHP)
                    if HealthColorMode() then
                        local hr, hg, hb = GradientColor(e.fakeHP / 100)
                        b.health:SetStatusBarColor(hr, hg, hb, 1)
                    end
                    local stale = e.fakeStale and not (o and o.enemyPanelKeepHealth == false)
                    if e.fakeStale and not stale then
                        b.health:SetAlpha(0)
                    else
                        b.health:SetAlpha(stale and STALE_ALPHA or LIVE_ALPHA)
                    end
                else
                    b.health:SetAlpha(0)
                end
            else
                b.live = unitOf[e.name] ~= nil
                UpdateHealth(b, unitOf[e.name])
            end
        end
    end
end

EnemyPanel.Refresh = function() Refresh() end

-- ========== Showing and hiding ==========

local wantShown = false
local layoutPending = false

local function ShouldShow()
    if testMode then return true end
    local o = Opts()
    return o and o.enemyPanel and IsInBattleground() or false
end

local function ApplyVisibility()
    if InCombatLockdown() then
        layoutPending = true
        return
    end
    wantShown = ShouldShow()
    if wantShown and next(roster) then
        ApplyLook()
        RestorePosition()
        Layout()
        if testMode then stopTest:Show() else stopTest:Hide() end
        panel:Show()
        ScanVisible()
        Refresh()
    else
        stopTest:Hide()
        panel:Hide()
    end
end

local function EndTest(silent)
    if not testMode then return end
    testMode = false
    ClearRoster()
    if not silent then print(CHAT_TAG .. T("Enemy Team test ended.")) end
    if IsInBattleground() then
        UpdateRoster()
    end
    ApplyVisibility()
end

function EnemyPanel.IsTesting() return testMode end

function EnemyPanel.Test()
    if InCombatLockdown() then
        print(CHAT_TAG .. T("The test can't start during combat."))
        return
    end
    if testMode then
        EndTest()
        return
    end
    if IsInBattleground() then
        print(CHAT_TAG .. T("You're in a battleground, so the panel already shows the real enemy team."))
        return
    end
    testMode = true
    FillTestRoster()
    ApplyVisibility()
    local o = Opts()
    if o and o.enemyPanelLocked then
        print(CHAT_TAG .. T("Enemy Team test started. The panel is locked, so unlock it in settings to move it."))
    else
        print(CHAT_TAG .. T("Enemy Team test started. Drag the panel where you want it, then click End Test."))
    end
end

stopTest:SetScript("OnClick", function()
    if InCombatLockdown() then return end
    EndTest()
end)

function EnemyPanel.Apply()
    if testMode then rosterDirty = true end
    ApplyVisibility()
end

function EnemyPanel.Toggle()
    local o = Opts()
    if not o then return end
    if InCombatLockdown() then
        print(CHAT_TAG .. T("The Enemy Team panel can't be turned on or off during combat."))
        return
    end
    o.enemyPanel = not o.enemyPanel
    print(CHAT_TAG .. (o.enemyPanel and T("Enemy Team panel ON.") or T("Enemy Team panel OFF.")))
    if o.enemyPanel and not IsInBattleground() then
        print(CHAT_TAG .. T("It shows in battlegrounds once the scoreboard loads."))
    end
    ApplyVisibility()
end

-- ========== Events ==========

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_LEAVING_WORLD")
events:RegisterEvent("UPDATE_BATTLEFIELD_SCORE")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("PLAYER_FOCUS_CHANGED")
events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
events:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
events:RegisterEvent("UNIT_HEALTH")
events:RegisterEvent("UNIT_MAXHEALTH")
pcall(events.RegisterEvent, events, "ARENA_OPPONENT_UPDATE")

local scanTimer = 0
local plateTimer = 0
local PLATE_EVERY = 1
local askTimer = 0
local ASK_EVERY = 2   -- seconds between scoreboard requests while the list is empty
events:SetScript("OnUpdate", function(_, elapsed)
    -- The scoreboard only arrives when something asks the server for it.
    -- Until the enemy list has filled, ask every 2 seconds so the panel pops
    -- up by itself instead of waiting for you to open the scoreboard.
    askTimer = askTimer + elapsed
    if askTimer >= ASK_EVERY then
        askTimer = 0
        if not testMode and not next(roster) and IsInBattleground() and RequestBattlefieldScoreData then
            local o = Opts()
            if o and (o.enemyPanel or o.enemyPlateMarks ~= false) then
                pcall(RequestBattlefieldScoreData)
            end
        end
    end
    -- Nameplate marks run even with the panel turned off, as a safety net
    -- for plates whose name wasn't ready the moment they appeared
    plateTimer = plateTimer + elapsed
    if plateTimer >= PLATE_EVERY then
        plateTimer = 0
        if next(roster) and IsInBattleground() then RefreshEnemyPlateMarks() end
    end
    if not panel:IsShown() then return end
    scanTimer = scanTimer + elapsed
    if scanTimer < SCAN_EVERY then return end
    scanTimer = 0
    if testMode then
        AnimateTestHealth()
    else
        ScanVisible()
    end
    Refresh()
end)

events:SetScript("OnEvent", function(_, event, unit, ...)
    if event == "PLAYER_ENTERING_WORLD" then
        if testMode then
            testMode = false
            stopTest:Hide()
        end
        ClearRoster()
        wipe(nameplateUnits)
        wipe(unitOf)
        for _, tex in pairs(enemyMarks) do tex:Hide() end
        if IsInBattleground() and RequestBattlefieldScoreData then pcall(RequestBattlefieldScoreData) end
        ApplyVisibility()
    elseif event == "PLAYER_LEAVING_WORLD" then
        if not InCombatLockdown() then panel:Hide() end
    elseif event == "UPDATE_BATTLEFIELD_SCORE" then
        if testMode or not IsInBattleground() then return end
        local changed = UpdateRoster()
        if changed then RefreshEnemyPlateMarks() end
        if InCombatLockdown() then
            if changed then layoutPending = true end
            Refresh()
        elseif changed or (ShouldShow() and not panel:IsShown()) then
            ApplyVisibility()
        else
            Refresh()
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if layoutPending or rosterDirty then
            layoutPending = false
            ApplyVisibility()
        end
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        if unit then
            nameplateUnits[unit] = true
            UpdateEnemyPlateMark(unit)
        end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        if unit then
            nameplateUnits[unit] = nil
            local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit(unit)
            local tex = plate and plate.UnitFrame and enemyMarks[plate.UnitFrame]
            if tex then tex:Hide() end
        end
        for name, u in pairs(unitOf) do if u == unit then unitOf[name] = nil end end
    elseif event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
        if testMode or not panel:IsShown() or not unit then return end
        for i = 1, #rows do
            local b = rows[i]
            if b.entry and unitOf[b.entry.name] == unit then
                UpdateHealth(b, unit)
                return
            end
        end
    else
        -- Target, focus, mouseover or a flag carrier changed
        if panel:IsShown() and not testMode then
            ScanVisible()
            Refresh()
        end
    end
end)

-- /incenemy check: why the panel is or isn't showing
-- What the panel knows right now, as lines of text: whether it's on,
-- whether it thinks you're in a battleground, and what it read from the
-- scoreboard. /incenemy check prints it; the match log keeps it.
local function CheckLines()
    local out = {}
    local o = Opts()
    local count = 0
    for _ in pairs(roster) do count = count + 1 end
    out[#out + 1] = "Option on: " .. tostring(o and o.enemyPanel) .. "   In battleground: " .. tostring(IsInBattleground())
        .. "   In combat: " .. tostring(InCombatLockdown()) .. "   Test mode: " .. tostring(testMode)
    out[#out + 1] = "Panel showing: " .. tostring(panel:IsShown()) .. "   Wants to show: " .. tostring(wantShown)
        .. "   Waiting for combat to end: " .. tostring(layoutPending)
    local okRows, rows = pcall(GetNumBattlefieldScores)
    local rowText = (okRows and not Secret(rows)) and tostring(rows) or "SECRET"
    out[#out + 1] = "Scoreboard rows: " .. rowText .. "   Enemies in the list: " .. count
    local myTeam = addonNamespace.GetMyScoreboardTeam and addonNamespace.GetMyScoreboardTeam()
    out[#out + 1] = "My team from my scoreboard row: " .. tostring(myTeam) .. "   Team used: " .. tostring(MyFactionIndex())
        .. "   (0 Horde, 1 Alliance)"
    -- How the scoreboard splits by team, without listing names
    if okRows and type(rows) == "number" and not Secret(rows) and C_PvP and C_PvP.GetScoreInfo then
        local byTeam, unreadable = { [0] = 0, [1] = 0 }, 0
        for i = 1, rows do
            local ok, info = pcall(C_PvP.GetScoreInfo, i)
            local f = ok and info and info.faction
            if f == nil or Secret(f) then
                unreadable = unreadable + 1
            elseif byTeam[f] then
                byTeam[f] = byTeam[f] + 1
            end
        end
        out[#out + 1] = "Scoreboard by team: Horde " .. byTeam[0] .. ", Alliance " .. byTeam[1] .. ", unreadable " .. unreadable
    end
    return out
end

function EnemyPanel.Check()
    print("|cffff9900[Incoming-BG]|r Enemy Team check")
    for _, line in ipairs(CheckLines()) do print("  " .. line) end
end

-- ===== Match log =====
-- Every 20 seconds in a battleground, what the panel knows is saved, so
-- /incenemy log can show it after the match. The last match is kept.
local LOG_EVERY, LOG_KEEP = 20, 12
local logState = { last = 0 }

local function LogStore()
    local g = addonNamespace.DB and addonNamespace.DB.global
    if not g then return nil end
    g.enemyPanelLog = g.enemyPanelLog or { entries = {} }
    return g.enemyPanelLog
end

local function LogSnapshot(why)
    local store = LogStore()
    if not store then return end
    local zone = (GetRealZoneText and GetRealZoneText()) or "?"
    local okD, dur = pcall(function() return C_PvP and C_PvP.GetActiveMatchDuration and C_PvP.GetActiveMatchDuration() end)
    local entry = {
        when = date("%H:%M:%S"), zone = zone, why = why,
        match = (okD and type(dur) == "number" and not Secret(dur)) and math.floor(dur) or nil,
        lines = CheckLines(),
    }
    local list = store.entries
    list[#list + 1] = entry
    while #list > LOG_KEEP do table.remove(list, 1) end
end

local logWatch = CreateFrame("Frame")
logWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
logWatch:SetScript("OnEvent", function()
    if IsInBattleground() then
        -- A new match: start a fresh log
        local store = LogStore()
        if store then
            store.entries = {}
        end
        logState.last = GetTime()
        C_Timer.After(5, function() if IsInBattleground() then pcall(LogSnapshot, "entered") end end)
    end
end)
logWatch:SetScript("OnUpdate", function()
    if not IsInBattleground() then return end
    local now = GetTime()
    if now - logState.last < LOG_EVERY then return end
    logState.last = now
    pcall(LogSnapshot, "every 20s")
end)

-- The whole log as plain text
local function FullLogText()
    local store = LogStore()
    local out = {}
    local function add(line) out[#out + 1] = line end
    local list = store and store.entries or {}
    add("Incoming-BG Enemy Team log" .. ((list[1] and list[1].zone) and (", " .. tostring(list[1].zone)) or ""))
    add("Written " .. date("%Y-%m-%d %H:%M:%S"))
    add("")
    add("SNAPSHOTS")
    if #list == 0 then add("  none yet") end
    for _, e in ipairs(list) do
        add(e.when .. "  match " .. (e.match and (math.floor(e.match / 60) .. ":" .. string.format("%02d", e.match % 60)) or "?") .. "  (" .. tostring(e.why) .. ")")
        for _, line in ipairs(e.lines or {}) do add("    " .. line) end
    end
    return table.concat(out, "\n"), #out
end

function EnemyPanel.LogText() return FullLogText() end

function EnemyPanel.ShowLog()
    local text, lines = FullLogText()
    local CW = addonNamespace.CopyWindow
    if CW then
        CW.Show("Incoming-BG Enemy Team Log",
            "Also written to WTF\\Account\\(your account)\\SavedVariables\\IncCallout.lua when you /reload or log out.", text)
    end
    print("|cffff9900[Incoming-BG]|r Enemy Team log opened: " .. lines .. " lines. It's also saved to your SavedVariables file on /reload or log out.")
end

SLASH_INCENEMY1 = "/incenemy"
SlashCmdList["INCENEMY"] = function(msg)
    msg = string.lower(msg or ""):match("^%s*(.-)%s*$")
    if msg == "test" then
        EnemyPanel.Test()
    elseif msg == "check" then
        EnemyPanel.Check()
    elseif msg == "log" then
        EnemyPanel.ShowLog()
    else
        EnemyPanel.Toggle()
    end
end

end
