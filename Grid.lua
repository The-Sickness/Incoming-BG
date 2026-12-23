-- Incoming BG: Tactical Grid
-- Split out of IncCallout.lua. Shares that file's pieces through addonNamespace.Core.
local addonName, addonNamespace = ...
local T, TF = addonNamespace.T, addonNamespace.TF -- translations
local Core = addonNamespace.Core
local AttachLabel = Core.AttachLabel
local ChatMacro = Core.ChatMacro
local GetMessage = Core.GetMessage
local IncCallout = Core.IncCallout
local IsInBattleground = Core.IsInBattleground
local StyleButton = Core.StyleButton
local TipsOff = Core.TipsOff
local locationArea = Core.locationArea
local locationButtons = Core.locationButtons
local messageButtons = Core.messageButtons
local BGMap = Core.BGMap
local CHAT_TAG = Core.CHAT_TAG
local CreateWinCallButton = Core.CreateWinCallButton
local GetInstanceChatCmd = Core.GetInstanceChatCmd
local LSM = Core.LSM
local MAX_CHAT_BYTES = Core.MAX_CHAT_BYTES
local MyTeamName = Core.MyTeamName
local Utf8Truncate = Core.Utf8Truncate
local borderOptions = Core.borderOptions
local buttonTexts = Core.buttonTexts
local buttons = Core.buttons
local carrierText = Core.carrierText
local colorOptions = Core.colorOptions
local BaseGrid = Core.BaseGrid
local BasePicker = Core.BasePicker
local function RebuildMacros(...) return addonNamespace.S.RebuildMacros(...) end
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
        -- Cart and orb maps: the spots are tracks, depots and orbs, not
        -- bases, so no counts and no capture timers
        objective = {
            { label = "INC",  width = 44, msg = "gridFlagInc", color = "inc", from = true },
            { label = "HELP", width = 50, msg = "gridHelp",    color = "help", split = true, def = true },
            { label = "SAFE", width = 48, msg = "gridSafe",    color = "safe", def = true },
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
        objective = {
            { label = "ROGUE",   width = 56, msg = "gridRogue",   color = "stealth" },
            { label = "STEALTH", width = 66, msg = "gridStealth", color = "stealth" },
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
        pushCarts  = { label = "PUSH CARTS", text = "Push the carts!" },
        stopCarts  = { label = "STOP CARTS", text = "Stop their carts!" },
        killOrbs   = { label = "KILL ORBS",  text = "Kill their orb carriers!" },
        guardOrbs  = { label = "GUARD ORBS", text = "Protect our orb carriers!" },
        center     = { label = "CENTER",     text = "Take the orbs to the center!" },
        getCrystal = { label = "GET CRYSTAL", text = "Get the crystal!" },
        killCrystal = { label = "KILL CARRIER", text = "Kill the crystal carrier!" },
        nextNode   = { label = "NEXT NODE",  text = "Go to the next azerite node!" },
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
    -- Silvershard Mines: carts leave the middle and roll to one of three
    -- depots
    LAYOUTS["Silvershard Mines"] = {
        kind = "objective",
        rows = {
            { name = "Mid",                label = "MID",       short = "MID" },
            { name = "Lava Depot",         label = "LAVA",      short = "LAVA" },
            { name = "Waterfall Depot",    label = "WATERFALL", short = "WATER" },
            { name = "Diamond Mine Depot", label = "DIAMOND",   short = "DIAMOND" },
        },
        bottom = { "pushCarts", "stopCarts", "regroup" },
    }
    -- Temple of Kotmogu: four orbs in the corners, worth more in the center
    LAYOUTS["Temple of Kotmogu"] = {
        kind = "objective",
        rows = {
            { name = "Blue Orb",   label = "BLUE",   short = "BLUE" },
            { name = "Purple Orb", label = "PURPLE", short = "PURPLE" },
            { name = "Green Orb",  label = "GREEN",  short = "GREEN" },
            { name = "Orange Orb", label = "ORANGE", short = "ORANGE" },
            { name = "Center",     label = "CENTER", short = "CENTER" },
        },
        bottom = { "killOrbs", "guardOrbs", "center", "regroup" },
    }
    -- Maps whose spots come from the live map, with their own map wide calls
    LAYOUTS["Deephaul Ravine"] = {
        kind = "objective", live = true,
        bottom = { "pushCarts", "stopCarts", "getCrystal", "killCrystal" },
    }
    LAYOUTS["Seething Shore"] = {
        kind = "base", live = true,
        bottom = { "nextNode", "regroup" },
    }
    LAYOUTS["Deepwind Gorge"] = {
        kind = "base", live = true,
        bottom = { "regroup" },
    }

    -- Each layout knows its own map name (folded sections are saved by it)
    for key, layout in pairs(LAYOUTS) do layout.key = key end
    -- Other versions of the same map share its layout
    LAYOUTS["Arathi Blizzard"] = LAYOUTS["Arathi Basin"]
    -- Every battleground name and base name the grid knows, for the English
    -- place name lookup above
    do
        local list, seen = {}, {}
        local function Put(n) if type(n) == "string" and n ~= "" and not seen[n] then seen[n] = true list[#list + 1] = n end end
        for zone, layout in pairs(LAYOUTS) do
            Put(zone)
            for _, row in ipairs(layout.rows or {}) do Put(row.name) end
        end
        for zone, names in pairs(BasePicker.Fallback or {}) do
            Put(zone)
            for _, n in ipairs(names) do Put(n) end
        end
        for _, n in ipairs({ "Warsong Gulch", "Silvershard Mines", "Temple of Kotmogu", "Deepwind Gorge",
            "Seething Shore", "Deephaul Ravine", "Ashran", "Strand of the Ancients" }) do Put(n) end
        addonNamespace.S.PlaceNames = list
    end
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
        "Warsong Gulch", "Twin Peaks", "Alterac Valley", "Silvershard Mines", "Temple of Kotmogu",
    }

    -- Short names for live map points on maps without a written layout
    -- Never cut a UTF-8 character in half when abbreviating localized rows.
    local function ShortName(base)
        local chars, count = {}, 0
        for word in base:gmatch("%S+") do
            local lw = word:lower()
            if lw ~= "the" and lw ~= "of" then
                count = count + 1
                chars[count] = word:match("^.[\128-\191]*")
            end
        end
        if count >= 2 then return table.concat(chars):upper() end
        local i = 0
        for ch in base:gmatch(".[\128-\191]*") do
            i = i + 1
            chars[i] = ch
            if i == 5 then break end
        end
        return table.concat(chars):upper()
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
        if not addonNamespace.IncDB then return end
        local point, _, _, x, y = grid:GetPoint(1)
        addonNamespace.IncDB.gridPos = { point = point, x = x, y = y }
    end
    grid:SetScript("OnDragStart", function(self)
        if InCombatLockdown() or (addonNamespace.IncDB and addonNamespace.IncDB.gridLocked) then return end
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
            print(CHAT_TAG .. T("The grid can't change size in combat. Try again when combat ends."))
            return
        end
        if not addonNamespace.IncDB then return end
        addonNamespace.IncDB.gridMore = not addonNamespace.IncDB.gridMore
        if RebuildMacros then RebuildMacros() end
    end)
    ToolTip(moreButton,
        function() return (addonNamespace.IncDB and addonNamespace.IncDB.gridMore) and T("Less") or T("More") end,
        function()
            if addonNamespace.IncDB and addonNamespace.IncDB.gridMore then return T("Hide the extra calls on each row.") end
            return T("Add Rogue and Stealth to every row, plus Def and Leaving on base maps, and EFC and FC on Eye of the Storm and Darkspear Islands.")
        end)

    -- REPEAT: a secure button the grid's calls copy their message onto
    local repeatButton = CreateFrame("Button", "IncCalloutGridRepeat", grid, "SecureActionButtonTemplate,BackdropTemplate")
    repeatButton:SetSize(58, 18)
    ToolLook(repeatButton, "REPEAT")
    repeatButton:SetAttribute("type", "macro")
    repeatButton:SetAttribute("macrotext", "")
    repeatButton:RegisterForClicks("AnyUp", "AnyDown")
    ToolTip(repeatButton, T("Repeat"), T("Sends your last grid call again."))

    local function ScaleBy(step)
        if InCombatLockdown() then
            print(CHAT_TAG .. T("The grid can't change size in combat. Try again when combat ends."))
            return
        end
        if not addonNamespace.IncDB then return end
        local v = math.floor(((addonNamespace.IncDB.gridScale or 1) + step) * 10 + 0.5) / 10
        if v < 0.6 then v = 0.6 elseif v > 1.5 then v = 1.5 end
        addonNamespace.IncDB.gridScale = v
        grid:SetScale(v)
    end
    local minusButton = CreateFrame("Button", nil, grid, "BackdropTemplate")
    minusButton:SetSize(18, 18)
    ToolLook(minusButton, "-")
    minusButton:SetScript("OnClick", function() ScaleBy(-0.1) end)
    ToolTip(minusButton, T("Smaller"), T("Makes the grid smaller."))
    local plusButton = CreateFrame("Button", nil, grid, "BackdropTemplate")
    plusButton:SetSize(18, 18)
    ToolLook(plusButton, "+")
    plusButton:SetScript("OnClick", function() ScaleBy(0.1) end)
    ToolTip(plusButton, T("Bigger"), T("Makes the grid bigger."))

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
    ToolTip(defButton, T("Defenders"),
        T("How many of you are defending. Added to Help, Safe and Def calls, like \"Blacksmith is safe (2 defending)\". Left click for more, right click for fewer."))
    defButton.labels = { [0] = "-", "1", "2", "3", "4", "5+" }
    for i = 1, 5 do
        defButton:SetAttribute("sel-suffix-" .. i, " (" .. defButton.labels[i] .. " defending)")
    end
    defButton:SetAttribute("sel-count", 5)

    local fromButton = NewSelector("FROM:", 118)
    ToolTip(fromButton, T("Coming From"),
        T("Where the enemies are coming from. Added to incoming calls, like \"3 incoming at Blacksmith (from Lumber Mill)\". Left click for the next spot, right click to go back. Set it to - to leave it off."))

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
    local MSG_IDLE = "|cff999999" .. T("Click a callout to send it. It shows here.") .. "|r"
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
    -- A manual override lasts only for this match. Never edit windowStyle.
    local closedThisMatch, openedThisMatch, restoreMain = false, false, false
    local retryID = 0
    local function CloseLiveGrid()
        openedThisMatch, closedThisMatch = false, true
        retryID = retryID + 1
        local db = addonNamespace.IncDB
        if db and db.windowStyle == "grid" and IsInBattleground() then
            if InCombatLockdown() then restoreMain = true else IncCallout:Show() end
        end
    end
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
            CloseLiveGrid()
        end
    end)
    close:SetScript("OnEnter", function(self)
        if TipsOff() then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(T("Close the Tactical Grid"), 1, 1, 1)
        GameTooltip:AddLine(T("It comes back next match. Turn it off under Tactical Grid in the options."), 0.8, 0.8, 0.8, true)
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
        if addonNamespace.IncDB and addonNamespace.IncDB.showButtonTooltips == false then return end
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
            SetMsg((preview and ("|cffffd100" .. T("Preview:") .. "|r ") or ("|cff00ff00" .. T("Sent:") .. "|r ")) .. lastSent)
        end
        if addonNamespace.IncDB and addonNamespace.IncDB.randomMessages and not preview then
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
            SetMsg((preview and ("|cffffd100" .. T("Preview again:") .. "|r ") or ("|cff00ff00" .. T("Sent again:") .. "|r ")) .. lastSent)
        else
            SetMsg("|cff999999" .. T("Nothing to repeat yet.") .. "|r")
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
                print(CHAT_TAG .. T("Sections can't fold or open in combat. Try again when combat ends."))
                return
            end
            if not addonNamespace.IncDB or not self.mapKey then return end
            addonNamespace.IncDB.gridCollapsed = addonNamespace.IncDB.gridCollapsed or {}
            local m = addonNamespace.IncDB.gridCollapsed[self.mapKey] or {}
            addonNamespace.IncDB.gridCollapsed[self.mapKey] = m
            m[self.section] = not m[self.section] or nil
            if RebuildMacros then RebuildMacros() end
        end)
        hb:SetScript("OnEnter", function(self)
            if TipsOff() then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.section or "", 1, 1, 1)
            GameTooltip:AddLine(T("Click to fold this section up or open it again."), 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        hb:SetScript("OnLeave", GameTooltip_Hide)
        hb:Hide()
        sectionButtons[i] = hb
    end

    local function Place()
        grid:ClearAllPoints()
        local pos = addonNamespace.IncDB and addonNamespace.IncDB.gridPos
        if pos and pos.point then
            grid:SetPoint(pos.point, UIParent, pos.point, pos.x or 0, pos.y or 0)
        else
            grid:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
        end
    end

    local function ApplyLook()
        if addonNamespace.IncDB and addonNamespace.IncDB.buttonsOnly then
            grid:SetBackdrop({ bgFile = "Interface/Tooltips/UI-Tooltip-Background" })
            grid:SetBackdropColor(0, 0, 0, 0.35)
            return
        end
        local option = borderOptions[(addonNamespace.IncDB and addonNamespace.IncDB.selectedBorderIndex) or 1] or borderOptions[1]
        grid:SetBackdrop({
            bgFile   = "Interface/Tooltips/UI-Tooltip-Background",
            edgeFile = option.file,
            tile     = false, tileSize = 16, edgeSize = 8,
            insets   = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        local color = (colorOptions[(addonNamespace.IncDB and addonNamespace.IncDB.selectedColorIndex) or 1] or colorOptions[1]).color
        grid:SetBackdropColor(unpack(color))
    end

    local function ColorButton(b, colorKey)
        local c
        if addonNamespace.IncDB and addonNamespace.IncDB.gridTypeColors == false then
            local bc = addonNamespace.IncDB.buttonColor or { r = 1, g = 0, b = 0, a = 1 }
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
        local zone = addonNamespace.S.EnglishZone() or ""
        local written = LAYOUTS[zone]
        if written and not written.live then return written end
        local names = BasePicker.Names()
        if #names == 0 or #names > FALLBACK_MAX then return nil end
        local rowsOut = {}
        for i = 1, #names do rowsOut[i] = { name = names[i], short = ShortName(names[i]) } end
        -- Live maps keep their own kind and map wide calls
        if written then
            return { kind = written.kind, rows = rowsOut, bottom = written.bottom, key = written.key }
        end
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
        local short = addonNamespace.IncDB and addonNamespace.IncDB.gridShortCalls
        SetFromChoices(layout, short)
        local toolW = LayoutToolbar(layout.kind ~= "flag" and layout.kind ~= "objective")
        local collapsed = (addonNamespace.IncDB and addonNamespace.IncDB.gridCollapsed and addonNamespace.IncDB.gridCollapsed[layout.key]) or {}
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
        local more = (addonNamespace.IncDB and addonNamespace.IncDB.gridMore) and (MORE_CALLS[layout.moreKind or layout.kind] or MORE_CALLS.base) or {}
        local inlineMore = layout.kind ~= "base"
        if inlineMore then
            for _, call in ipairs(more) do rowW = rowW + SPLIT + call.width end
        end
        -- Base maps and Alterac Valley show capture countdowns on each row
        local showCaptures = layout.kind ~= "flag" and layout.kind ~= "objective"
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
                row.matchKey = addonNamespace.S.BaseKey(spot.name)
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
        local timersOn = not (addonNamespace.IncDB and addonNamespace.IncDB.gridTimers == false)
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
        moreButton:SetText((addonNamespace.IncDB and addonNamespace.IncDB.gridMore) and T("LESS") or T("MORE"))
        if addonNamespace.IncDB and addonNamespace.IncDB.premadeMode then premadeTag:Show() else premadeTag:Hide() end
    end

    function BaseGrid.Refresh(cmd)
        if InCombatLockdown() or not addonNamespace.IncDB then return end
        local layout
        if IsInBattleground() then
            if preview then preview = nil; grid:Hide() end
            if restoreMain then restoreMain = false; IncCallout:Show() end
            if (addonNamespace.IncDB.windowStyle ~= "classic" or openedThisMatch) and not closedThisMatch then
                layout = CurrentLayout()
            end
        elseif preview then
            layout = LAYOUTS[preview]
        end
        if not layout then
            if grid:IsShown() and IsInBattleground() and addonNamespace.IncDB.windowStyle == "grid" then
                IncCallout:Show()
            end
            grid:Hide()
            return
        end
        retryID = retryID + 1
        local wasShown = grid:IsShown()
        grid.layout = layout
        Build(cmd or GetInstanceChatCmd(), layout)
        ApplyLook()
        grid:SetScale(addonNamespace.IncDB.gridScale or 1)
        if not wasShown then
            Place()
            SetMsg(MSG_IDLE)
        end
        grid:Show()
        if preview then
            winText:SetText("|cffffd100" .. preview .. "|r  " .. T("Preview"))
            subText:SetText("|cffaaaaaa" .. T("Nothing is sent. Drag to move, X to close.") .. "|r")
        end
        -- The grid takes over from the main window when it first appears
        if not wasShown and not preview and addonNamespace.IncDB.windowStyle == "grid" and IncCallout:IsShown() then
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
        openedThisMatch, closedThisMatch, restoreMain = false, false, false
        retryID = retryID + 1
        if InCombatLockdown() or not addonNamespace.IncDB then return false end
        if RebuildMacros then RebuildMacros() end
        local style = addonNamespace.IncDB.windowStyle
        if style == "grid" and grid:IsShown() and not preview and IncCallout:IsShown() then
            IncCallout:Hide()
        elseif style ~= "grid" and not IncCallout:IsShown() and IsInBattleground()
            and not (addonNamespace.IncDB.rememberClosed and addonNamespace.IncDB.userClosed) then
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
        if not addonNamespace.IncDB or (addonNamespace.IncDB.premadeMode or false) == on then return end
        if on then
            local saved = {}
            for _, key in ipairs(PREMADE_KEYS) do saved[key] = addonNamespace.IncDB[key] end
            addonNamespace.IncDB.premadeSaved = saved
            addonNamespace.IncDB.gridMore = true
            addonNamespace.IncDB.gridShortCalls = true
            for _, key in ipairs(PREMADE_KEYS) do
                if key:sub(-5) == "Index" then addonNamespace.IncDB[key] = 2 end
            end
        else
            local saved = addonNamespace.IncDB.premadeSaved or {}
            for _, key in ipairs(PREMADE_KEYS) do
                if saved[key] ~= nil then addonNamespace.IncDB[key] = saved[key] end
            end
            addonNamespace.IncDB.premadeSaved = nil
        end
        addonNamespace.IncDB.premadeMode = on
        if RebuildMacros then RebuildMacros() end
    end

    function BaseGrid.ResetPosition()
        if not InCombatLockdown() then Place() end
    end

    function BaseGrid.PreviewMaps() return PREVIEW_MAPS end

    -- Shows a map's grid outside a match so you can see and place it.
    -- Buttons send nothing; the bottom line shows what they would send.
    function BaseGrid.TogglePreview(mapName)
        if IsInBattleground() then
            print(CHAT_TAG .. T("Previews are only available outside battlegrounds."))
            return
        end
        if InCombatLockdown() then
            print(CHAT_TAG .. T("The Tactical Grid preview can't open in combat."))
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

    function BaseGrid.ActionName(header)
        if IsInBattleground() then
            if grid:IsShown() and not preview then return T("Close Grid") end
            return T("Open Grid")
        end
        if preview then return T("End Preview") end
        return header == true and T("Preview Grid") or T("Preview")
    end

    function BaseGrid.ActionTip()
        if IsInBattleground() then
            return T("Toggle the live grid for this battleground. Its buttons send real calls. Your saved window style stays the same.")
        end
        return T("Shows the grid for the map picked on the Tactical Grid page. Nothing is sent.")
    end

    -- Some maps publish their points after the loading screen. Retry only
    -- the requested opening. AREA_POIS_UPDATED can also complete it sooner.
    local function RetryOpen(id, remaining)
        C_Timer.After(1, function()
            if retryID ~= id or not IsInBattleground() or grid:IsShown() then return end
            if InCombatLockdown() then return end -- PLAYER_REGEN_ENABLED rebuilds
            RebuildMacros()
            if retryID ~= id or grid:IsShown() then return end
            if remaining > 1 then
                RetryOpen(id, remaining - 1)
            else
                openedThisMatch = false
                print(CHAT_TAG .. T("No grid is available for this map yet. Try again later."))
            end
        end)
    end

    function BaseGrid.ToggleFromSettings()
        local db = addonNamespace.IncDB
        if not db then return end
        if not IsInBattleground() then
            if preview then BaseGrid.TogglePreview() else BaseGrid.TogglePreview(db.gridPreviewMap) end
            return
        end
        if InCombatLockdown() then
            print(CHAT_TAG .. T("The window can't be shown or hidden during combat."))
            return
        end
        if grid:IsShown() and not preview then
            CloseLiveGrid()
            grid:Hide()
            return
        end
        preview = nil
        openedThisMatch, closedThisMatch, restoreMain = true, false, false
        retryID = retryID + 1
        RebuildMacros()
        if not grid:IsShown() then
            print(CHAT_TAG .. T("Waiting for battleground map data..."))
            RetryOpen(retryID, 5)
        end
    end

    -- /incgrid: prints what the grid has on this map
    function BaseGrid.Debug()
        print(CHAT_TAG .. "Tactical Grid: " .. (grid:IsShown() and "showing" or "hidden")
            .. ", window style: " .. tostring(addonNamespace.IncDB and addonNamespace.IncDB.windowStyle)
            .. ", in battleground: " .. tostring(IsInBattleground())
            .. ", map: " .. tostring(GetRealZoneText())
            .. (preview and (", previewing " .. preview) or ""))
        local zone = addonNamespace.S.EnglishZone() or ""
        if not preview then
            if LAYOUTS[zone] and not LAYOUTS[zone].live then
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
            states = (layout.kind ~= "flag" and layout.kind ~= "objective") and PreviewStates(layout, mine) or {}
        else
            states = (BGMap.BaseStates and BGMap.BaseStates()) or {}
        end
        for _, state in ipairs(states) do
            state.matchKey = addonNamespace.S.BaseKey(state.name)
        end
        if not preview then
            local timers = addonNamespace.Timers
            if timers and timers.CaptureBar then pcall(timers.CaptureBar, states) end
        end
        local now = GetTime()
        local alertText, alertLeft, flipAlertT
        for r = 1, MAX_ROWS do
            local row = rows[r]
            local st
            if row.spot and row.showCaptures and not row.spot.noCapture then
                st = addonNamespace.S.MatchBase(states, row.matchKey)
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
                            alertText = TF("%s taking %s", T(st.team), name) .. "  " .. shown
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
                            alertText = TF("%s took %s", T(st.team), name)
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
            retryID = retryID + 1
            if not InCombatLockdown() then grid:Hide() end
            return
        end
        closedThisMatch, openedThisMatch, restoreMain = false, false, false
        retryID = retryID + 1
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
