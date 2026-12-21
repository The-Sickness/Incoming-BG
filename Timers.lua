-- Incoming-BG: Timers.lua
-- Objective timers for the Tactical Grid, all in one line under the rows:
--   Rez wave        while you're dead: the game's own countdown to the next
--                   spirit healer wave. Alive: the next wave, kept going from
--                   the last one seen (yours, or several teammates coming
--                   back at once), plus how many teammates are waiting.
--   Flag respawn    after a capture, when the flag comes back
--   Assault stacks  Warsong Gulch and Twin Peaks: the carrier debuff stack
--                   count and the time until the next one
--   Siege Engine    Isle of Conquest: when the Workshop's siege engine is built
--   Carts           Deephaul Ravine: when the carts come back
-- Everything here is timing, map state and Blizzard's own score widgets.

local addonName, addonNamespace = ...
local T, TF = addonNamespace.T, addonNamespace.TF   -- translations
local S = addonNamespace.S

local BGMap = S.BGMap
local IsInBattleground = S.IsInBattleground
local IsSecretValue = S.IsSecretValue

local Timers = {}
addonNamespace.Timers = Timers

do

local REZ_PERIOD_DEFAULT = 30
-- Maps whose spirit healers run on a different cycle, by instance ID
local REZ_PERIOD_BY_MAP = {}
local REZ_KEEP_FOR = 300          -- stop predicting waves this long after the last one seen
local WAVE_MIN_PLAYERS = 2        -- teammates back within one second counts as a wave
local WAVE_WINDOW = 1.0

local SIEGE_BUILD_TIME = 181      -- Isle of Conquest: Workshop captured to siege engine ready
local CART_RESPAWN = 16           -- Deephaul Ravine: both carts gone to new carts
local IOC_ID, DEEPHAUL_ID = 628, 2656
local DEEPHAUL_CART_WIDGET = 5385
-- Isle of Conquest Workshop map icons: who holds it, and who is taking it
local WORKSHOP_OWNED = { [2345] = "Alliance", [2346] = "Horde" }
local WORKSHOP_TAKING = { [2347] = "Alliance", [2348] = "Horde" }

local function Opts() return addonNamespace.IncDB end

local function Num(v)
    if type(v) ~= "number" or IsSecretValue(v) then return nil end
    return v
end

local function InstanceID()
    local ok, _, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
    if ok and type(id) == "number" then return id end
    return nil
end

local function Clock(sec)
    sec = math.max(0, math.floor(sec + 0.5))
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

local function MyTeam()
    local f = UnitFactionGroup("player")
    if f == "Alliance" or f == "Horde" then return f end
    return nil
end

-- ========== Rez waves ==========
local rez = { anchor = nil, anchorSeen = 0, period = REZ_PERIOD_DEFAULT, dead = 0 }
local ghostWas = {}        -- unit token -> true while that teammate is a ghost
local backTimes = {}       -- when teammates came back, for spotting a wave

local function RezPeriod()
    local id = InstanceID()
    return (id and REZ_PERIOD_BY_MAP[id]) or REZ_PERIOD_DEFAULT
end

local function SetWave(at, now)
    rez.anchor = at
    rez.anchorSeen = now
    rez.period = RezPeriod()
end

local function SafeBool(fn, unit)
    local ok, v = pcall(fn, unit)
    if not ok or IsSecretValue(v) then return nil end
    return v and true or false
end

local function ScanTeam(now)
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    local dead, back = 0, 0
    if IsInRaid() then
        for i = 1, n do
            local u = "raid" .. i
            if not UnitIsUnit(u, "player") then
                local isDead = SafeBool(UnitIsDeadOrGhost, u)
                local isGhost = SafeBool(UnitIsGhost, u)
                if isDead then dead = dead + 1 end
                if ghostWas[u] and isDead == false then back = back + 1 end
                ghostWas[u] = isGhost or nil
            end
        end
    end
    rez.dead = dead
    if back > 0 then
        for _ = 1, back do backTimes[#backTimes + 1] = now end
    end
    -- Drop old entries, then see if enough came back together
    local keep = {}
    for _, t in ipairs(backTimes) do
        if now - t <= WAVE_WINDOW then keep[#keep + 1] = t end
    end
    backTimes = keep
    if #backTimes >= WAVE_MIN_PLAYERS then
        SetWave(now, now)
        wipe(backTimes)
    end
end

local function ReadOwnRez(now)
    if not UnitIsDeadOrGhost("player") or not GetAreaSpiritHealerTime then return nil end
    local ok, t = pcall(GetAreaSpiritHealerTime)
    t = ok and Num(t) or nil
    if t and t > 0 then
        SetWave(now + t, now)
        return t
    end
    return nil
end

-- Seconds until the next predicted wave, or nil
local function NextWave(now)
    if not rez.anchor or now - rez.anchorSeen > REZ_KEEP_FOR then return nil end
    local p = rez.period
    local left = (rez.anchor - now) % p
    -- A wave that just happened means the next one is a full cycle away
    if left < 0.5 then left = left + p end
    return left
end

-- ========== Isle of Conquest siege engine ==========
local siege = { readyAt = nil, team = nil, taking = nil }

local function TrackSiege(now)
    if InstanceID() ~= IOC_ID then
        siege.readyAt, siege.team, siege.taking = nil, nil, nil
        return
    end
    local mapID = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if not mapID or not (C_AreaPoiInfo and C_AreaPoiInfo.GetAreaPOIForMap) then return end
    local ok, pois = pcall(C_AreaPoiInfo.GetAreaPOIForMap, mapID)
    if not ok or type(pois) ~= "table" then return end
    local owner, taking
    for _, id in ipairs(pois) do
        if WORKSHOP_OWNED[id] then owner = WORKSHOP_OWNED[id] end
        if WORKSHOP_TAKING[id] then taking = WORKSHOP_TAKING[id] end
    end
    if taking then
        -- Being taken: any build in progress stops
        siege.readyAt, siege.team = nil, nil
    elseif owner and siege.taking then
        -- Just captured: the new owner starts building
        siege.readyAt, siege.team = now + SIEGE_BUILD_TIME, owner
    end
    siege.taking = taking
    if siege.readyAt and now > siege.readyAt + 5 then siege.readyAt, siege.team = nil, nil end
end

-- ========== Deephaul Ravine carts ==========
local carts = { count = nil, backAt = nil }

local function CartCount()
    local get = C_UIWidgetManager and C_UIWidgetManager.GetDoubleStateIconRowVisualizationInfo
    if not get then return nil end
    local ok, info = pcall(get, DEEPHAUL_CART_WIDGET)
    if not ok or type(info) ~= "table" or info.shownState ~= 1 then return nil end
    local n = 0
    for _, side in ipairs({ info.leftIcons or {}, info.rightIcons or {} }) do
        for _, icon in ipairs(side) do
            local st = Num(icon.iconState)
            if st and st > 0 then n = n + 1 end
        end
    end
    return n
end

local function TrackCarts(now)
    if InstanceID() ~= DEEPHAUL_ID then
        carts.count, carts.backAt = nil, nil
        return
    end
    local n = CartCount()
    if n == nil then return end
    if n == 0 and carts.count and carts.count > 0 then carts.backAt = now + CART_RESPAWN end
    if n > 0 then carts.backAt = nil end
    carts.count = n
    if carts.backAt and now > carts.backAt + 3 then carts.backAt = nil end
end

-- ========== Tug of war captures (Eye of the Storm towers) ==========
-- Those towers don't go "contested" on the map. Whoever stands in one fills
-- a capture bar, which the game shows to players inside. While you're in a
-- tower, that bar says who is gaining it and how far along they are, and
-- the grid row for the tower flashes in their color.
-- Which end of the bar is which team is learned the first time a tower
-- flips while you watch (saved for next time); until then the Alliance is
-- taken to be the high end, as in the game's own bar.
local bar = { samples = {}, base = nil, dir = 0, lastValue = nil }
local lastOwner = {}

local function CaptureBarInfo()
    local W = C_UIWidgetManager
    if not (W and W.GetAllWidgetsBySetID and W.GetCaptureBarWidgetVisualizationInfo) then return nil end
    local barType = Enum and Enum.UIWidgetVisualizationType and Enum.UIWidgetVisualizationType.CaptureBar or 1
    for _, getter in ipairs({ "GetTopCenterWidgetSetID", "GetBelowMinimapWidgetSetID", "GetPowerBarWidgetSetID" }) do
        local okS, setID = pcall(function() return W[getter] and W[getter]() end)
        if okS and setID then
            local okW, widgets = pcall(W.GetAllWidgetsBySetID, setID)
            if okW and type(widgets) == "table" then
                for _, w in ipairs(widgets) do
                    if w.widgetType == barType then
                        local okI, info = pcall(W.GetCaptureBarWidgetVisualizationInfo, w.widgetID)
                        if okI and type(info) == "table" and info.shownState == 1 then
                            local v, lo, hi = Num(info.barValue), Num(info.barMinValue), Num(info.barMaxValue)
                            if v and lo and hi and hi > lo then
                                -- The neutral band in the middle: the tower flips
                                -- when the bar leaves it on the gaining side
                                local size = Num(info.neutralZoneSize)
                                local center = Num(info.neutralZoneCenter)
                                if not size or size <= 0 or size >= (hi - lo) then size = (hi - lo) * 0.2 end
                                if not center or center <= lo or center >= hi then center = (lo + hi) / 2 end
                                return v, lo, hi, size, center
                            end
                        end
                    end
                end
            end
        end
    end
    return nil
end

-- The tower you're standing in: by subzone name, else the closest one
local function TowerHere(states)
    local sub = GetSubZoneText and GetSubZoneText() or ""
    if type(sub) == "string" and sub ~= "" and not IsSecretValue(sub) then
        local want = sub:lower()
        for _, st in ipairs(states) do
            if type(st.name) == "string" and (st.name:lower() == want or want:find(st.name:lower(), 1, true) or st.name:lower():find(want, 1, true)) then
                return st
            end
        end
    end
    local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local okP, pos = pcall(function() return mapID and C_Map.GetPlayerMapPosition(mapID, "player") end)
    if not (okP and pos and pos.GetXY) then return nil end
    local okXY, px, py = pcall(pos.GetXY, pos)
    if not okXY or not Num(px) or not Num(py) then return nil end
    local best, bestD
    for _, st in ipairs(states) do
        if st.x and st.y then
            local d = (st.x - px) ^ 2 + (st.y - py) ^ 2
            if not bestD or d < bestD then best, bestD = st, d end
        end
    end
    return (bestD and bestD < 0.08 ^ 2) and best or nil
end

local function HighTeam()
    local g = addonNamespace.DB and addonNamespace.DB.global
    return (g and g.captureBarHigh) or "Alliance"
end
local function Other(team) return (team == "Alliance") and "Horde" or "Alliance" end

-- Adds the capture in progress to the grid's list of bases
function Timers.CaptureBar(states)
    if type(states) ~= "table" then return end
    local now = GetTime()
    -- A tower changing hands right after we watched its bar move teaches
    -- which end of the bar is which team
    for _, st in ipairs(states) do
        if st.name and st.team and not st.assaulted then
            local was = lastOwner[st.name]
            if was and was ~= st.team and bar.lastBase == st.name and bar.lastDir ~= 0 and now - (bar.lastSeen or 0) < 8 then
                local g = addonNamespace.DB and addonNamespace.DB.global
                if g then g.captureBarHigh = (bar.lastDir > 0) and st.team or Other(st.team) end
            end
            lastOwner[st.name] = st.team
        end
    end

    local v, lo, hi, zoneSize, zoneCenter = CaptureBarInfo()
    if not v then
        wipe(bar.samples)
        return
    end
    local tower = TowerHere(states)
    if not tower then return end
    if bar.base ~= tower.name then
        wipe(bar.samples)
        bar.base = tower.name
    end
    local samples = bar.samples
    samples[#samples + 1] = { t = now, v = v }
    -- A short window: capture speed changes as players come and go
    while #samples > 1 and now - samples[1].t > 1.5 do table.remove(samples, 1) end
    local first = samples[1]
    local dv, dt = v - first.v, now - first.t
    local dir = 0
    if dt >= 0.5 and math.abs(dv) > (hi - lo) * 0.002 then dir = (dv > 0) and 1 or -1 end
    bar.lastBase, bar.lastSeen = tower.name, now
    if dir ~= 0 then bar.lastDir = dir end
    if dir == 0 then return end   -- held even, nobody gaining

    local high = HighTeam()
    local gaining = (dir > 0) and high or Other(high)
    -- The flip point is the far edge of the neutral band on the gaining side
    local target = (dir > 0) and (zoneCenter + zoneSize / 2) or (zoneCenter - zoneSize / 2)
    local remaining = (dir > 0) and (target - v) or (v - target)
    if remaining <= 0 then return end   -- already theirs; filling further changes nothing
    -- How far along: from the other team's edge of the band to the flip point
    local start = (dir > 0) and (zoneCenter - zoneSize / 2) or (zoneCenter + zoneSize / 2)
    local span = math.abs(target - start)
    local pct = (span > 0) and math.max(0, math.min(1, 1 - remaining / span)) or 0
    local rate = math.abs(dv) / dt
    local eta = (rate > 0) and (remaining / rate) or nil
    tower.assaulted = true
    tower.team = gaining
    tower.percent = math.floor(pct * 100 + 0.5)
    tower.secondsLeft = (eta and eta < 300) and eta or nil
    tower.tugOfWar = true
end

-- ========== Tick ==========
local lastTick = 0
function Timers.Tick()
    local now = GetTime()
    if now - lastTick < 0.25 then return end
    lastTick = now
    if not IsInBattleground() then return end
    pcall(ScanTeam, now)
    pcall(ReadOwnRez, now)
    pcall(TrackSiege, now)
    pcall(TrackCarts, now)
end

-- ========== The line ==========
local C_REZ_DEAD = "|cffff5555"
local C_REZ      = "|cff88ccff"
local C_FLAG     = "|cffffffff"
local C_ASSAULT  = "|cffffaa33"
local C_BRUTAL   = "|cffff4433"
local C_GOOD     = "|cff33ff55"
local C_BAD      = "|cffff4444"
local C_DIM      = "|cffaaaaaa"

local function RezChip(now, parts)
    local o = Opts()
    if o and o.showRezTimer == false then return end
    local own = ReadOwnRez(now)
    if own then
        parts[#parts + 1] = C_REZ_DEAD .. TF("REZ IN %s", Clock(own)) .. "|r"
        return
    end
    local left = NextWave(now)
    if not left then return end
    local who = (rez.dead > 0) and (" " .. C_DIM .. "(" .. TF("%d dead", rez.dead) .. ")|r") or ""
    parts[#parts + 1] = C_REZ .. TF("Rez wave %s", Clock(left)) .. "|r" .. who
end

local function FlagChips(parts)
    local ft = BGMap.FlagTimers and BGMap.FlagTimers() or {}
    if ft.respawn then
        if ft.respawn.left and ft.respawn.left > 0 then
            parts[#parts + 1] = C_FLAG .. TF("Flag back %s", Clock(ft.respawn.left)) .. "|r"
        elseif ft.respawn.left and ft.respawn.left > -10 then
            parts[#parts + 1] = C_FLAG .. TF("Flag back %s", T("any moment")) .. "|r"
        end
    end
    local a = ft.assault
    if a then
        local stackText
        if not a.known then
            stackText = T("Assault")
        elseif a.stacks == 0 then
            stackText = T("Focused Assault")
        else
            stackText = (a.brutal and T("Brutal Assault") or T("Focused Assault")) .. " " .. a.stacks
        end
        local color = (a.brutal or (a.nextBrutal and a.known)) and C_BRUTAL or C_ASSAULT
        local nextText = ""
        if a.nextIn then
            nextText = (a.stacks == 0 and a.known) and (" " .. TF("in %s", Clock(a.nextIn))) or ("  " .. TF("+1 in %s", Clock(a.nextIn)))
        else
            nextText = " " .. T("(max)")
        end
        parts[#parts + 1] = color .. stackText .. "|r" .. C_DIM .. nextText .. "|r"
    end
end

local function SiegeChip(now, parts)
    if not siege.readyAt then return end
    local left = siege.readyAt - now
    local mine = MyTeam()
    local ours = mine and siege.team == mine
    local label = ours and (C_GOOD .. T("Our Siege Engine") .. " ") or (C_BAD .. T("Enemy Siege Engine") .. " ")
    parts[#parts + 1] = label .. ((left > 0) and Clock(left) or T("ready")) .. "|r"
end

local function CartChip(now, parts)
    if not carts.backAt then return end
    local left = carts.backAt - now
    parts[#parts + 1] = C_FLAG .. TF("Carts back %s", (left > 0) and Clock(left) or T("any moment")) .. "|r"
end

-- What Preview shows, so the line can be seen outside a match
local function PreviewLine(now)
    local cycle = now % 30
    return C_REZ .. TF("Rez wave %s", Clock(30 - cycle)) .. "|r " .. C_DIM .. "(" .. TF("%d dead", 3) .. ")|r"
        .. "     " .. C_ASSAULT .. T("Focused Assault") .. " 2|r" .. C_DIM .. "  " .. TF("+1 in %s", Clock(30 - cycle)) .. "|r"
        .. "     " .. C_BAD .. T("Enemy Siege Engine") .. " " .. Clock(140 - cycle) .. "|r"
end

-- The text for the grid's timer line, or "" when nothing is running
function Timers.Line(preview)
    local o = Opts()
    if o and o.gridTimers == false then return "" end
    local now = GetTime()
    if preview then return PreviewLine(now) end
    if not IsInBattleground() then return "" end
    local parts = {}
    RezChip(now, parts)
    FlagChips(parts)
    SiegeChip(now, parts)
    CartChip(now, parts)
    return table.concat(parts, "     ")
end

function Timers.Reset()
    rez.anchor, rez.anchorSeen, rez.dead = nil, 0, 0
    wipe(ghostWas)
    wipe(backTimes)
    siege.readyAt, siege.team, siege.taking = nil, nil, nil
    carts.count, carts.backAt = nil, nil
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" then
        Timers.Reset()
    else
        -- Unit tokens can shift when the roster changes
        wipe(ghostWas)
    end
end)

end
