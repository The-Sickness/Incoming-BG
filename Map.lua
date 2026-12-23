-- Incoming-BG: Map.lua
-- Battleground map window: map art, team dots, bases, flags, objectives, team calls, markers and base alerts.

local addonName, addonNamespace = ...
local UnitName = addonNamespace.S.UnitName
local T, TF = addonNamespace.T, addonNamespace.TF   -- translations
local S = addonNamespace.S

local BGMap = S.BGMap
local CHAT_TAG = S.CHAT_TAG
local GetRezSeconds = S.GetRezSeconds
local IsInBattleground = S.IsInBattleground
local LocalAlert = S.LocalAlert
local borderOptions = S.borderOptions
local colorOptions = S.colorOptions
local healerNameCache = S.healerNameCache
local timerScoreText = S.timerScoreText

-- ============================================================
-- Battleground map
-- A small window with the real battleground map art and your team drawn on it.
-- The art comes from C_Map.GetMapArtLayerTextures, the same tiles the game uses
-- for its own battleground map. The team dots are drawn by the game itself
-- through a UnitPositionFrame (the widget behind the group pins on the world
-- map). The addon only hands over unit tokens and colors and never reads a
-- position, so nothing secret is touched. The window holds no secure buttons,
-- so it can be shown, hidden and moved freely, even in combat.
--
-- Team calls: every call made with Incoming-BG lights up the base on the map,
-- for you right away and for teammates with Incoming-BG through an invisible
-- addon message. Calls typed by hand in battleground chat ("3 lh", "inc bs",
-- "mt clear") light up too. Left click the map to drop an "enemies here"
-- marker that teammates with Incoming-BG also see.
-- ============================================================

-- BGMap is declared at the top of the file so earlier code can call into it.
-- Runs in its own function so its locals do not count toward the file's 200 local limit
;(function()
    local DISC      = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
    local ARROW     = "Interface\\Minimap\\MinimapArrow"
    local POI_SHEET = "Interface\\Minimap\\POIIcons"
    local MARK_ICON = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_7"
    local PREFIX    = "IncBG"
    local HEADER_H, PAD = 22, 6
    local DOT, PLAYER_DOT, HEALER_RING, CALLER_RING = 9, 12, 15, 19
    local MIN_WIDTH, MAX_WIDTH = 200, 600
    local CALL_SECONDS, CLEAR_SECONDS, MARK_SECONDS = 10, 6, 15
    local DEDUPE_SECONDS = 5
    local MAX_MARKS = 10
    local MARK_COOLDOWN = 1

    local currentMapID = nil
    local artW, artH   = nil, nil
    local manualShow   = false   -- opened with /incmap outside a battleground
    local closedThisBG = false   -- closed with the X, stays closed until the next zone in
    local hovering     = false
    -- Map preview (/incmap preview): pretend Arathi Basin match, nothing sent
    local previewMap   = { on = false, start = 0 }

    -- What each call looks like on the map
    local KINDS = {
        ["1"]  = { text = "1",     desc = T("1 incoming"),    r = 1,   g = 0.2, b = 0.2 },
        ["2"]  = { text = "2",     desc = TF("%d incoming", 2),    r = 1,   g = 0.2, b = 0.2 },
        ["3"]  = { text = "3",     desc = TF("%d incoming", 3),    r = 1,   g = 0.2, b = 0.2 },
        ["4"]  = { text = "4",     desc = TF("%d incoming", 4),    r = 1,   g = 0.2, b = 0.2 },
        ["5"]  = { text = "5",     desc = TF("%d incoming", 5),    r = 1,   g = 0.2, b = 0.2 },
        ["6"]  = { text = "6",     desc = TF("%d incoming", 6),    r = 1,   g = 0.2, b = 0.2 },
        ["7"]  = { text = "7",     desc = TF("%d incoming", 7),    r = 1,   g = 0.2, b = 0.2 },
        ["8+"] = { text = "8+",    desc = T("8 or more incoming"), r = 1, g = 0.2, b = 0.2 },
        ZERG   = { text = "ZERG",  desc = T("Zerg incoming"), r = 1,   g = 0.1, b = 0.1 },
        INC    = { text = "INC",   desc = T("Incoming"),      r = 1,   g = 0.2, b = 0.2 },
        MORE   = { text = "HELP",  desc = T("Needs help"),    r = 1,   g = 0.6, b = 0.1 },
        HEALS  = { text = "HEALS", desc = T("Needs heals"),   r = 1,   g = 0.9, b = 0.2 },
        CLEAR  = { text = "CLEAR", desc = T("All clear"),     r = 0.2, g = 1,   b = 0.3 },
    }

    -- Which call each main window button makes
    local KIND_BY_BUTTON = {
        IncCalloutBtn1        = "1",
        IncCalloutBtn2        = "2",
        IncCalloutBtn3        = "3",
        IncCalloutBtn4        = "4",
        IncCalloutBtnZerg     = "ZERG",
        IncCalloutBtnInc      = "INC",
        IncCalloutBtnSendMore = "MORE",
        IncCalloutBtnAllClear = "CLEAR",
        IncCalloutBtnHeals    = "HEALS",
    }

    -- Shorthand players type for common bases, keyed by the English base name.
    -- Only used for bases that exist on the current map.
    local SHORTHAND = {
        ["stables"]          = { "st", "stab", "stable" },
        ["gold mine"]        = { "gm", "mine", "gold" },
        ["blacksmith"]       = { "bs", "smith", "bsm" },
        ["lumber mill"]      = { "lm", "lumber", "mill" },
        ["farm"]             = { "fm", "farms" },
        ["lighthouse"]       = { "lh", "light" },
        ["waterworks"]       = { "ww", "water" },
        ["mines"]            = { "mine", "mines" },
        ["mage tower"]       = { "mt", "mage" },
        ["draenei ruins"]    = { "dr", "draenei" },
        ["blood elf tower"]  = { "bet", "belf" },
        ["fel reaver ruins"] = { "fr", "frr", "fel", "reaver" },
        ["the docks"]        = { "docks", "dock" },
        ["docks"]            = { "dock" },
        ["hangar"]           = { "hanger" },
        ["workshop"]         = { "ws", "shop" },
        ["refinery"]         = { "ref", "oil" },
    }

    -- ========== Window ==========

    local frame = CreateFrame("Frame", "IncCalloutBGMap", UIParent, "BackdropTemplate")
    frame:SetSize(332, 260)
    frame:SetPoint("CENTER", UIParent, "CENTER", 300, 0)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:Hide()

    -- Header: team color accent, map name, match clock, close button, divider
    local accent = frame:CreateTexture(nil, "ARTWORK")
    accent:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + 1, -6)
    accent:SetSize(3, HEADER_H - 11)
    accent:SetColorTexture(1, 0.82, 0, 1)

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)

    local clock = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    clock:SetPoint("RIGHT", close, "LEFT", 0, 0)
    clock:SetTextColor(0.75, 0.75, 0.75, 1)
    clock:SetText("")

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", accent, "RIGHT", 6, 0)
    title:SetPoint("RIGHT", clock, "LEFT", -6, 0)
    title:SetJustifyH("LEFT")
    title:SetTextColor(1, 1, 1, 1)
    title:SetText(T("Battleground Map"))

    local divider = frame:CreateTexture(nil, "ARTWORK")
    divider:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -(HEADER_H - 2))
    divider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -(HEADER_H - 2))
    divider:SetHeight(1)
    divider:SetColorTexture(1, 1, 1, 0.15)
    close:SetScript("OnClick", function()
        closedThisBG = true
        manualShow = false
        frame:Hide()
        print(CHAT_TAG .. T("Map closed for this match. Type /incmap to bring it back."))
    end)

    -- Map art area. Tiles hang past the art edges, so the canvas clips them.
    local canvas = CreateFrame("Frame", nil, frame)
    canvas:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -HEADER_H)

    -- Win timer strip between the header and the map. Shows the same
    -- prediction as the main window ("Horde wins in ~4:32"), so the map can
    -- be used on its own with the main window closed.
    local WIN_H = 16
    local winShown = false
    local winText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    winText:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -(HEADER_H + 1))
    winText:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -(HEADER_H + 1))
    winText:SetHeight(WIN_H - 2)
    winText:SetJustifyH("CENTER")
    winText:SetText("")
    canvas:SetSize(320, 232)
    canvas:SetClipsChildren(true)

    local noArt = canvas:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    noArt:SetPoint("CENTER")
    noArt:SetText(T("No map for this area"))
    noArt:Hide()

    -- Tiles live in their own child frame so the canvas clip trims them
    local artFrame = CreateFrame("Frame", nil, canvas)
    artFrame:SetAllPoints(canvas)
    artFrame:SetFrameLevel(canvas:GetFrameLevel() + 1)
    local tiles = {}

    -- Finish on top of the art: a light darkening so markers pop, and soft
    -- shaded edges so the map sits in the window instead of looking pasted on
    local artTint = artFrame:CreateTexture(nil, "OVERLAY", nil, 0)
    artTint:SetAllPoints(artFrame)
    artTint:SetColorTexture(0, 0, 0, 0.12)

    local edges = {}
    local function Edge(point, orientation, darkFirst)
        local t = artFrame:CreateTexture(nil, "OVERLAY", nil, 1)
        t:SetColorTexture(1, 1, 1, 1)
        t:SetPoint(point, artFrame, point)
        local dark, clear = 0.6, 0
        local ok = pcall(function()
            local a = CreateColor(0, 0, 0, darkFirst and dark or clear)
            local b = CreateColor(0, 0, 0, darkFirst and clear or dark)
            t:SetGradient(orientation, a, b)
        end)
        -- Without gradient support the texture would be a solid white bar, so drop it
        if not ok then t:SetColorTexture(0, 0, 0, 0) end
        t.orientation = orientation
        edges[#edges + 1] = t
        return t
    end
    -- VERTICAL runs bottom to top, HORIZONTAL runs left to right
    local edgeTop    = Edge("TOP",    "VERTICAL",   false)
    local edgeBottom = Edge("BOTTOM", "VERTICAL",   true)
    local edgeLeft   = Edge("LEFT",   "HORIZONTAL", true)
    local edgeRight  = Edge("RIGHT",  "HORIZONTAL", false)

    -- Thin frame line around the map, above everything except the mouse catcher
    local borderFrame = CreateFrame("Frame", nil, canvas)
    borderFrame:SetAllPoints(canvas)
    borderFrame:SetFrameLevel(canvas:GetFrameLevel() + 13)
    borderFrame:EnableMouse(false)
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
                            { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local outer = borderFrame:CreateTexture(nil, "OVERLAY", nil, 0)
        outer:SetColorTexture(0, 0, 0, 0.9)
        outer:SetPoint(side[1], canvas, side[1])
        outer:SetPoint(side[2], canvas, side[2])
        local inner = borderFrame:CreateTexture(nil, "OVERLAY", nil, 1)
        inner:SetColorTexture(1, 1, 1, 0.12)
        if side[1] == "TOPLEFT" and side[2] == "TOPRIGHT" then
            outer:SetHeight(1)
            inner:SetPoint("TOPLEFT", canvas, "TOPLEFT", 1, -1) inner:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -1, -1) inner:SetHeight(1)
        elseif side[1] == "BOTTOMLEFT" then
            outer:SetHeight(1)
            inner:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", 1, 1) inner:SetPoint("BOTTOMRIGHT", canvas, "BOTTOMRIGHT", -1, 1) inner:SetHeight(1)
        elseif side[2] == "BOTTOMLEFT" then
            outer:SetWidth(1)
            inner:SetPoint("TOPLEFT", canvas, "TOPLEFT", 1, -1) inner:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", 1, 1) inner:SetWidth(1)
        else
            outer:SetWidth(1)
            inner:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -1, -1) inner:SetPoint("BOTTOMRIGHT", canvas, "BOTTOMRIGHT", -1, 1) inner:SetWidth(1)
        end
    end

    -- Small font for base names
    local baseNameFont = CreateFont("IncCalloutMapBaseFont")
    baseNameFont:SetFont(STANDARD_TEXT_FONT, 9, "")
    baseNameFont:SetShadowColor(0, 0, 0, 1)
    baseNameFont:SetShadowOffset(1, -1)

    -- Base icons with capture timers, above the art and below the dots so
    -- teammates standing on a base stay visible
    local poiLayer = CreateFrame("Frame", nil, canvas)
    poiLayer:SetAllPoints(canvas)
    poiLayer:SetFrameLevel(canvas:GetFrameLevel() + 2)
    local poiFrames = {}

    -- Team call highlights on bases, between the base icons and the dots
    local callLayer = CreateFrame("Frame", nil, canvas)
    callLayer:SetAllPoints(canvas)
    callLayer:SetFrameLevel(canvas:GetFrameLevel() + 3)

    -- Team dots. Layers from bottom to top: caller ring, healer ring, shadow,
    -- class dot, player arrow.
    local dotLayers = {}
    local dotsAvailable = true
    for i, key in ipairs({ "caller", "healer", "shadow", "dots", "arrow" }) do
        local ok, f = pcall(CreateFrame, "UnitPositionFrame", nil, canvas)
        if not ok or not f or type(f.AddUnit) ~= "function" or type(f.ClearUnits) ~= "function"
            or type(f.FinalizeUnits) ~= "function" or type(f.SetUiMapID) ~= "function" then
            dotsAvailable = false
            break
        end
        f:SetAllPoints(canvas)
        f:SetFrameLevel(canvas:GetFrameLevel() + 4 + i)
        f:EnableMouse(false)
        dotLayers[key] = f
    end
    if not dotsAvailable then
        for _, f in pairs(dotLayers) do f:Hide() end
        dotLayers = {}
    end

    -- "Enemies here" markers sit on top of the dots
    -- Battleground flags (and so the flag carriers) sit above the dots
    local flagLayer = CreateFrame("Frame", nil, canvas)
    flagLayer:SetAllPoints(canvas)
    flagLayer:SetFrameLevel(canvas:GetFrameLevel() + 11)

    -- Carts and other moving objectives, just under the flags
    local objLayer = CreateFrame("Frame", nil, canvas)
    objLayer:SetAllPoints(canvas)
    objLayer:SetFrameLevel(canvas:GetFrameLevel() + 10)

    local markLayer = CreateFrame("Frame", nil, canvas)
    markLayer:SetAllPoints(canvas)
    markLayer:SetFrameLevel(canvas:GetFrameLevel() + 12)

    -- Mouse catcher for tooltips and click markers, on top of everything
    -- Marker button bar under the map (built further down, sized by Layout)
    local markBar
    local markButtons = {}
    local BAR_H, BAR_GAP = 22, 4

    -- The game only reports which dots are under the cursor for the
    -- UnitPositionFrame that actually has the mouse. So the mouse catcher is
    -- itself a UnitPositionFrame holding invisible copies of every teammate's
    -- dot, and it answers "who is under the cursor" for the tooltip.
    local hoverIsUnitFrame = false
    local hoverSignature = nil
    local hover
    if dotsAvailable then
        local ok, f = pcall(CreateFrame, "UnitPositionFrame", nil, canvas)
        if ok and f and type(f.AddUnit) == "function" and type(f.GetMouseOverUnits) == "function" then
            hover = f
            hoverIsUnitFrame = true
        end
    end
    if not hover then hover = CreateFrame("Frame", nil, canvas) end
    hover:SetAllPoints(canvas)
    hover:SetFrameLevel(canvas:GetFrameLevel() + 14)
    hover:EnableMouse(true)

    -- ========== Helpers ==========

    local function DB()
        return addonNamespace.IncDB and addonNamespace.IncDB.bgMap
    end

    local function IsSecret(v)
        return issecretvalue and issecretvalue(v) or false
    end

    local function GetMapID()
        if previewMap.on then return previewMap.id end
        if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
        local ok, id = pcall(C_Map.GetBestMapForUnit, "player")
        if not ok or type(id) ~= "number" or IsSecret(id) then return nil end
        return id
    end

    local function GroupUnits()
        local list = {}
        if IsInRaid() then
            for i = 1, GetNumGroupMembers() do list[#list + 1] = "raid" .. i end
        else
            list[1] = "player"
            for i = 1, 4 do list[#list + 1] = "party" .. i end
        end
        return list
    end

    local function IsHealer(unit)
        local ok, result = pcall(function() return UnitGroupRolesAssigned(unit) == "HEALER" end)
        if ok then return result and true or false end
        local okName, name = pcall(S.GroupName, unit)
        if okName and type(name) == "string" and not IsSecret(name) then
            return healerNameCache[name] and true or false
        end
        return false
    end

    local function ClassRGB(unit)
        local ok, r, g, b = pcall(function()
            local _, class = UnitClass(unit)
            local c = class and RAID_CLASS_COLORS[class]
            if c then return c.r, c.g, c.b end
            return 1, 1, 1
        end)
        if ok then return r, g, b end
        return 1, 1, 1
    end

    local function FormatSeconds(s)
        s = math.floor(s + 0.5)
        return string.format("%d:%02d", math.floor(s / 60), s % 60)
    end

    -- Short name from "Name-Realm", or nil if it can't be read
    local function ShortName(name)
        if type(name) ~= "string" or IsSecret(name) then return nil end
        return (string.gsub(name, "%-.*$", ""))
    end

    local function MyName()
        local ok, name = pcall(UnitName, "player")
        if ok then return ShortName(name) end
        return nil
    end

    local function FindUnitByName(short)
        if not short then return nil end
        for _, unit in ipairs(GroupUnits()) do
            if UnitExists(unit) then
                local ok, name = pcall(UnitName, unit)
                if ok and ShortName(name) == short then return unit end
            end
        end
        return nil
    end

    -- A thin outlined circle drawn with line segments: a dark edge for
    -- contrast with a colored line on top. Crisper than a filled glow.
    local RING_SEGMENTS = 36
    local function MakeRing(parent, radius, thickness)
        local ring = CreateFrame("Frame", nil, parent)
        ring:SetPoint("CENTER", parent, "CENTER")
        ring:SetSize(radius * 2, radius * 2)
        ring:EnableMouse(false)
        ring.lines = {}
        for i = 1, RING_SEGMENTS do
            local a1 = (i - 1) / RING_SEGMENTS * math.pi * 2
            local a2 = (i + 0.15) / RING_SEGMENTS * math.pi * 2   -- slight overlap so joints stay closed
            local x1, y1 = math.cos(a1) * radius, math.sin(a1) * radius
            local x2, y2 = math.cos(a2) * radius, math.sin(a2) * radius
            local edge = ring:CreateLine(nil, "ARTWORK", nil, 0)
            edge:SetColorTexture(0, 0, 0, 0.55)
            edge:SetThickness(thickness + 1.5)
            edge:SetStartPoint("CENTER", ring, x1, y1)
            edge:SetEndPoint("CENTER", ring, x2, y2)
            local line = ring:CreateLine(nil, "ARTWORK", nil, 1)
            line:SetColorTexture(1, 1, 1, 1)
            line:SetThickness(thickness)
            line:SetStartPoint("CENTER", ring, x1, y1)
            line:SetEndPoint("CENTER", ring, x2, y2)
            ring.lines[i] = line
        end
        function ring:SetVertexColor(r, g, b, a)
            for _, line in ipairs(self.lines) do line:SetColorTexture(r, g, b, a or 1) end
        end
        return ring
    end

    local function Pulse(t, period)
        return 0.55 + 0.45 * math.cos(t * math.pi * 2 / (period or 1.2))
    end

    -- ========== Base index ==========
    -- Every base on the current map with its position, rebuilt at most once a
    -- second. Used by the base icons, the call highlights and the chat reader.

    local bases = {}        -- list of { name, lower, x, y, key, poiID, info }
    local aliases = {}      -- typed word -> base
    local indexMapID, indexTime = nil, 0

    local function BuildAliases()
        wipe(aliases)
        local claims = {}
        local function Claim(word, base)
            if not word or word == "" then return end
            claims[word] = claims[word] or {}
            claims[word][base] = true
        end
        for _, base in ipairs(bases) do
            for _, lower in ipairs({ base.lower, base.englower }) do
                local trimmed = string.gsub(lower, "^the%s+", "")
                Claim(lower, base)
                Claim(trimmed, base)
                local words, initials = {}, ""
                for word in string.gmatch(trimmed, "[%w']+") do
                    words[#words + 1] = word
                    initials = initials .. string.sub(word, 1, 1)
                    if #word >= 4 then Claim(word, base) end
                end
                if #words >= 2 then Claim(initials, base) end
                for _, short in ipairs(SHORTHAND[lower] or SHORTHAND[trimmed] or {}) do Claim(short, base) end
            end
        end
        -- A word that could mean two bases means neither
        for word, owners in pairs(claims) do
            local only, count = nil, 0
            for base in pairs(owners) do only = base; count = count + 1 end
            if count == 1 then aliases[word] = only end
        end
    end

    local function BuildIndex(force)
        local mapID = currentMapID or GetMapID()
        local now = GetTime()
        if not force and mapID == indexMapID and now - indexTime < 1 then return end
        indexMapID, indexTime = mapID, now
        wipe(bases)
        if previewMap.on and previewMap.Bases then
            previewMap.Bases(bases, now)
            BuildAliases()
            return
        end
        if not mapID or not (C_AreaPoiInfo and C_AreaPoiInfo.GetAreaPOIForMap and C_AreaPoiInfo.GetAreaPOIInfo) then
            BuildAliases()
            return
        end
        local ok, ids = pcall(C_AreaPoiInfo.GetAreaPOIForMap, mapID)
        if ok and type(ids) == "table" then
            for _, poiID in ipairs(ids) do
                local okInfo, info = pcall(C_AreaPoiInfo.GetAreaPOIInfo, mapID, poiID)
                if okInfo and type(info) == "table" and info.position then
                    local okXY, x, y = pcall(info.position.GetXY, info.position)
                    if okXY and type(x) == "number" and type(y) == "number" and not IsSecret(x) and not IsSecret(y) then
                        local name = info.name
                        if type(name) ~= "string" or IsSecret(name) or name == "" then name = nil end
                        -- The English name too, so calls typed or sent in
                        -- English match bases on any game language
                        local en = name and addonNamespace.S.EnglishPlace and addonNamespace.S.EnglishPlace(name) or name
                        bases[#bases + 1] = {
                            name  = name,
                            lower = name and string.lower(name) or "",
                            englower = (en and en ~= name) and string.lower(en) or nil,
                            x = x, y = y,
                            key = string.format("%.3f:%.3f", x, y),
                            poiID = poiID,
                            info = info,
                        }
                    end
                end
            end
        end
        if previewMap.Save then previewMap.Save(mapID, bases) end
        BuildAliases()
    end

    -- The named base whose full name appears in the text (longest name wins)
    local function BaseInText(text)
        if type(text) ~= "string" or IsSecret(text) then return nil end
        BuildIndex()
        local lower = string.lower(text)
        local best
        for _, base in ipairs(bases) do
            if base.name then
                for _, name in ipairs({ base.lower, base.englower }) do
                    if string.find(lower, name, 1, true) and (not best or #name > best.len) then
                        best = { base = base, len = #name }
                    end
                end
            end
        end
        return best and best.base
    end

    -- The base closest to a map position, if one is near enough
    local function BaseNear(x, y)
        BuildIndex()
        local best, bestDist = nil, 0.06 * 0.06
        for _, base in ipairs(bases) do
            local d = (base.x - x) ^ 2 + (base.y - y) ^ 2
            if d < bestDist then best, bestDist = base, d end
        end
        return best
    end

    -- ========== Addon messages ==========

    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    end

    local function Broadcast(msg)
        if previewMap.on then return end   -- the preview never sends anything
        if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
        local channel
        if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then channel = "INSTANCE_CHAT"
        elseif IsInRaid() then channel = "RAID"
        elseif IsInGroup() then channel = "PARTY" end
        if channel then pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, channel) end
    end

    -- ========== Layout and art ==========

    local function Layout()
        local d = DB()
        local w = d and d.width or 320
        if w < MIN_WIDTH then w = MIN_WIDTH elseif w > MAX_WIDTH then w = MAX_WIDTH end
        local h = (artW and artH and artW > 0) and (w * artH / artW) or (w * 0.72)
        canvas:SetSize(w, h)
        edgeTop:SetSize(w, h * 0.14)
        edgeBottom:SetSize(w, h * 0.14)
        edgeLeft:SetSize(w * 0.09, h)
        edgeRight:SetSize(w * 0.09, h)
        local barShown = markBar and markBar:IsShown()
        local winH = winShown and WIN_H or 0
        canvas:ClearAllPoints()
        canvas:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -(HEADER_H + winH))
        frame:SetSize(w + PAD * 2, h + HEADER_H + winH + PAD + (barShown and (BAR_H + BAR_GAP) or 0))

        -- Marker buttons share the map width, so they grow and shrink with it
        if markBar then
            markBar:SetSize(w, BAR_H)
            local count = #markButtons
            local bw = (w - (count - 1) * BAR_GAP) / count
            for i, b in ipairs(markButtons) do
                b:SetSize(bw, BAR_H)
                b:ClearAllPoints()
                b:SetPoint("LEFT", markBar, "LEFT", (i - 1) * (bw + BAR_GAP), 0)
            end
        end

        if artW and artW > 0 then
            local scale = w / artW
            for _, t in ipairs(tiles) do
                if t.used then
                    t:ClearAllPoints()
                    t:SetSize(t.tw * scale, t.th * scale)
                    t:SetPoint("TOPLEFT", canvas, "TOPLEFT", t.col * t.tw * scale, -(t.row * t.th * scale))
                end
            end
        end
    end

    local function BuildArt(mapID)
        for _, t in ipairs(tiles) do t.used = false t:Hide() end
        artW, artH = nil, nil

        local okL, layers = pcall(C_Map.GetMapArtLayers, mapID)
        local layer = okL and type(layers) == "table" and layers[1] or nil
        local okT, files = false, nil
        if layer then okT, files = pcall(C_Map.GetMapArtLayerTextures, mapID, 1) end

        if not (layer and okT and type(files) == "table" and #files > 0) then
            noArt:Show()
            Layout()
            return
        end
        noArt:Hide()

        artW, artH = layer.layerWidth, layer.layerHeight
        local tw, th = layer.tileWidth, layer.tileHeight
        local cols = math.ceil(artW / tw)
        for i, fileID in ipairs(files) do
            local t = tiles[i]
            if not t then
                t = artFrame:CreateTexture(nil, "BACKGROUND")
                tiles[i] = t
            end
            t.col = (i - 1) % cols
            t.row = math.floor((i - 1) / cols)
            t.tw, t.th = tw, th
            t.used = true
            t:SetTexture(fileID)
            t:SetTexCoord(0, 1, 0, 1)
            t:Show()
        end
        Layout()
    end

    local function UpdateTitle(mapID)
        local name
        if mapID and C_Map.GetMapInfo then
            local ok, info = pcall(C_Map.GetMapInfo, mapID)
            if ok and type(info) == "table" then name = info.name end
        end
        if type(name) ~= "string" or IsSecret(name) then
            name = T("Battleground Map")
        end
        if previewMap.on then name = name .. " |cffffd100" .. T("Preview") .. "|r" end
        title:SetText(name)
        -- Accent in your team's color
        local faction = UnitFactionGroup("player")
        if faction == "Horde" then
            accent:SetColorTexture(1, 0.25, 0.25, 1)
        elseif faction == "Alliance" then
            accent:SetColorTexture(0.25, 0.6, 1, 1)
        else
            accent:SetColorTexture(1, 0.82, 0, 1)
        end
    end

    -- Copies the main window's win prediction into the strip above the map
    local function UpdateWinText()
        local d = DB()
        local text
        if previewMap.on and (not d or d.showWinTimer ~= false) then
            text = previewMap.WinText and previewMap.WinText() or nil
        elseif IsInBattleground() and (not d or d.showWinTimer ~= false) then
            local ok, value = pcall(timerScoreText.GetText, timerScoreText)
            if ok and type(value) == "string" and not IsSecret(value) and value ~= "" then text = value end
        end
        local want = text ~= nil
        winText:SetText(text or "")
        if want ~= winShown then
            winShown = want
            winText:SetShown(want)
            Layout()
        end
    end

    -- Match clock in the header, from the game's own match timer
    local function UpdateClock()
        if previewMap.on then
            local t = 463 + (GetTime() - previewMap.start)
            clock:SetText(string.format("%d:%02d", math.floor(t / 60), math.floor(t) % 60))
            return
        end
        local rez = GetRezSeconds()
        if rez then
            clock:SetText("|cffff6666" .. TF("Rez %s", string.format("%d:%02d", math.floor(rez / 60), math.floor(rez) % 60)) .. "|r")
            return
        end
        local seconds
        if IsInBattleground() and C_PvP and C_PvP.GetActiveMatchDuration then
            local ok, value = pcall(C_PvP.GetActiveMatchDuration)
            if ok and type(value) == "number" and not IsSecret(value) and value > 0 then seconds = value end
        end
        if seconds then
            clock:SetText(string.format("%d:%02d", math.floor(seconds / 60), math.floor(seconds) % 60))
        else
            clock:SetText("")
        end
    end

    -- ========== Team call highlights ==========

    local calls = {}        -- base key -> highlight frame
    local callerRings = {}  -- short name -> { kind, expires }
    local lastCall = {}     -- short name -> { key, time }, stops chat and addon copies doubling up

    local function GetCallFrame(key)
        local c = calls[key]
        if c then return c end
        c = CreateFrame("Frame", nil, callLayer)
        c:SetSize(36, 36)
        c.ring = MakeRing(c, 17, 1.5)
        c.glow = c.ring
        c.label = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        c.label:SetPoint("BOTTOM", c, "TOP", 0, 1)
        c.label:SetShadowColor(0, 0, 0, 1)
        c.label:SetShadowOffset(1, -1)
        c:Hide()
        calls[key] = c
        return c
    end

    local function PlaceCall(c)
        local w, h = canvas:GetWidth(), canvas:GetHeight()
        c:ClearAllPoints()
        c:SetPoint("CENTER", canvas, "TOPLEFT", c.x * w, -(c.y * h))
    end

    local function ShowCall(base, kind, caller)
        local d = DB()
        if d and d.showCalls == false then return end
        local k = KINDS[kind]
        if not k or not base then return end
        local c = GetCallFrame(base.key)
        c.x, c.y = base.x, base.y
        c.kind, c.caller, c.baseName = kind, caller, base.name
        c.started = GetTime()
        c.expires = c.started + (kind == "CLEAR" and CLEAR_SECONDS or CALL_SECONDS)
        c.ring:SetVertexColor(k.r, k.g, k.b, 1)
        c.label:SetText(k.text)
        c.label:SetTextColor(k.r, k.g, k.b, 1)
        PlaceCall(c)
        c:SetAlpha(1)
        c:Show()
    end

    local function ShowCallerRing(short, kind)
        local d = DB()
        if d and d.showCalls == false then return end
        if not short or not KINDS[kind] then return end
        callerRings[short] = { kind = kind, expires = GetTime() + (kind == "CLEAR" and CLEAR_SECONDS or CALL_SECONDS) }
    end

    -- Teammate call alert: a sound (and a short warning) when someone else
    -- calls the base you're standing at, or the one you left in the last
    -- 30 seconds. Matched by the base name the game uses for your subzone.
    local lastSubzone, leftSubzone, leftSubzoneTime = nil, nil, 0
    local nearAlertTime = {}   -- base key -> last alert time
    local NEAR_LEFT_SECONDS, NEAR_ALERT_COOLDOWN = 30, 8

    local function TrackSubzone()
        local now = string.lower(GetSubZoneText() or "")
        if now ~= lastSubzone then
            if lastSubzone and lastSubzone ~= "" then
                leftSubzone, leftSubzoneTime = lastSubzone, GetTime()
            end
            lastSubzone = now
        end
    end

    local function AlertIfNearMe(base, kind, caller)
        if not (addonNamespace.IncDB and addonNamespace.IncDB.callNearAlert) or not base or not base.name then return end
        if kind == "CLEAR" then return end
        TrackSubzone()
        local name = base.lower
        local here = (lastSubzone == name)
        local justLeft = (leftSubzone == name and GetTime() - leftSubzoneTime < NEAR_LEFT_SECONDS)
        if not (here or justLeft) then return end
        local now = GetTime()
        if nearAlertTime[base.key] and now - nearAlertTime[base.key] < NEAR_ALERT_COOLDOWN then return end
        nearAlertTime[base.key] = now
        local k = KINDS[kind]
        local where = here and T("your base") or T("the base you just left")
        LocalAlert(TF("%s at %s (%s)", k and k.desc or T("Call"), where, base.name) .. (caller and TF(", called by %s", caller) or ""),
            1, 0.6, 0.1, SOUNDKIT.TELL_MESSAGE or 3081)
    end

    -- True if this caller already lit this base in the last few seconds
    local function IsDuplicate(short, key)
        if not short then return false end
        local last = lastCall[short]
        local now = GetTime()
        if last and last.key == key and now - last.time < DEDUPE_SECONDS then return true end
        lastCall[short] = { key = key, time = now }
        return false
    end

    local function AnimateCalls(now)
        for _, c in pairs(calls) do
            if c:IsShown() then
                local left = c.expires - now
                if left <= 0 then
                    c:Hide()
                else
                    local t = now - c.started
                    c.glow:SetAlpha(0.45 + 0.55 * Pulse(t))
                    c:SetAlpha(left < 1 and left or 1)
                end
            end
        end
        for short, ring in pairs(callerRings) do
            if ring.expires <= now then callerRings[short] = nil end
        end
    end

    -- ========== Enemy markers ==========

    local marks = {}
    local lastMarkTime = 0

    local function NewMark()
        local m = CreateFrame("Frame", nil, markLayer)
        m:SetSize(20, 20)
        m.glow = MakeRing(m, 12, 1.25)
        m.glow:SetVertexColor(1, 0.3, 0.3, 1)
        m.icon = m:CreateTexture(nil, "ARTWORK")
        m.icon:SetTexture(MARK_ICON)
        m.icon:SetPoint("CENTER")
        m.icon:SetSize(16, 16)
        m.name = m:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        m.name:SetPoint("TOP", m, "BOTTOM", 0, -3)
        m.name:SetShadowColor(0, 0, 0, 1)
        m.name:SetShadowOffset(1, -1)
        m:Hide()
        return m
    end

    local function PlaceMark(m)
        local w, h = canvas:GetWidth(), canvas:GetHeight()
        m:ClearAllPoints()
        m:SetPoint("CENTER", canvas, "TOPLEFT", m.x * w, -(m.y * h))
    end

    local function MarkKey(x, y)
        return string.format("%.3f:%.3f", x, y)
    end

    local function ShowMark(x, y, who, mine)
        local d = DB()
        if d and d.showCalls == false then return end
        -- Reuse an expired marker, or the oldest one once all ten are in use
        local now = GetTime()
        local slot, oldest
        for _, m in ipairs(marks) do
            if not m:IsShown() then slot = m break end
            if not oldest or m.started < oldest.started then oldest = m end
        end
        if not slot then
            if #marks < MAX_MARKS then
                slot = NewMark()
                marks[#marks + 1] = slot
            else
                slot = oldest
            end
        end
        slot.x, slot.y = x, y
        slot.key = MarkKey(x, y)
        slot.who = who
        slot.mine = mine and true or false
        slot.started = now
        slot.expires = now + MARK_SECONDS
        slot.name:SetText(who or "")
        PlaceMark(slot)
        slot:SetAlpha(1)
        slot:Show()
    end

    local function AnimateMarks(now)
        for _, m in ipairs(marks) do
            if m:IsShown() then
                local left = m.expires - now
                if left <= 0 then
                    m:Hide()
                else
                    m.glow:SetAlpha(0.4 + 0.6 * Pulse(now - m.started, 0.9))
                    m:SetAlpha(left < 1.5 and left / 1.5 or 1)
                    -- Name with the seconds left, so you can see when it goes away
                    m.name:SetText((m.who and (m.who .. " ") or "") .. math.ceil(left) .. "s")
                end
            end
        end
    end

    local function ClearMarks()
        for _, m in ipairs(marks) do m:Hide() end
    end

    -- Removes one marker. Your own markers are removed for the team as well.
    local function RemoveMark(m)
        m:Hide()
        if m.mine and currentMapID then
            Broadcast(string.format("R~%d~%.3f~%.3f", currentMapID, m.x, m.y))
        end
    end

    -- Clears every marker on your map and removes your own for the team
    local function ClearAllMarks()
        for _, m in ipairs(marks) do
            if m:IsShown() then RemoveMark(m) end
        end
    end

    local function MarkUnderCursor()
        for _, m in ipairs(marks) do
            if m:IsShown() and m:IsMouseOver() then return m end
        end
        return nil
    end

    -- Marker buttons: Mark and Remove are modes (only one at a time), Clear All acts at once
    local markMode = nil   -- "mark", "remove" or nil

    local function StyleMarkButton(b, active)
        if active then
            b:SetBackdropColor(b.activeR, b.activeG, b.activeB, 0.95)
            b:SetBackdropBorderColor(1, 1, 1, 0.9)
        else
            b:SetBackdropColor(0.12, 0.12, 0.12, 0.9)
            b:SetBackdropBorderColor(0.45, 0.45, 0.45, 0.9)
        end
    end

    local function RefreshMarkButtons()
        for _, b in ipairs(markButtons) do
            StyleMarkButton(b, b.mode ~= nil and b.mode == markMode)
        end
    end

    markBar = CreateFrame("Frame", nil, frame)
    markBar:SetPoint("TOPLEFT", canvas, "BOTTOMLEFT", 0, -BAR_GAP)
    markBar:SetSize(320, BAR_H)

    local function NewMarkButton(text, mode, r, g, b, tipTitle, tipText, onClick)
        local btn = CreateFrame("Button", nil, markBar, "BackdropTemplate")
        btn:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        btn.mode = mode
        btn.activeR, btn.activeG, btn.activeB = r, g, b
        local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("CENTER")
        label:SetText(text)
        btn:SetScript("OnClick", onClick)
        btn:SetScript("OnEnter", function(self)
            self:SetBackdropBorderColor(1, 0.82, 0, 1)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(tipTitle, 1, 1, 1)
            GameTooltip:AddLine(tipText, nil, nil, nil, true)
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function()
            RefreshMarkButtons()
            GameTooltip:Hide()
        end)
        markButtons[#markButtons + 1] = btn
        return btn
    end

    NewMarkButton(T("Mark"), "mark", 0.65, 0.1, 0.1, T("Mark Enemies"),
        T("Turn on, then click the map to drop a red X where enemies are. Teammates with Incoming-BG see it too. Each X fades after 15 seconds. Click again to turn off."),
        function()
            markMode = (markMode == "mark") and nil or "mark"
            RefreshMarkButtons()
        end)
    NewMarkButton(T("Remove"), "remove", 0.6, 0.4, 0.05, T("Remove Markers"),
        T("Turn on, then click any X to remove it. Your own markers are removed for your team too. Click again to turn off."),
        function()
            markMode = (markMode == "remove") and nil or "remove"
            RefreshMarkButtons()
        end)
    NewMarkButton(T("Clear All"), nil, 0, 0, 0, T("Clear All Markers"),
        T("Removes every marker from your map right away. Your own markers are removed for your team too."),
        function()
            ClearAllMarks()
        end)
    RefreshMarkButtons()

    -- Left click on the map: drop a marker (Mark on) or remove one (Remove on).
    -- Right click on a marker removes it, whatever mode is on.
    hover:SetScript("OnMouseUp", function(self, mouse)
        if mouse == "RightButton" then
            local m = MarkUnderCursor()
            if m then RemoveMark(m) end
            return
        end
        if mouse ~= "LeftButton" then return end
        if markMode == "remove" then
            local m = MarkUnderCursor()
            if m then RemoveMark(m) end
            return
        end
        if markMode ~= "mark" then return end
        local d = DB()
        if (d and d.clickMarks == false) or not currentMapID or not artW then return end
        local now = GetTime()
        if now - lastMarkTime < MARK_COOLDOWN then return end
        lastMarkTime = now
        local cx, cy = GetCursorPosition()
        local s = canvas:GetEffectiveScale()
        local left, top = canvas:GetLeft(), canvas:GetTop()
        local w, h = canvas:GetWidth(), canvas:GetHeight()
        if not (left and top and w > 0 and h > 0) then return end
        local x = (cx / s - left) / w
        local y = (top - cy / s) / h
        if x < 0 or x > 1 or y < 0 or y > 1 then return end
        x = tonumber(string.format("%.3f", x))
        y = tonumber(string.format("%.3f", y))
        ShowMark(x, y, MyName(), true)
        Broadcast(string.format("M~%d~%.3f~%.3f", currentMapID, x, y))
    end)

    -- ========== Flags ==========
    -- The game reports where each battleground flag is, the same data its own
    -- map uses. A carried flag moves with its carrier, so this shows both flag
    -- carriers without ever asking about the players themselves.

    local flagFrames = {}
    local FLAG_HOME_RANGE = 0.015

    local function FileID(path)
        if not GetFileIDFromPath then return nil end
        local ok, id = pcall(GetFileIDFromPath, path)
        if ok and type(id) == "number" then return id end
        return nil
    end
    local ALLIANCE_FLAG_ID = FileID("Interface\\WorldStateFrame\\AllianceFlag")
    local HORDE_FLAG_ID    = FileID("Interface\\WorldStateFrame\\HordeFlag")

    -- "ally" or "horde" for the two team flags, nil for neutral flags (Eye of the Storm)
    local function FlagOwner(texture)
        if texture == nil then return nil end
        if texture == ALLIANCE_FLAG_ID or texture == "AllianceFlag" then return "ally" end
        if texture == HORDE_FLAG_ID or texture == "HordeFlag" then return "horde" end
        if type(texture) == "string" then
            local lower = string.lower(texture)
            if string.find(lower, "allianceflag", 1, true) then return "ally" end
            if string.find(lower, "hordeflag", 1, true) then return "horde" end
        end
        return nil
    end

    local function GetFlagFrame(i)
        local f = flagFrames[i]
        if f then return f end
        f = CreateFrame("Frame", nil, flagLayer)
        f:SetSize(24, 24)
        f.glow = MakeRing(f, 14, 1.5)
        f.icon = f:CreateTexture(nil, "ARTWORK")
        f.icon:SetAllPoints(f)
        f.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        f.label:SetPoint("TOP", f, "BOTTOM", 0, -3)
        f.label:SetShadowColor(0, 0, 0, 1)
        f.label:SetShadowOffset(1, -1)
        f.who = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.who:SetPoint("TOP", f.label, "BOTTOM", 0, -1)
        f.who:SetShadowColor(0, 0, 0, 1)
        f.who:SetShadowOffset(1, -1)
        f.spec = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.spec:SetPoint("TOP", f.who, "BOTTOM", 0, -1)
        f.spec:SetShadowColor(0, 0, 0, 1)
        f.spec:SetShadowOffset(1, -1)
        f:EnableMouse(false)
        f:Hide()
        flagFrames[i] = f
        return f
    end

    local function HideFlags()
        for _, f in ipairs(flagFrames) do f:Hide() end
    end

    -- The flag API has handed back the icon in different forms over the years:
    -- a file ID, a full path, an atlas name, or just a token like "AllianceFlag"
    -- (the old WorldStateFrame name). Try each form, check something actually
    -- got drawn, then fall back to the team's flag file, and as a last resort a
    -- gold disc, so a flag on the map is never invisible.
    local FLAG_FALLBACK = {
        ally  = "Interface\\WorldStateFrame\\AllianceFlag",
        horde = "Interface\\WorldStateFrame\\HordeFlag",
    }

    local function IconHasArt(icon)
        local okT, tex = pcall(icon.GetTexture, icon)
        if okT and tex ~= nil and tex ~= "" then return true end
        local okA, atlas = pcall(icon.GetAtlas, icon)
        if okA and atlas ~= nil and atlas ~= "" then return true end
        return false
    end

    local function TrySetTexture(icon, value)
        local ok, result = pcall(icon.SetTexture, icon, value)
        return ok and result ~= false and IconHasArt(icon)
    end

    local function SetFlagIcon(f, texture, owner)
        local icon = f.icon
        icon:SetTexCoord(0, 1, 0, 1)
        icon:SetVertexColor(1, 1, 1, 1)
        local set = false
        if type(texture) == "number" then
            set = TrySetTexture(icon, texture)
        elseif type(texture) == "string" and texture ~= "" then
            local isAtlas = false
            if C_Texture and C_Texture.GetAtlasInfo then
                local okI, info = pcall(C_Texture.GetAtlasInfo, texture)
                isAtlas = okI and info ~= nil
            end
            if isAtlas then
                local okA, result = pcall(icon.SetAtlas, icon, texture)
                set = okA and result ~= false and IconHasArt(icon)
            end
            if not set then
                if string.find(texture, "[\\/]") then
                    set = TrySetTexture(icon, texture)
                else
                    set = TrySetTexture(icon, "Interface\\WorldStateFrame\\" .. texture)
                end
            end
        end
        if not set and owner and FLAG_FALLBACK[owner] then
            set = TrySetTexture(icon, FLAG_FALLBACK[owner])
        end
        if not set then
            icon:SetTexture(DISC)
            icon:SetVertexColor(1, 0.82, 0, 1)
        end
    end

    -- /incflags: prints exactly what the game reports for each flag
    function BGMap.DebugFlags()
        local okN, count = pcall(GetNumBattlefieldFlagPositions)
        local mapID = currentMapID or GetMapID()
        print(CHAT_TAG .. "Flags: count=" .. tostring(okN and (IsSecret(count) and "secret" or count) or "error")
            .. "  map=" .. tostring(mapID) .. "  you=" .. tostring(UnitFactionGroup("player")))
        if not (okN and type(count) == "number" and not IsSecret(count)) then
            if BGMap.DebugTracking then BGMap.DebugTracking() end
            if BGMap.DebugCarriers then BGMap.DebugCarriers() end
            return
        end
        local function Show(v)
            if v == nil then return "nil" end
            if IsSecret(v) then return "secret" end
            return type(v) .. ":" .. tostring(v)
        end
        for i = 1, math.max(count, 2) do
            local ok, x, y, texture = pcall(C_PvP.GetBattlefieldFlagPosition, i, mapID)
            if ok then
                print(string.format("  #%d  x=%s  y=%s  texture=%s", i, Show(x), Show(y), Show(texture)))
            else
                print(string.format("  #%d  error: %s", i, tostring(x)))
            end
        end
        if BGMap.DebugTracking then BGMap.DebugTracking() end
        if BGMap.DebugCarriers then BGMap.DebugCarriers() end
    end


    -- Forward declarations for the flag carrier helpers below
    local CarrierForSlot, ClearStaleCarriers, ShowCarrierText, TrackAssault, StopAssault

    -- ========== Flag tracking ==========
    -- Runs every second in battlegrounds, map open or not, so the hold timer,
    -- the respawn timer and the main window's carrier line keep working with the
    -- map closed. Drawing reads from flagState.

    local flagState = {}   -- flag index -> { present, x, y, home, away, awaySince, owner, ours, single, goneAt, lastHome }
    local flagCount = 0
    local RESPAWN_SHOW_MAX = 90   -- stop showing a respawn timer after this many seconds

    local function FormatClock(seconds)
        if seconds < 0 then seconds = 0 end
        return string.format("%d:%02d", math.floor(seconds / 60), math.floor(seconds % 60))
    end

    -- Respawn time after a capture, learned the first time it happens on each
    -- map and saved, so later captures show a real countdown
    local function RespawnStore()
        local g = addonNamespace.DB and addonNamespace.DB.global
        if not g then return nil end
        g.flagRespawn = g.flagRespawn or {}
        return g.flagRespawn
    end

    -- Respawn times to use before one has been learned, by instance ID
    local RespawnSeconds
    do
    local DEFAULT_RESPAWN = {
        [2106] = 11, [489] = 11, [726] = 11,   -- Warsong Gulch, Twin Peaks
        [566] = 21, [968] = 21,                -- Eye of the Storm
        [2656] = 31,                           -- Deephaul Ravine crystal
        [2997] = 23,                           -- Darkspear Islands
    }
    local function InstanceID()
        local ok, _, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
        if ok and type(id) == "number" then return id end
        return nil
    end

    function RespawnSeconds()
        local store = RespawnStore()
        local mapID = currentMapID or GetMapID()
        local learned = store and mapID and store[mapID] or nil
        if learned then return learned end
        local id = InstanceID()
        return id and DEFAULT_RESPAWN[id] or nil
    end
    end

    local function LearnRespawn(seconds)
        local store = RespawnStore()
        local mapID = currentMapID or GetMapID()
        if not (store and mapID) then return end
        if seconds >= 3 and seconds <= 120 then
            store[mapID] = math.floor(seconds + 0.5)
        end
    end


    -- ========== Flag carriers ==========
    -- When someone picks up a flag the game posts a system message naming them.
    -- The addon looks for a known player name in that message: enemies from the
    -- scoreboard, friends from your raid. That says who carries which flag
    -- without depending on the wording, so it works in every language. Drop,
    -- capture and return messages are recognized in English; in other languages
    -- the carrier simply clears when the flag goes back to its base.

    local carriers = {}   -- "enemy" or "friendly" -> { short, class, time, dropped }

    local function ShortName(name)
        if type(name) ~= "string" or IsSecret(name) then return nil end
        local short = name:gsub("%-.*$", "")
        if short == "" then return nil end
        return short
    end

    -- True if name appears in text as a whole word
    local function HasWord(text, name)
        local start = 1
        while true do
            local a, b = string.find(text, name, start, true)
            if not a then return false end
            local before = (a > 1) and text:sub(a - 1, a - 1) or ""
            local after = text:sub(b + 1, b + 1)
            if not before:find("[%w\128-\255]") and not after:find("[%w\128-\255]") then return true end
            start = a + 1
        end
    end

    local function FriendlyNames()
        local names = {}
        local function Add(unit)
            local ok, n = pcall(UnitName, unit)
            local short = ok and ShortName(n)
            if short then
                local okC, _, token = pcall(UnitClass, unit)
                names[short] = (okC and type(token) == "string" and not IsSecret(token)) and token or false
            end
        end
        Add("player")
        local okN, n = pcall(GetNumGroupMembers)
        if okN and type(n) == "number" and not IsSecret(n) then
            local prefix = IsInRaid() and "raid" or "party"
            for i = 1, n do Add(prefix .. i) end
        end
        return names
    end

    local function FindNamed(text)
        local best, bestTeam, bestClass
        local enemies = addonNamespace.GetEnemyScoreEntries and addonNamespace.GetEnemyScoreEntries() or {}
        for short, entry in pairs(enemies) do
            if #short >= 2 and (not best or #short > #best) and HasWord(text, short) then
                local class = entry.class
                if type(class) ~= "string" or IsSecret(class)
                    or (addonNamespace.IsAmbiguousEnemy and addonNamespace.IsAmbiguousEnemy(short)) then
                    class = nil
                end
                best, bestTeam, bestClass = short, "enemy", class
            end
        end
        local friends = FriendlyNames()
        for short, class in pairs(friends) do
            if #short >= 2 and (not best or #short > #best) and HasWord(text, short) then
                best, bestTeam, bestClass = short, "friendly", class or nil
            end
        end
        -- Full names always win. Some Forever flag messages have just
        -- a first name. Only use it when unique across both known teams.
        if not best and S.IS_FOREVER then
            local aliases = {}
            local function Index(full, team, class)
                local first = full:match("^(%S+)%s")
                if not first or #first < 2 then return end
                if aliases[first] ~= nil or friends[first] ~= nil or enemies[first]
                    or (addonNamespace.IsAmbiguousEnemy and addonNamespace.IsAmbiguousEnemy(full)) then
                    aliases[first] = false
                else
                    aliases[first] = { name = full, team = team, class = class }
                end
            end
            for full, class in pairs(friends) do Index(full, "friendly", class) end
            for full, e in pairs(enemies) do Index(full, "enemy", e.class) end
            for first, candidate in pairs(aliases) do
                if candidate and HasWord(text, first) then
                    if best then return nil end
                    best, bestTeam = candidate.name, candidate.team
                    if not IsSecret(candidate.class) and type(candidate.class) == "string" then
                        bestClass = candidate.class
                    end
                end
            end
        end
        return best, bestTeam, bestClass
    end

    local function OnFlagMessage(msg)
        if type(msg) ~= "string" or IsSecret(msg) then return end
        local short, team, class = FindNamed(msg)
        if not short then return end
        local lower = string.lower(msg)
        if lower:find("returned", 1, true) then
            -- A return names the defender who sent their own flag home, so the
            -- other side's carry is over. Their own team's carrier is untouched.
            if team == "friendly" then carriers.enemy = nil else carriers.friendly = nil end
            return
        end
        if lower:find("captured", 1, true) then
            -- A capture names the capper, who was carrying
            if team == "friendly" then carriers.friendly = nil else carriers.enemy = nil end
            return
        end
        local entry = { short = short, class = class, time = GetTime(), friendly = (team == "friendly") }
        if lower:find("dropped", 1, true) then
            entry.dropped = true
        end
        carriers[team] = entry
    end

    -- The carrier for one flag slot. Our flag being carried means an enemy has it.
    CarrierForSlot = function(st)
        if st.ours == false then return carriers.enemy end
        if st.ours == true then return carriers.friendly end
        -- Single neutral flag: whoever picked it up most recently
        local e, f = carriers.enemy, carriers.friendly
        if e and f then return (e.time >= f.time) and e or f end
        return e or f
    end

    -- Forget carriers once the flag they had is back home or gone
    ClearStaleCarriers = function()
        local enemyFlagAway, friendlyFlagAway, neutralAway = false, false, false
        for i = 1, flagCount do
            local st = flagState[i]
            if st and st.present and st.away then
                if st.ours == false then enemyFlagAway = true
                elseif st.ours == true then friendlyFlagAway = true
                else neutralAway = true end
            end
        end
        if not (enemyFlagAway or neutralAway) then carriers.enemy = nil end
        if not (friendlyFlagAway or neutralAway) then carriers.friendly = nil end
    end

    -- Name and spec under a flag on the map. The spec is a secret value in
    -- Midnight, so it goes straight into its own text line without being read.
    ShowCarrierText = function(f, carrier)
        if not carrier then
            f.who:SetText("")
            f.spec:SetText("")
            return
        end
        local c = carrier.class and RAID_CLASS_COLORS[carrier.class] or nil
        f.who:SetText(carrier.short)
        if c then f.who:SetTextColor(c.r, c.g, c.b, 1) else f.who:SetTextColor(1, 1, 1, 1) end
        local spec = (not carrier.friendly) and addonNamespace.GetEnemySpec and addonNamespace.GetEnemySpec(carrier.short) or nil
        local okSet = (IsSecret(spec) or spec ~= nil) and pcall(f.spec.SetText, f.spec, spec)
        if okSet then
            if c then f.spec:SetTextColor(c.r, c.g, c.b, 1) else f.spec:SetTextColor(1, 1, 1, 1) end
        else
            f.spec:SetText("")
        end
    end

    -- In flag battlegrounds the game exposes carriers as arena units with
    -- readable names. The Enemy Team panel finds them and passes the enemy
    -- carrier here, so the map can name them even without the chat message.
    function BGMap.NoteArenaCarrier(short, class)
        if type(short) ~= "string" or IsSecret(short) then return end
        local ourFlagAway = false
        for i = 1, flagCount do
            local st = flagState[i]
            if st and st.present and st.away and st.ours ~= true then ourFlagAway = true end
        end
        if not ourFlagAway then return end
        local current = carriers.enemy
        if current and current.short == short then return end
        carriers.enemy = { short = short, class = class, time = GetTime(), friendly = false }
    end

    -- For the main window: the enemy carrier first, otherwise yours
    function BGMap.GetCarrierInfo()
        if addonNamespace.IncDB and addonNamespace.IncDB.showCarrierInfo == false then return nil end
        local now = GetTime()
        for _, want in ipairs({ false, true }) do
            for i = 1, flagCount do
                local st = flagState[i]
                if st and st.present and st.away then
                    local carrier = CarrierForSlot(st)
                    local ours = st.ours
                    if ours == nil and carrier then ours = carrier.friendly end
                    if ours == want then
                        return {
                            enemy   = not want,
                            name    = carrier and carrier.short or nil,
                            class   = carrier and carrier.class or nil,
                            spec    = (carrier and not carrier.friendly and addonNamespace.GetEnemySpec) and addonNamespace.GetEnemySpec(carrier.short) or nil,
                            dropped = carrier and carrier.dropped or false,
                            held    = st.awaySince and (now - st.awaySince) or nil,
                        }
                    end
                end
            end
        end
        return nil
    end

    local carrierEvents = CreateFrame("Frame")
    for _, e in ipairs({ "CHAT_MSG_BG_SYSTEM_ALLIANCE", "CHAT_MSG_BG_SYSTEM_HORDE", "CHAT_MSG_BG_SYSTEM_NEUTRAL" }) do
        pcall(carrierEvents.RegisterEvent, carrierEvents, e)
    end
    local lastFlagMessage, lastFlagEvent = nil, nil
    carrierEvents:SetScript("OnEvent", function(_, event, msg)
        if not IsInBattleground() then return end
        lastFlagEvent = event
        if msg == nil then
            lastFlagMessage = "nil"
        elseif IsSecret(msg) then
            lastFlagMessage = "secret"
        else
            lastFlagMessage = tostring(msg)
        end
        pcall(OnFlagMessage, msg)
    end)

    -- Part of /incflags: what the carrier code knows right now
    function BGMap.DebugCarriers()
        local enemies, n = addonNamespace.GetEnemyScoreEntries and addonNamespace.GetEnemyScoreEntries() or {}, 0
        for _ in pairs(enemies) do n = n + 1 end
        print("  enemies on scoreboard: " .. n)
        print("  last flag message: " .. tostring(lastFlagEvent) .. "  " .. tostring(lastFlagMessage))
        for _, team in ipairs({ "enemy", "friendly" }) do
            local c = carriers[team]
            print("  " .. team .. " carrier: " .. (c and (tostring(c.short) .. "  class=" .. tostring(c.class) .. (c.dropped and "  dropped" or "")) or "none"))
        end
    end

    -- ========== Flag carrier debuff ==========
    -- Warsong Gulch and Twin Peaks: once both flags are off their bases, both
    -- carriers get a stack of Focused Assault every 30 seconds (15 in Blitz).
    -- From the 6th stack it becomes Brutal Assault. The stacks clear when a
    -- flag is captured or both flags are back on their bases.
    do
    local function InstanceID()
        local ok, _, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
        if ok and type(id) == "number" then return id end
        return nil
    end
    local ASSAULT_MAPS = { [2106] = true, [489] = true, [726] = true }
    local ASSAULT_MAX, BRUTAL_FROM = 20, 6
    local assault = { running = false, stacks = 0, nextAt = 0, known = true, interval = 30 }

    function StopAssault()
        assault.running, assault.stacks, assault.nextAt = false, 0, 0
    end

    local function AssaultInterval()
        local ok, solo = pcall(function() return IsRatedSoloRBG and IsRatedSoloRBG() end)
        return (ok and solo == true) and 15 or 30
    end

    function TrackAssault(now)
        local id = InstanceID()
        if not (id and ASSAULT_MAPS[id]) or flagCount ~= 2 then
            StopAssault()
            return
        end
        local a, b = flagState[1], flagState[2]
        if not (a and b) then return end
        -- A capture (a flag vanished) or both flags home ends it
        if (a.goneAt and now - a.goneAt < 2) or (b.goneAt and now - b.goneAt < 2)
            or (a.present and not a.away and b.present and not b.away) then
            StopAssault()
            return
        end
        local bothOut = a.present and a.away and b.present and b.away
        if not assault.running then
            if bothOut then
                assault.running = true
                assault.stacks = 0
                assault.interval = AssaultInterval()
                assault.nextAt = now + assault.interval
                -- Joined with both flags already out: the stack count is a guess
                assault.known = (a.seenHome and b.seenHome) and true or false
            end
            return
        end
        while now >= assault.nextAt and assault.stacks < ASSAULT_MAX do
            assault.stacks = assault.stacks + 1
            assault.nextAt = assault.nextAt + assault.interval
        end
    end

    -- Flag timers for the Tactical Grid: the next flag respawn and the
    -- carrier debuff. Either part is nil when it isn't running.
    function BGMap.FlagTimers()
        local now = GetTime()
        local out = {}
        if not IsInBattleground() then return out end
        local wait = RespawnSeconds()
        for i = 1, #flagState do
            local st = flagState[i]
            if st and st.goneAt and not st.present and (now - st.goneAt) < RESPAWN_SHOW_MAX then
                local left = wait and (wait - (now - st.goneAt)) or nil
                if not out.respawn or (left and out.respawn.left and left < out.respawn.left) then
                    out.respawn = { left = left, single = st.single }
                end
            end
        end
        if assault.running then
            local maxed = assault.stacks >= ASSAULT_MAX
            out.assault = {
                stacks = assault.stacks,
                nextIn = (not maxed) and math.max(0, assault.nextAt - now) or nil,
                brutal = assault.stacks >= BRUTAL_FROM,
                nextBrutal = (assault.stacks + 1) >= BRUTAL_FROM,
                known = assault.known,
            }
        end
        return out
    end

    end

    local function TrackFlags(now)
        if not IsInBattleground() or not (C_PvP and C_PvP.GetBattlefieldFlagPosition) then
            flagCount = 0
            return
        end
        local mapID = currentMapID or GetMapID()
        if not mapID then return end
        local okN, count = pcall(GetNumBattlefieldFlagPositions)
        if not okN or type(count) ~= "number" or IsSecret(count) then return end
        flagCount = count
        local myFaction = UnitFactionGroup("player")

        for i = 1, math.max(count, #flagState) do
            local st = flagState[i]
            if not st then
                st = {}
                flagState[i] = st
            end
            local ok, x, y, texture = false, nil, nil, nil
            if i <= count then
                ok, x, y, texture = pcall(C_PvP.GetBattlefieldFlagPosition, i, mapID)
            end
            if ok and type(x) == "number" and type(y) == "number" and not IsSecret(x) and not IsSecret(y)
                and (x > 0 or y > 0) then
                if st.goneAt then
                    -- Back after a capture: learn how long that took
                    LearnRespawn(now - st.goneAt)
                    st.goneAt = nil
                end
                st.present, st.x, st.y = true, x, y
                st.texture = (not IsSecret(texture) and texture ~= nil) and texture or nil
                local owner = st.texture and FlagOwner(st.texture) or nil
                if owner then st.owner = owner end

                -- Off its base means someone is carrying it (or it was dropped)
                if not st.home then st.home = { x = x, y = y } end
                local away = math.abs(x - st.home.x) > FLAG_HOME_RANGE or math.abs(y - st.home.y) > FLAG_HOME_RANGE
                if away and not st.away then st.awaySince = now end
                if not away then st.awaySince = nil end
                st.away = away

                st.ours = nil
                if st.owner and (myFaction == "Alliance" or myFaction == "Horde") then
                    -- Your team carries the other side's flag
                    st.ours = (st.owner == "ally") ~= (myFaction == "Alliance")
                end
                -- One objective on the map (the Deephaul Ravine crystal, the Eye
                -- of the Storm flag) isn't a team flag
                st.single = (count == 1)
            else
                if st.present and st.away then
                    -- It was being carried and vanished: captured, waiting to respawn
                    st.goneAt = now
                    st.lastHome = st.home
                end
                st.present, st.away, st.awaySince, st.home = false, false, nil, nil
            end
            if st.present and not st.away then st.seenHome = true end
        end
        TrackAssault(now)
        ClearStaleCarriers()
    end

    local lastFlagError = nil
    function BGMap.TrackFlags()
        local ok, err = pcall(TrackFlags, GetTime())
        if not ok then lastFlagError = tostring(err) end
        return ok
    end

    -- Part of /incflags: what flag tracking sees right now
    function BGMap.DebugTracking()
        print("  map open=" .. tostring(frame:IsShown()) .. "  map art=" .. tostring(artW ~= nil)
            .. "  showFlags=" .. tostring(not (DB() and DB().showFlags == false)) .. "  tracked=" .. flagCount)
        for i = 1, flagCount do
            local st = flagState[i]
            if st then
                print(string.format("  slot %d  present=%s  away=%s  owner=%s  ours=%s",
                    i, tostring(st.present), tostring(st.away), tostring(st.owner), tostring(st.ours)))
            end
        end
        if lastFlagError then print("  last error: " .. lastFlagError) end
    end

    function BGMap.SetFlagError(err) lastFlagError = tostring(err) end

    function BGMap.ResetFlags()
        StopAssault()
        wipe(flagState)
        flagCount = 0
        wipe(carriers)
    end

    local function RefreshFlags(now)
        local d = DB()
        if (d and d.showFlags == false) or not currentMapID or not artW or not (IsInBattleground() or previewMap.on) then
            HideFlags()
            return
        end
        if previewMap.on then
            -- The preview hands over its pretend flags instead of the game's
            flagCount = previewMap.Flags and previewMap.Flags(flagState, now) or 0
            if flagCount == 0 then HideFlags() return end
        else
            TrackFlags(now)
            if previewMap.SaveFlags then previewMap.SaveFlags(currentMapID, flagState, flagCount) end
        end
        local opts = addonNamespace.IncDB
        local showTimers  = not (opts and opts.showFlagTimers == false)
        local showCarrier = not (opts and opts.showCarrierInfo == false)

        local w, h = canvas:GetWidth(), canvas:GetHeight()
        for i = 1, math.max(flagCount, #flagFrames) do
            local st = flagState[i]
            local f = flagFrames[i]
            if st and st.present then
                f = GetFlagFrame(i)
                f.icon:SetAlpha(1)
                -- Remember whose flag this slot is, so the fallback icon is right
                -- even when the icon value can't be used
                local texture = st.texture
                if texture ~= nil then
                    if texture ~= f.lastTexture or not IconHasArt(f.icon) then
                        f.lastTexture = texture
                        SetFlagIcon(f, texture, st.owner)
                    end
                elseif not IconHasArt(f.icon) then
                    SetFlagIcon(f, nil, st.owner)
                end

                f.owner, f.away, f.ours, f.single = st.owner, st.away, st.ours, st.single
                local held = (showTimers and st.away and st.awaySince) and ("  " .. FormatClock(now - st.awaySince)) or ""
                local carrier = showCarrier and st.away and (st.previewCarrier or CarrierForSlot(st)) or nil

                if st.away and (st.ours ~= nil or carrier) then
                    -- Team flags know their owner from the icon. A single neutral
                    -- flag (Eye of the Storm) learns the team from who picked it up.
                    local ours = st.ours
                    if ours == nil then ours = carrier and carrier.friendly end
                    local word
                    if st.single then word = ours and "OURS" or "ENEMY" else word = ours and "FC" or "EFC" end
                    if st.single and st.ours == nil then word = ours and "FC" or "EFC" end
                    if carrier and carrier.dropped then word = "DROPPED" end
                    f.label:SetText(word .. held)
                    if ours then
                        f.label:SetTextColor(0.2, 1, 0.3, 1)
                        f.glow:SetVertexColor(0.2, 1, 0.3, 1)
                    else
                        f.label:SetTextColor(1, 0.25, 0.25, 1)
                        f.glow:SetVertexColor(1, 0.2, 0.2, 1)
                    end
                    f.glow:SetAlpha(0.45 + 0.55 * Pulse(now, 0.8))
                    f.glow:Show()
                elseif st.away then
                    -- A neutral objective (the Eye of the Storm flag, the
                    -- Deephaul Ravine crystal) off its spawn: someone has it
                    -- or it was dropped, and no pickup message said who.
                    f.label:SetText("TAKEN" .. held)
                    f.label:SetTextColor(1, 0.82, 0, 1)
                    f.glow:SetVertexColor(1, 0.82, 0, 1)
                    f.glow:SetAlpha(0.45 + 0.55 * Pulse(now, 0.8))
                    f.glow:Show()
                else
                    f.label:SetText("")
                    f.glow:Hide()
                end
                ShowCarrierText(f, carrier)

                f:ClearAllPoints()
                f:SetPoint("CENTER", canvas, "TOPLEFT", st.x * w, -(st.y * h))
                f:Show()
            elseif st and st.goneAt and st.lastHome and showTimers and (now - st.goneAt) < RESPAWN_SHOW_MAX then
                -- Captured: a faded flag on its spawn with the time until it returns
                f = GetFlagFrame(i)
                local wait = st.previewWait or RespawnSeconds()
                local text
                if wait then
                    local left = wait - (now - st.goneAt)
                    text = (left > 0) and TF("Back in %s", FormatClock(left)) or T("Any moment")
                else
                    text = T("Respawning")
                end
                f.label:SetText(text)
                f.label:SetTextColor(0.8, 0.8, 0.8, 1)
                f.glow:Hide()
                f.icon:SetAlpha(0.35)
                ShowCarrierText(f, nil)
                f:ClearAllPoints()
                f:SetPoint("CENTER", canvas, "TOPLEFT", st.lastHome.x * w, -(st.lastHome.y * h))
                f:Show()
            elseif f then
                f:Hide()
            end
        end
    end

    -- ========== Carts and moving objectives ==========
    -- Same two sources Blizzard's own map uses: battleground "vehicles" (the
    -- Silvershard Mines carts, Isle of Conquest siege engines) and vignettes
    -- (other objectives the game pins on the map). Blizzard swaps the icon
    -- when control changes, so the icon itself shows who has it. When the icon
    -- name says which team, it also gets the blue or red ring.

    local objFrames = {}

    local function GetObjFrame(i)
        local o = objFrames[i]
        if o then return o end
        o = CreateFrame("Frame", nil, objLayer)
        o:SetSize(20, 20)
        o.icon = o:CreateTexture(nil, "ARTWORK")
        o.icon:SetPoint("CENTER")
        o.icon:SetSize(20, 20)
        o.ring = MakeRing(o, 13, 1.5)
        o.ring:Hide()
        o:EnableMouse(false)
        o:Hide()
        objFrames[i] = o
        return o
    end

    local function AtlasTeam(atlas)
        local lower = string.lower(atlas)
        -- "blue" and "red" only as whole words, so names like "shredder" don't count
        if string.find(lower, "alliance", 1, true) or string.find(lower, "%f[%a]blue%f[%A]") then return "Alliance" end
        if string.find(lower, "horde", 1, true) or string.find(lower, "%f[%a]red%f[%A]") then return "Horde" end
        return nil
    end

    local function HideObjects(from)
        for i = from or 1, #objFrames do objFrames[i]:Hide() end
    end

    local function PlaceObject(n, x, y, atlas, facing, name, size)
        local o = GetObjFrame(n)
        local okA, result = pcall(o.icon.SetAtlas, o.icon, atlas)
        if not okA or result == false then return false end
        o.icon:SetSize(size, size)
        if type(facing) == "number" and not IsSecret(facing) then
            pcall(o.icon.SetRotation, o.icon, facing)
        else
            pcall(o.icon.SetRotation, o.icon, 0)
        end
        o.team = AtlasTeam(atlas)
        local rgb = o.team and ({ Alliance = { 0.2, 0.55, 1 }, Horde = { 1, 0.2, 0.2 } })[o.team]
        if rgb then
            o.ring:SetVertexColor(rgb[1], rgb[2], rgb[3], 1)
            o.ring:Show()
        else
            o.ring:Hide()
        end
        o.label = (type(name) == "string" and not IsSecret(name) and name ~= "") and name or nil
        local w, h = canvas:GetWidth(), canvas:GetHeight()
        o:ClearAllPoints()
        o:SetPoint("CENTER", canvas, "TOPLEFT", x * w, -(y * h))
        o:Show()
        return true
    end

    local function RefreshObjects()
        local d = DB()
        if (d and d.showObjectives == false) or not currentMapID or not artW or not IsInBattleground() then
            HideObjects()
            return
        end
        local n = 0

        -- Battleground vehicles
        if C_PvP and C_PvP.GetBattlefieldVehicles then
            local ok, list = pcall(C_PvP.GetBattlefieldVehicles, currentMapID)
            if ok and type(list) == "table" then
                for _, v in ipairs(list) do
                    if type(v) == "table" and type(v.x) == "number" and type(v.y) == "number"
                        and not IsSecret(v.x) and not IsSecret(v.y)
                        and v.isAlive and not v.isPlayer and type(v.atlas) == "string" and not IsSecret(v.atlas) then
                        local size = 20
                        if type(v.textureWidth) == "number" and not IsSecret(v.textureWidth) and v.textureWidth > 0 then
                            size = math.max(14, math.min(28, v.textureWidth * 0.8))
                        end
                        if PlaceObject(n + 1, v.x, v.y, v.atlas, v.facing, v.name, size) then
                            n = n + 1
                            if previewMap.SaveCart then previewMap.SaveCart(currentMapID, n, v.x, v.y) end
                        end
                    end
                end
            end
        end

        -- Vignettes the game shows on its map
        if C_VignetteInfo and C_VignetteInfo.GetVignettes and C_VignetteInfo.GetVignetteInfo and C_VignetteInfo.GetVignettePosition then
            local ok, guids = pcall(C_VignetteInfo.GetVignettes)
            if ok and type(guids) == "table" then
                for _, guid in ipairs(guids) do
                    if not IsSecret(guid) and guid ~= nil then
                        local okI, info = pcall(C_VignetteInfo.GetVignetteInfo, guid)
                        if okI and type(info) == "table" and info.onWorldMap
                            and type(info.atlasName) == "string" and not IsSecret(info.atlasName) and info.atlasName ~= "" then
                            local okP, pos, facing = pcall(C_VignetteInfo.GetVignettePosition, guid, currentMapID)
                            if okP and pos and pos.GetXY then
                                local okXY, x, y = pcall(pos.GetXY, pos)
                                if okXY and type(x) == "number" and type(y) == "number" and not IsSecret(x) and not IsSecret(y) then
                                    if PlaceObject(n + 1, x, y, info.atlasName, facing, info.name, 18) then n = n + 1 end
                                end
                            end
                        end
                    end
                end
            end
        end

        HideObjects(n + 1)
    end

    -- ========== Team dots ==========

    local function RefreshDots()
        if not dotsAvailable or not currentMapID then return end
        if previewMap.on then
            -- The preview draws its own pretend team, so the real layers stay empty
            for _, f in pairs(dotLayers) do
                pcall(f.ClearUnits, f)
                pcall(f.FinalizeUnits, f)
            end
            return
        end
        local d = DB()
        local showHealers = not d or d.showHealers ~= false
        local now = GetTime()
        for _, f in pairs(dotLayers) do
            pcall(f.SetUiMapID, f, currentMapID)
            pcall(f.ClearUnits, f)
        end
        local hoverUnits = {}
        local ringAlpha = Pulse(now)
        for _, unit in ipairs(GroupUnits()) do
            if UnitExists(unit) then
                local isMe = UnitIsUnit(unit, "player")
                local size = isMe and PLAYER_DOT or DOT
                local r, g, b
                if isMe then r, g, b = 1, 0.82, 0 else r, g, b = ClassRGB(unit) end

                -- Pulsing ring around a teammate who just called from a spot with no base
                if next(callerRings) then
                    local okName, name = pcall(UnitName, unit)
                    local ring = okName and callerRings[ShortName(name) or ""]
                    if ring then
                        local k = KINDS[ring.kind]
                        pcall(dotLayers.caller.AddUnit, dotLayers.caller, unit, DISC, CALLER_RING, CALLER_RING, k.r, k.g, k.b, ringAlpha * 0.7, 0, false)
                    end
                end
                if showHealers and not isMe and IsHealer(unit) then
                    pcall(dotLayers.healer.AddUnit, dotLayers.healer, unit, DISC, HEALER_RING, HEALER_RING, 0.2, 1, 0.2, 1, 0, false)
                end
                pcall(dotLayers.shadow.AddUnit, dotLayers.shadow, unit, DISC, size + 3, size + 3, 0, 0, 0, 0.85, 0, false)
                -- Teammates' class dots are drawn by the mouse layer itself, so the
                -- game can tell which ones are under the cursor. Your own dot
                -- stays on the normal layer (no tooltip needed for yourself).
                if hoverIsUnitFrame and not isMe then
                    hoverUnits[#hoverUnits + 1] = { unit, size, r, g, b }
                else
                    pcall(dotLayers.dots.AddUnit, dotLayers.dots, unit, DISC, size, size, r, g, b, 1, 1, false)
                end
                if isMe then
                    pcall(dotLayers.arrow.AddUnit, dotLayers.arrow, unit, ARROW, 22, 22, 1, 1, 1, 1, 2, true)
                end
            end
        end
        for _, f in pairs(dotLayers) do pcall(f.FinalizeUnits, f) end
        -- The mouse layer is only rebuilt when its units change. The game
        -- tracks the dots' positions by itself, and clearing the layer every
        -- tick also wipes its record of which dot is under the cursor (that's
        -- how Blizzard's own map does it: a full rebuild only on changes).
        if hoverIsUnitFrame then
            local parts = { tostring(currentMapID) }
            for _, e in ipairs(hoverUnits) do
                parts[#parts + 1] = string.format("%s:%d:%.2f:%.2f:%.2f", e[1], e[2], e[3], e[4], e[5])
            end
            local sig = table.concat(parts, "|")
            if sig ~= hoverSignature then
                hoverSignature = sig
                pcall(hover.SetUiMapID, hover, currentMapID)
                pcall(hover.ClearUnits, hover)
                for _, e in ipairs(hoverUnits) do
                    pcall(hover.AddUnit, hover, e[1], DISC, e[2], e[2], e[3], e[4], e[5], 1, 1, false)
                end
                pcall(hover.FinalizeUnits, hover)
            end
        end
    end

    -- ========== Base icons ==========

    local function GetPOIFrame(i)
        local p = poiFrames[i]
        if p then return p end
        p = CreateFrame("Frame", nil, poiLayer)
        p:SetSize(22, 22)
        -- Team color ring behind the icon: blue Alliance, red Horde, pulsing while assaulted
        p.ring = MakeRing(p, 13, 1.5)
        p.ring:Hide()
        p.icon = p:CreateTexture(nil, "ARTWORK")
        p.icon:SetAllPoints(p)
        p.timer = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        p.timer:SetPoint("LEFT", p, "RIGHT", 4, 0)
        p.timer:SetTextColor(1, 0.82, 0, 1)
        p.name = p:CreateFontString(nil, "OVERLAY")
        p.name:SetFontObject(baseNameFont)
        p.name:SetPoint("TOP", p, "BOTTOM", 0, -3)
        p.name:SetTextColor(0.95, 0.95, 0.9, 0.95)
        p:EnableMouse(false)
        poiFrames[i] = p
        return p
    end

    -- The atlas Blizzard draws for a base: its atlas name with the texture kit
    -- in front when the base has one (that's how the game's own map builds it)
    local function FullAtlas(info)
        local atlas = info.atlasName
        if type(atlas) ~= "string" or IsSecret(atlas) or atlas == "" then return nil end
        local kit = info.uiTextureKit
        if type(kit) == "string" and not IsSecret(kit) and kit ~= "" then
            atlas = kit .. "-" .. atlas
        end
        return atlas
    end

    -- The shared POI sheet has a different order for the Deepwind icons.
    -- Each group starts with Alliance held, Horde held, neutral, then
    -- Alliance assault and Horde assault. Decode these before learned
    -- neutral values or the classic five-icon rule. Names may be localized.

    local function BaseOwner(info)
        local atlas = FullAtlas(info)
        if type(atlas) == "string" and not IsSecret(atlas) and atlas ~= "" then
            local lower = string.lower(atlas)
            local team = (string.find(lower, "alliance", 1, true) and "Alliance")
                or (string.find(lower, "horde", 1, true) and "Horde") or nil
            -- Eye of the Storm names its tower icons by side, like its score
            -- widget: eots_capPts-leftIcon3-state2 is the Alliance (left),
            -- eots_capPts-rightIcon3-state2 the Horde (right)
            if not team and string.find(lower, "cappts", 1, true) then
                team = (string.find(lower, "-left", 1, true) and "Alliance")
                    or (string.find(lower, "-right", 1, true) and "Horde") or nil
            end
            if team then
                local assault = string.find(lower, "assault", 1, true) or string.find(lower, "contest", 1, true)
                    or string.find(lower, "capturing", 1, true) or string.find(lower, "progress", 1, true)
                return team, assault and true or false
            end
        end
        local index = info.textureIndex
        if type(index) == "number" and not IsSecret(index) and index >= 6 then
            if index >= 205 and index <= 219 then
                -- Market 205-209, Ruins 210-214, Shrine 215-219.
                local state = (index - 205) % 5
                if state == 2 then return nil, false end
                local alliance = state == 0 or state == 3
                return alliance and "Alliance" or "Horde", state >= 3
            end
            local step = (index - 1) % 5
            do
                local mapKey = currentMapID or GetMapID()
                local g = addonNamespace.DB and addonNamespace.DB.global
                local known = mapKey and g and g.poiNeutral and g.poiNeutral[mapKey]
                if known and known[index] then return nil, false end
            end
            -- Maps number their icons differently (Deepwind Gorge's mines), so
            -- an icon that reads as "being captured" before the gates open is
            -- really a neutral one: remember that for this map and trust it
            if step == 1 or step == 3 then
                local mapKey = currentMapID or GetMapID()
                local g = addonNamespace.DB and addonNamespace.DB.global
                if mapKey and g then
                    g.poiNeutral = g.poiNeutral or {}
                    local known = g.poiNeutral[mapKey]
                    if known and known[index] then return nil, false end
                    if BGMap.MatchStarted and not BGMap.MatchStarted() then
                        g.poiNeutral[mapKey] = known or {}
                        g.poiNeutral[mapKey][index] = true
                        return nil, false
                    end
                end
            end
            if step == 1 then return "Alliance", true end
            if step == 2 then return "Alliance", false end
            if step == 3 then return "Horde", true end
            if step == 4 then return "Horde", false end
        end
        return nil, false
    end

    local TEAM_RGB = { Alliance = { 0.2, 0.55, 1 }, Horde = { 1, 0.2, 0.2 } }

    local function AnimatePOIs(now)
        for _, p in ipairs(poiFrames) do
            if p:IsShown() and p.ring:IsShown() then
                if p.assaulted then
                    p.ring:SetAlpha(0.35 + 0.65 * Pulse(now, 1))
                else
                    p.ring:SetAlpha(1)
                end
            end
        end
    end

    local function RefreshPOIs()
        for _, p in ipairs(poiFrames) do p:Hide() end
        BuildIndex()
        local d = DB()
        if not currentMapID or not artW or (d and d.showBases == false) then return end

        local w, h = canvas:GetWidth(), canvas:GetHeight()
        local n = 0
        for _, base in ipairs(bases) do
            local info = base.info
            n = n + 1
            local p = GetPOIFrame(n)
            local shown = false
            p.icon:SetVertexColor(1, 1, 1, 1)
            -- Same lookup Blizzard's map uses: atlas (with its texture kit
            -- prefix) first, then the classic POI icon sheet
            local atlas = FullAtlas(info)
            if atlas then
                local okA, result = pcall(p.icon.SetAtlas, p.icon, atlas)
                shown = okA and result ~= false
            end
            local index = info.textureIndex
            if not shown and type(index) == "number" and not IsSecret(index) then
                local getCoords = (C_Minimap and C_Minimap.GetPOITextureCoords) or GetPOITextureCoords
                if getCoords then
                    local okC, x1, x2, y1, y2 = pcall(getCoords, index)
                    if okC and type(x1) == "number" then
                        p.icon:SetTexture(POI_SHEET)
                        p.icon:SetTexCoord(x1, x2, y1, y2)
                        shown = true
                    end
                end
            end
            -- Never drop a base just because its icon can't be drawn
            if not shown then
                p.icon:SetTexture(DISC)
                p.icon:SetTexCoord(0, 1, 0, 1)
                p.icon:SetVertexColor(0.85, 0.85, 0.85, 0.9)
                shown = true
            end
            if shown then
                p.label = base.name
                p.name:SetText((d == nil or d.showBaseNames ~= false) and base.name or "")
                p.team, p.assaulted = BaseOwner(info)
                local rgb = p.team and TEAM_RGB[p.team]
                if rgb then
                    p.ring:SetVertexColor(rgb[1], rgb[2], rgb[3], 1)
                    p.ring:Show()
                else
                    p.ring:Hide()
                end
                p.secondsLeft = nil
                if base.previewLeft then
                    p.secondsLeft = base.previewLeft
                    -- Pretend bases have no game icon, so tint the disc in the team color
                    if rgb then p.icon:SetVertexColor(rgb[1] * 0.8, rgb[2] * 0.8, rgb[3] * 0.8, 1) end
                elseif base.preview then
                    if rgb then p.icon:SetVertexColor(rgb[1] * 0.8, rgb[2] * 0.8, rgb[3] * 0.8, 1) end
                elseif C_AreaPoiInfo.GetAreaPOISecondsLeft then
                    local okS, left = pcall(C_AreaPoiInfo.GetAreaPOISecondsLeft, base.poiID)
                    if okS and type(left) == "number" and not IsSecret(left) and left > 0 then
                        p.secondsLeft = left
                    end
                end
                p.timer:SetText(p.secondsLeft and FormatSeconds(p.secondsLeft) or "")
                p:ClearAllPoints()
                p:SetPoint("CENTER", canvas, "TOPLEFT", base.x * w, -(base.y * h))
                p:Show()
            else
                n = n - 1
            end
        end
    end

    -- ========== Base under attack alerts ==========
    -- Runs once a second in battlegrounds whether or not the map is open.
    -- Watches each base's owner from the icon Blizzard draws for it, and warns
    -- when the enemy starts taking one. The first look at a base never alerts,
    -- so zoning in doesn't spam you.

    local baseStates = {}      -- poiID -> { team, assaulted }
    local baseAlertTime = {}   -- poiID -> last alert time
    local BASE_ALERT_COOLDOWN = 10

    function BGMap.ScanAlerts()
        if not (addonNamespace.IncDB and addonNamespace.IncDB.baseAlerts) or not IsInBattleground() then return end
        BuildIndex()
        -- Use the same battleground side as the Tactical Grid.
        local core = addonNamespace.Core
        local myFaction = core and core.MyTeamName and core.MyTeamName() or UnitFactionGroup("player")
        if myFaction ~= "Alliance" and myFaction ~= "Horde" then return end
        local now = GetTime()
        for _, base in ipairs(bases) do
            if base.name and base.info then
                local team, assaulted = BaseOwner(base.info)
                local prev = baseStates[base.poiID]
                -- owner: the last team that held it, kept through a neutral moment
                local owner = (team and not assaulted) and team or (prev and prev.owner) or nil
                baseStates[base.poiID] = { team = team, assaulted = assaulted, owner = owner }
                -- New assault by the other team
                if prev and team and assaulted and team ~= myFaction
                    and not (prev.assaulted and prev.team == team) then
                    local wasOurs = (prev.team == myFaction and not prev.assaulted)
                    if (not addonNamespace.IncDB.baseAlertsOnlyOurs or wasOurs)
                        and not (baseAlertTime[base.poiID] and now - baseAlertTime[base.poiID] < BASE_ALERT_COOLDOWN) then
                        baseAlertTime[base.poiID] = now
                        LocalAlert(TF("%s is being taken by %s!", base.name, T(team)), 1, 0.25, 0.25,
                            addonNamespace.IncDB.baseAlertSound and (SOUNDKIT.RAID_WARNING or 8959) or nil)
                    end
                end
                -- Changed hands with no contested stage seen (Eye of the Storm
                -- towers, or an assault that happened between looks)
                if prev and team and not assaulted and not prev.assaulted and prev.team ~= team
                    and team ~= myFaction then
                    local wasOurs = (prev.owner == myFaction)
                    if (not addonNamespace.IncDB.baseAlertsOnlyOurs or wasOurs)
                        and not (baseAlertTime[base.poiID] and now - baseAlertTime[base.poiID] < BASE_ALERT_COOLDOWN) then
                        baseAlertTime[base.poiID] = now
                        LocalAlert((wasOurs and TF("%s lost to the %s!", base.name, T(team))) or TF("%s took %s!", T(team), base.name), 1, 0.25, 0.25,
                            addonNamespace.IncDB.baseAlertSound and (SOUNDKIT.RAID_WARNING or 8959) or nil)
                    end
                end
            end
        end
    end

    function BGMap.ResetAlerts()
        wipe(baseStates)
        wipe(baseAlertTime)
    end

    -- Number of named bases on the current map (for the "hold N to win" readout)
    function BGMap.BaseCount()
        BuildIndex()
        local n = 0
        for _, base in ipairs(bases) do
            if base.name then n = n + 1 end
        end
        return n
    end

    -- Every named base on the current map with who holds it, whether it is
    -- being taken, and the seconds left on the capture when the game shares
    -- them. Used by the Tactical Grid to show captures on its rows.
    -- /inc debug: what the game reports for each base, for working out a
    -- map's icons. Prints to chat only; nothing is sent.
    function BGMap.DebugBases()
        BuildIndex(true)
        local mapKey = currentMapID or GetMapID()
        local okD, dur = pcall(function() return C_PvP and C_PvP.GetActiveMatchDuration and C_PvP.GetActiveMatchDuration() end)
        print(CHAT_TAG .. "Map " .. tostring(mapKey) .. ", match time " .. tostring(okD and dur or "?") .. ", bases " .. #bases)
        local g = addonNamespace.DB and addonNamespace.DB.global
        local learned = g and g.poiNeutral and mapKey and g.poiNeutral[mapKey]
        if learned then
            local list = {}
            for idx in pairs(learned) do list[#list + 1] = tostring(idx) end
            print(CHAT_TAG .. "Icons learned as neutral here: " .. table.concat(list, ", "))
        end
        for _, base in ipairs(bases) do
            local info = base.info or {}
            local left
            if C_AreaPoiInfo.GetAreaPOISecondsLeft then
                local ok, v = pcall(C_AreaPoiInfo.GetAreaPOISecondsLeft, base.poiID)
                if ok and not IsSecret(v) then left = v end
            end
            local team, assaulted = BaseOwner(info)
            print(string.format("  %s  poi %s  icon %s  atlas %s  kit %s  left %s  reads %s%s",
                tostring(base.name), tostring(base.poiID), tostring(info.textureIndex), tostring(FullAtlas(info) or info.atlasName),
                tostring(info.uiTextureKit), tostring(left), tostring(team or "neutral"), assaulted and " (capturing)" or ""))
        end
    end

    -- True once the gates are open. Nothing can be captured before then.
    function BGMap.MatchStarted()
        if not (C_PvP and C_PvP.GetActiveMatchDuration) then return true end
        local ok, d = pcall(C_PvP.GetActiveMatchDuration)
        if not ok or type(d) ~= "number" or IsSecret(d) then return true end
        return d > 0
    end

    function BGMap.BaseStates()
        BuildIndex()
        local started = BGMap.MatchStarted()
        local out = {}
        -- Before the gates open, every base on the map reading as held by the
        -- same team means their icons are really neutral ones on this map
        -- (Alterac Valley starts with each side holding its own, so it never
        -- looks like this). Remember those icons as neutral.
        if not started then
            local first, same, count = nil, true, 0
            for _, base in ipairs(bases) do
                if base.name and base.info then
                    local team = BaseOwner(base.info)
                    count = count + 1
                    if not team then same = false
                    elseif first == nil then first = team
                    elseif team ~= first then same = false end
                end
            end
            local mapKey = currentMapID or GetMapID()
            local g = addonNamespace.DB and addonNamespace.DB.global
            if same and first and count >= 2 and mapKey and g then
                g.poiNeutral = g.poiNeutral or {}
                g.poiNeutral[mapKey] = g.poiNeutral[mapKey] or {}
                for _, base in ipairs(bases) do
                    local idx = base.info and base.info.textureIndex
                    if type(idx) == "number" and not IsSecret(idx) then g.poiNeutral[mapKey][idx] = true end
                end
            end
        end
        for _, base in ipairs(bases) do
            if base.name and base.info then
                local team, assaulted = BaseOwner(base.info)
                if not started then assaulted = false end
                local left
                if C_AreaPoiInfo.GetAreaPOISecondsLeft then
                    local ok, v = pcall(C_AreaPoiInfo.GetAreaPOISecondsLeft, base.poiID)
                    if ok and type(v) == "number" and not IsSecret(v) and v > 0 then left = v end
                end
                out[#out + 1] = { name = base.name, team = team, assaulted = assaulted, secondsLeft = left, x = base.x, y = base.y }
            end
        end
        return out
    end

    -- ========== Tooltips ==========

    local function CollectUnits(...)
        local found = {}
        for i = 1, select("#", ...) do
            local v = select(i, ...)
            if type(v) == "string" then
                found[#found + 1] = v
            elseif type(v) == "table" then
                for k, item in pairs(v) do
                    if type(item) == "string" then found[#found + 1] = item
                    elseif type(k) == "string" and item then found[#found + 1] = k
                    elseif type(item) == "table" and type(item.unit) == "string" then found[#found + 1] = item.unit end
                end
            end
        end
        return found
    end

    local function UpdateHoverTooltip()
        local now = GetTime()
        local layer = hoverIsUnitFrame and hover or dotLayers.dots
        local results = { false }
        if layer and type(layer.GetMouseOverUnits) == "function" then
            results = { pcall(layer.GetMouseOverUnits, layer) }
        end
        if not results[1] then results = { true } end
        local units = CollectUnits(select(2, unpack(results)))

        local base, call
        for _, p in ipairs(poiFrames) do
            if p:IsShown() and p.label and p:IsMouseOver() then base = p break end
        end
        for _, c in pairs(calls) do
            if c:IsShown() and c:IsMouseOver() then call = c break end
        end
        local mark
        for _, m in ipairs(marks) do
            if m:IsShown() and m:IsMouseOver() then mark = m break end
        end
        local obj
        for _, o in ipairs(objFrames) do
            if o:IsShown() and o.label and o:IsMouseOver() then obj = o break end
        end
        local flag
        for _, f in ipairs(flagFrames) do
            if f:IsShown() and f:IsMouseOver() then flag = f break end
        end

        if #units == 0 and not base and not call and not mark and not flag and not obj then
            if GameTooltip:GetOwner() == hover then GameTooltip:Hide() end
            return
        end
        GameTooltip:SetOwner(hover, "ANCHOR_CURSOR")
        if base then
            GameTooltip:AddLine(base.label, 1, 1, 1)
            if base.team then
                local rgb = TEAM_RGB[base.team]
                GameTooltip:AddLine((base.assaulted and TF("Being taken by %s", T(base.team))) or TF("Held by %s", T(base.team)), rgb[1], rgb[2], rgb[3])
            end
            if base.secondsLeft and base.secondsLeft > 0 then
                GameTooltip:AddLine(TF("Captured in %s", FormatSeconds(base.secondsLeft)), 1, 0.82, 0)
            end
        end
        if call then
            local k = KINDS[call.kind]
            local line = k.desc
            if call.caller then line = line .. TF(", called by %s", call.caller) end
            GameTooltip:AddLine(line .. " " .. TF("(%ds ago)", math.floor(now - call.started)), k.r, k.g, k.b)
        end
        if obj then
            GameTooltip:AddLine(obj.label, 1, 1, 1)
            if obj.team then
                local c = obj.team == "Alliance" and { 0.2, 0.55, 1 } or { 1, 0.2, 0.2 }
                GameTooltip:AddLine(TF("Controlled by %s", T(obj.team)), c[1], c[2], c[3])
            end
        end
        if flag then
            local name = (flag.owner == "ally" and T("Alliance flag")) or (flag.owner == "horde" and T("Horde flag")) or T("Objective")
            if flag.single and flag.ours == true and flag.away then
                GameTooltip:AddLine(T("Your team has the objective"), 0.2, 1, 0.3)
            elseif flag.single and flag.ours == false and flag.away then
                GameTooltip:AddLine(T("The enemy has the objective"), 1, 0.3, 0.3)
            elseif flag.ours == true and flag.away then
                GameTooltip:AddLine(TF("Your flag carrier (%s)", name), 0.2, 1, 0.3)
            elseif flag.ours == false and flag.away then
                GameTooltip:AddLine(TF("Enemy flag carrier (%s)", name), 1, 0.3, 0.3)
            elseif flag.away then
                GameTooltip:AddLine(TF("%s taken", name), 1, 0.82, 0)
            else
                GameTooltip:AddLine(TF("%s at its spawn", name), 1, 1, 1)
            end
            if flag.away then
                GameTooltip:AddLine(T("Carried, or dropped on the ground"), 0.7, 0.7, 0.7)
            end
        end
        if mark then
            GameTooltip:AddLine(T("Enemies here") .. (mark.who and TF(", marked by %s", mark.who) or "")
                .. " " .. TF("(%ds ago)", math.floor(now - mark.started)), 1, 0.3, 0.3)
            GameTooltip:AddLine(T("Right click, or use Remove, to take it off"), 0.7, 0.7, 0.7)
        end
        for _, unit in ipairs(units) do
            pcall(function()
                local r, g, b = ClassRGB(unit)
                local name = UnitName(unit)
                if not IsSecret(name) and name then GameTooltip:AddLine(name, r, g, b) end
            end)
        end
        GameTooltip:Show()
    end

    hover:SetScript("OnEnter", function() hovering = true end)
    hover:SetScript("OnLeave", function()
        hovering = false
        if GameTooltip:GetOwner() == hover then GameTooltip:Hide() end
    end)

    -- ========== Calls made with your own buttons ==========
    -- Hooked after the click, so the secure send has already happened. The
    -- macro text is read back to see exactly which base the call named.

    local lastOwn = { kind = nil, text = nil, time = 0 }

    local function OwnCall(kind, macrotext, fromPicker)
        if type(macrotext) ~= "string" or macrotext == "" then return end
        if string.find(macrotext, "^/run") then return end   -- combat warning, nothing was sent
        local now = GetTime()
        -- Buttons see both press and release; only count one
        if lastOwn.kind == kind and lastOwn.text == macrotext and now - lastOwn.time < 0.5 then return end
        lastOwn.kind, lastOwn.text, lastOwn.time = kind, macrotext, now

        local body = string.gsub(macrotext, "^/%S+%s+", "")
        local base = BaseInText(body)
        local me = MyName()
        if base then
            ShowCall(base, kind, me)
            Broadcast(string.format("C~%s~%d~%.3f~%.3f", kind, currentMapID or GetMapID() or 0, base.x, base.y))
        elseif not fromPicker then
            -- Standing somewhere that isn't a base: ring your own dot instead
            ShowCallerRing(me, kind)
            Broadcast("U~" .. kind)
        end
    end

    for name, kind in pairs(KIND_BY_BUTTON) do
        local b = _G[name]
        if b then
            b:HookScript("PostClick", function(self, mouse)
                if mouse == "RightButton" then return end   -- right click opens the base picker
                OwnCall(kind, self:GetAttribute("macrotext"), false)
            end)
        end
    end

    local pickerFrame = _G["IncCalloutBasePicker"]
    for i = 1, 8 do
        local b = _G["IncCalloutPick" .. i]
        if b and pickerFrame then
            b:HookScript("PostClick", function(self)
                local caller = pickerFrame:GetAttribute("caller")
                local kind = caller and KIND_BY_BUTTON[caller]
                if kind then OwnCall(kind, self:GetAttribute("macrotext"), true) end
            end)
        end
    end

    -- ========== Calls typed in chat ==========

    local KIND_WORDS = {
        zerg = "ZERG",
        clear = "CLEAR", clr = "CLEAR", safe = "CLEAR", cleared = "CLEAR",
        more = "MORE", help = "MORE", backup = "MORE",
        heal = "HEALS", heals = "HEALS", healer = "HEALS", healers = "HEALS",
        inc = "INC", incoming = "INC", incs = "INC",
    }

    -- Returns base, kind for short calls naming exactly one base, else nil
    local function ParseTyped(msg)
        if type(msg) ~= "string" or IsSecret(msg) or #msg > 80 then return nil end
        if string.find(msg, "?", 1, true) then return nil end
        BuildIndex()
        if #bases == 0 then return nil end

        local text = string.lower(msg)
        text = string.gsub(text, "|c%x%x%x%x%x%x%x%x", "")
        text = string.gsub(text, "|r", "")
        text = string.gsub(text, "|h.-|h.-|h", " ")
        text = string.gsub(text, "|t.-|t", " ")
        text = string.gsub(text, "|a.-|a", " ")
        text = string.gsub(text, "%[incoming%-bg%]", " ")
        -- "3lh" -> "3 lh", "lh3" -> "lh 3"
        text = string.gsub(text, "(%d%+?)(%a)", "%1 %2")
        text = string.gsub(text, "(%a)(%d)", "%1 %2")

        -- Full names first ("blood elf tower", "lumber mill")
        local found, foundCount = nil, 0
        local fullHit = {}
        for _, base in ipairs(bases) do
            if base.name then
                for _, name in ipairs({ base.lower, base.englower }) do
                    if #name >= 3 and string.find(text, name, 1, true) then fullHit[base] = true end
                end
            end
        end
        for base in pairs(fullHit) do found = base; foundCount = foundCount + 1 end

        local count, kind
        local wordBases = {}
        for word in string.gmatch(text, "[%w%+']+") do
            local number, plus = string.match(word, "^(%d+)(%+?)$")
            if number then
                number = tonumber(number)
                if number >= 1 and number <= 40 then
                    count = number >= 8 and "8+" or tostring(number)
                end
            else
                local base = aliases[word]
                if base then wordBases[base] = true end
                local k = KIND_WORDS[word]
                if k and (not kind or k == "CLEAR") then kind = k end
            end
        end

        if foundCount == 0 then
            for base in pairs(wordBases) do found = base; foundCount = foundCount + 1 end
        end
        if foundCount ~= 1 then return nil end

        if kind == "CLEAR" and not count then return found, "CLEAR" end
        if count then return found, count end
        if kind and kind ~= "CLEAR" then return found, kind end
        return nil
    end

    -- ========== Visibility ==========

    local function ShouldShow()
        local d = DB()
        if not d then return false end
        if manualShow then return true end
        if closedThisBG or not d.enabled then return false end
        return IsInBattleground()
    end

    local function SavePosition()
        local d = DB()
        if not d then return end
        local point, _, relPoint, x, y = frame:GetPoint(1)
        d.point = { point, relPoint, x, y }
    end

    local function RestorePosition()
        local d = DB()
        frame:ClearAllPoints()
        if d and type(d.point) == "table" and d.point[1] then
            frame:SetPoint(d.point[1], UIParent, d.point[2], d.point[3], d.point[4])
        else
            frame:SetPoint("CENTER", UIParent, "CENTER", 300, 0)
        end
    end

    local function ClearAllCalls()
        for _, c in pairs(calls) do c:Hide() end
        wipe(callerRings)
        wipe(lastCall)
        ClearMarks()
    end

    -- ========== Preview ==========
    -- /incmap preview (or Preview Map in the options) opens the map on a
    -- pretend match, so players can see what it does without queueing:
    --   Arathi Basin       bases changing hands, capture countdowns, calls
    --   Warsong Gulch      flag carriers with held timers, a capture, the
    --                      respawn countdown, a dropped flag
    --   Silvershard Mines  carts rolling along their tracks
    -- Each has a moving team, a healer ring and an enemy marker. Nothing is
    -- sent; clicking the map in Mark mode drops a marker only you see.
    -- Real base spots, flag homes and cart tracks are saved as you play, and
    -- the preview uses them over its built in ones.
    -- Its own function, so its locals don't count toward this one's 200.
    ;(function()
        local SCENES = {
            {
                key = "ab", name = "Arathi Basin", what = T("Bases and capture timers"),
                maps = { 1366, 1461, 93 },
                bases = {
                    { name = "Stables",     x = 0.378, y = 0.294 },
                    { name = "Gold Mine",   x = 0.576, y = 0.309 },
                    { name = "Blacksmith",  x = 0.462, y = 0.451 },
                    { name = "Lumber Mill", x = 0.401, y = 0.560 },
                    { name = "Farm",        x = 0.561, y = 0.604 },
                },
            },
            {
                key = "wsg", name = "Warsong Gulch", what = T("Flags, carriers and respawn timers"),
                maps = { 1339, 1460, 92 },
                -- Alliance flag room to the north, Horde to the south
                flags = { ally = { x = 0.490, y = 0.150 }, horde = { x = 0.520, y = 0.860 } },
            },
            {
                key = "ssm", name = "Silvershard Mines", what = T("Carts on their tracks"),
                maps = { 423 },
                retailOnly = true,   -- not a WoW Forever battleground
                -- Three tracks out of the middle of the mine
                carts = {
                    { { x = 0.48, y = 0.42 }, { x = 0.40, y = 0.36 }, { x = 0.32, y = 0.30 }, { x = 0.26, y = 0.24 } },
                    { { x = 0.50, y = 0.44 }, { x = 0.58, y = 0.40 }, { x = 0.66, y = 0.36 }, { x = 0.72, y = 0.30 } },
                    { { x = 0.49, y = 0.47 }, { x = 0.50, y = 0.56 }, { x = 0.52, y = 0.66 }, { x = 0.54, y = 0.76 } },
                },
            },
        }
        -- Only the battlegrounds this game has
        if S.IS_FOREVER then
            for i = #SCENES, 1, -1 do
                if SCENES[i].retailOnly then table.remove(SCENES, i) end
            end
        end
        local SCENE_BY_KEY = {}
        for _, sc in ipairs(SCENES) do SCENE_BY_KEY[sc.key] = sc end
        SCENE_BY_KEY.bases, SCENE_BY_KEY.flags, SCENE_BY_KEY.flag, SCENE_BY_KEY.carts, SCENE_BY_KEY.cart =
            SCENE_BY_KEY.ab, SCENE_BY_KEY.wsg, SCENE_BY_KEY.wsg, SCENE_BY_KEY.ssm, SCENE_BY_KEY.ssm

        -- Arathi Basin: what each base is doing, by position in the list
        local CYCLE = 60
        local BASE_STATES = {
            function() return "Alliance" end,
            function() return "Horde" end,
            function(t) return "Horde", true, CYCLE - t end,         -- Blacksmith being taken
            function() return "Alliance" end,
            function(t) return "Alliance", true, (CYCLE / 2) - (t % (CYCLE / 2)) end,
        }
        local CALLS = {
            { base = 3, kind = "3" }, { base = 5, kind = "MORE" }, { base = 1, kind = "CLEAR" },
            { base = 2, kind = "ZERG" }, { base = 4, kind = "HEALS" },
        }
        -- Pretend teammates: class, which spot they hang around, healer
        local TEAM = {
            { "WARRIOR", 3 }, { "PALADIN", 3, true }, { "MAGE", 3 }, { "ROGUE", 2 },
            { "PRIEST", 5, true }, { "HUNTER", 5 }, { "DEATHKNIGHT", 1 }, { "DRUID", 4 },
            { "SHAMAN", 4 },
        }

        local function G() return addonNamespace.DB and addonNamespace.DB.global end
        local function Lerp(a, b, f) return { x = a.x + (b.x - a.x) * f, y = a.y + (b.y - a.y) * f } end
        -- A point part way along a list of points, f from 0 to 1
        local function AlongPath(path, f)
            if #path == 1 then return path[1] end
            f = math.max(0, math.min(1, f)) * (#path - 1)
            local i = math.min(#path - 1, math.floor(f) + 1)
            return Lerp(path[i], path[i + 1], f - (i - 1))
        end
        local function MyTeam()
            local f = UnitFactionGroup("player")
            return (f == "Horde") and "Horde" or "Alliance"
        end

        local layer = CreateFrame("Frame", nil, canvas)
        layer:SetAllPoints(canvas)
        layer:SetFrameLevel(canvas:GetFrameLevel() + 10)
        layer:Hide()

        local function Place(region, x, y)
            local w, h = canvas:GetWidth(), canvas:GetHeight()
            region:ClearAllPoints()
            region:SetPoint("CENTER", canvas, "TOPLEFT", x * w, -(y * h))
        end

        -- Team dots
        local dots = {}
        local function NewDot(size, r, g, b, healer)
            local d = {}
            d.shadow = layer:CreateTexture(nil, "BORDER")
            d.shadow:SetTexture(DISC)
            d.shadow:SetSize(size + 3, size + 3)
            d.shadow:SetVertexColor(0, 0, 0, 0.85)
            d.dot = layer:CreateTexture(nil, "ARTWORK")
            d.dot:SetTexture(DISC)
            d.dot:SetSize(size, size)
            d.dot:SetVertexColor(r, g, b, 1)
            if healer then
                d.ring = layer:CreateTexture(nil, "BACKGROUND")
                d.ring:SetTexture(DISC)
                d.ring:SetSize(HEALER_RING, HEALER_RING)
                d.ring:SetVertexColor(0.2, 1, 0.2, 1)
            end
            dots[#dots + 1] = d
            return d
        end
        for i, m in ipairs(TEAM) do
            local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[m[1]]
            local d = NewDot(DOT, c and c.r or 0.8, c and c.g or 0.8, c and c.b or 0.8, m[3])
            d.home, d.phase = m[2], i * 1.7
        end
        local me = NewDot(PLAYER_DOT, 1, 0.82, 0)
        me.arrow = layer:CreateTexture(nil, "OVERLAY")
        me.arrow:SetTexture(ARROW)
        me.arrow:SetSize(22, 22)

        -- Carts: a team colored disc with a ring and a label
        local cartFrames = {}
        local function GetCart(i)
            local c = cartFrames[i]
            if c then return c end
            c = CreateFrame("Frame", nil, layer)
            c:SetSize(20, 20)
            c:SetFrameLevel(layer:GetFrameLevel() + 2)
            c.icon = c:CreateTexture(nil, "ARTWORK")
            c.icon:SetAllPoints()
            c.icon:SetTexture(DISC)
            c.ring = MakeRing(c, 13, 1.5)
            c.label = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            c.label:SetPoint("TOP", c, "BOTTOM", 0, -1)
            c.label:SetShadowColor(0, 0, 0, 1)
            c.label:SetShadowOffset(1, -1)
            cartFrames[i] = c
            return c
        end
        local function HideCarts() for _, c in ipairs(cartFrames) do c:Hide() end end

        local note = layer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        note:SetPoint("BOTTOM", layer, "BOTTOM", 0, 4)
        note:SetShadowColor(0, 0, 0, 1)
        note:SetShadowOffset(1, -1)

        local function Scene() return previewMap.scene or SCENES[1] end

        -- ===== Saving real spots as you play =====
        function previewMap.Save(mapID, list)
            local g = G()
            if not (g and IsInBattleground() and mapID and #list > 0) or previewMap.on then return end
            g.mapBases = g.mapBases or {}
            local saved = g.mapBases[mapID]
            local named = 0
            for _, b in ipairs(list) do if b.name then named = named + 1 end end
            if named == 0 or (saved and #saved == named) then return end
            local out = {}
            for _, b in ipairs(list) do
                if b.name then out[#out + 1] = { name = b.name, x = b.x, y = b.y } end
            end
            g.mapBases[mapID] = out
        end

        function previewMap.SaveFlags(mapID, states, count)
            local g = G()
            if not (g and mapID and count == 2) then return end
            g.mapFlags = g.mapFlags or {}
            local saved = g.mapFlags[mapID] or {}
            for i = 1, count do
                local st = states[i]
                if st and st.present and not st.away and st.owner and type(st.x) == "number" then
                    saved[st.owner] = { x = st.x, y = st.y }
                end
            end
            if saved.ally or saved.horde then g.mapFlags[mapID] = saved end
        end

        local cartClock = {}
        function previewMap.SaveCart(mapID, i, x, y)
            local g = G()
            if not (g and mapID and i <= 3) or IsSecret(x) or IsSecret(y) then return end
            local now = GetTime()
            if cartClock[i] and now - cartClock[i] < 2 then return end
            cartClock[i] = now
            g.mapCarts = g.mapCarts or {}
            g.mapCarts[mapID] = g.mapCarts[mapID] or {}
            local path = g.mapCarts[mapID][i] or {}
            g.mapCarts[mapID][i] = path
            if #path >= 60 then return end
            local last = path[#path]
            if last and math.abs(last.x - x) + math.abs(last.y - y) < 0.01 then return end
            path[#path + 1] = { x = x, y = y }
        end

        -- ===== Where things go: game, then saved, then built in =====
        local function LiveBases(mapID)
            if not (C_AreaPoiInfo and C_AreaPoiInfo.GetAreaPOIForMap and C_AreaPoiInfo.GetAreaPOIInfo) then return nil end
            local ok, ids = pcall(C_AreaPoiInfo.GetAreaPOIForMap, mapID)
            if not ok or type(ids) ~= "table" or #ids < 3 then return nil end
            local out = {}
            for _, id in ipairs(ids) do
                local okI, info = pcall(C_AreaPoiInfo.GetAreaPOIInfo, mapID, id)
                if okI and type(info) == "table" and info.position and type(info.name) == "string"
                    and not IsSecret(info.name) and info.name ~= "" then
                    local okXY, x, y = pcall(info.position.GetXY, info.position)
                    if okXY and type(x) == "number" and not IsSecret(x) and not IsSecret(y) then
                        out[#out + 1] = { name = info.name, x = x, y = y }
                    end
                end
            end
            return (#out >= 3) and out or nil
        end

        local function SavedFor(sc, field, minCount)
            local g = G()
            local store = g and g[field]
            if not store then return nil end
            for _, id in ipairs(sc.maps) do
                local v = store[id]
                if v then
                    local n = 0
                    for _ in pairs(v) do n = n + 1 end
                    if n >= minCount then return v end
                end
            end
            return nil
        end

        local function Setup(sc, mapID)
            previewMap.spots = nil
            previewMap.flagHomes = nil
            previewMap.cartPaths = nil
            if sc.bases then
                previewMap.spots = LiveBases(mapID) or SavedFor(sc, "mapBases", 3) or sc.bases
            end
            if sc.flags then
                local saved = SavedFor(sc, "mapFlags", 2)
                previewMap.flagHomes = (saved and saved.ally and saved.horde) and saved or sc.flags
            end
            if sc.carts then
                local saved = SavedFor(sc, "mapCarts", 1)
                local paths = {}
                if saved then
                    for i = 1, 3 do
                        if saved[i] and #saved[i] >= 8 then paths[#paths + 1] = saved[i] end
                    end
                end
                previewMap.cartPaths = (#paths >= 1) and paths or sc.carts
            end
        end

        -- ===== Arathi Basin bases =====
        function previewMap.Bases(list, now)
            if not previewMap.spots then return end
            local t = (now - previewMap.start) % CYCLE
            for i, spot in ipairs(previewMap.spots) do
                local state = BASE_STATES[((i - 1) % #BASE_STATES) + 1]
                local team, assaulted, left = state(t)
                list[#list + 1] = {
                    name = spot.name, lower = string.lower(spot.name),
                    x = spot.x, y = spot.y,
                    key = string.format("%.3f:%.3f", spot.x, spot.y),
                    poiID = -i,
                    info = { atlasName = "IncPreview-" .. team .. (assaulted and "-assault" or "") },
                    preview = true,
                    previewLeft = assaulted and left or nil,
                }
            end
        end

        -- ===== Warsong Gulch flags =====
        -- A minute long loop:
        --   0 to 24   your carrier runs the enemy flag home (FC, held timer)
        --   24        capture: the enemy flag fades with "Back in 0:11"
        --   35 to 52  the enemy carrier takes your flag toward their base (EFC)
        --   52 to 60  they drop it in the middle (DROPPED), then it goes home
        local FLAG_CYCLE = 60
        function previewMap.Flags(states, now)
            local homes = previewMap.flagHomes
            wipe(states)
            if not homes then return 0 end
            local t = (now - previewMap.start) % FLAG_CYCLE
            local loopStart = now - t
            local mine = MyTeam()
            local ourOwner = (mine == "Alliance") and "ally" or "horde"
            local theirOwner = (ourOwner == "ally") and "horde" or "ally"
            local ourHome, theirHome = homes[ourOwner], homes[theirOwner]
            local mid = Lerp(ourHome, theirHome, 0.5)

            -- Slot 1: the enemy flag, which your team carries
            local theirs = { owner = theirOwner, ours = true, single = false }
            if t < 24 then
                local p = Lerp(theirHome, ourHome, t / 24)
                theirs.present, theirs.away, theirs.x, theirs.y = true, true, p.x, p.y
                theirs.awaySince = loopStart
                theirs.previewCarrier = { short = "Brakkus", class = "WARRIOR", friendly = true }
            elseif t < 35 then
                theirs.present, theirs.away = false, false
                theirs.goneAt, theirs.lastHome, theirs.previewWait = loopStart + 24, theirHome, 11
            else
                theirs.present, theirs.away, theirs.x, theirs.y = true, false, theirHome.x, theirHome.y
            end

            -- Slot 2: your flag, which the enemy takes
            local ours = { owner = ourOwner, ours = false, single = false }
            if t >= 35 and t < 60 then
                local f = math.min(1, (t - 35) / 17)
                local p = Lerp(ourHome, Lerp(ourHome, theirHome, 0.55), f)
                ours.present, ours.away, ours.x, ours.y = true, true, p.x, p.y
                ours.awaySince = loopStart + 35
                ours.previewCarrier = { short = "Zyreth", class = "DEMONHUNTER", friendly = false, dropped = (t >= 52) }
            else
                ours.present, ours.away, ours.x, ours.y = true, false, ourHome.x, ourHome.y
            end

            states[1], states[2] = theirs, ours
            -- Where the team hangs around: the runners, both flag rooms, the middle
            local carrierAt = theirs.away and { x = theirs.x, y = theirs.y } or mid
            local enemyAt = ours.away and { x = ours.x, y = ours.y } or mid
            previewMap.anchors = { carrierAt, ourHome, carrierAt, enemyAt, mid }
            return 2
        end

        -- ===== Silvershard Mines carts =====
        local CART_TEAMS = { "Alliance", "Horde", nil }
        local function DrawCarts(now)
            local paths = previewMap.cartPaths
            if not paths then HideCarts() return end
            local t = now - previewMap.start
            local anchors = {}
            for i, path in ipairs(paths) do
                -- Each cart rolls out over 40 seconds, then a new one starts
                local f = ((t + i * 11) % 40) / 40
                local p = AlongPath(path, f)
                local c = GetCart(i)
                local team = CART_TEAMS[((i - 1) % 3) + 1]
                local rgb = team and ({ Alliance = { 0.2, 0.55, 1 }, Horde = { 1, 0.2, 0.2 } })[team]
                if rgb then
                    c.icon:SetVertexColor(rgb[1], rgb[2], rgb[3], 1)
                    c.ring:SetVertexColor(rgb[1], rgb[2], rgb[3], 1)
                    c.ring:Show()
                    c.label:SetText(team == MyTeam() and T("Our cart") or T("Enemy cart"))
                else
                    c.icon:SetVertexColor(0.75, 0.75, 0.75, 1)
                    c.ring:Hide()
                    c.label:SetText(T("Cart"))
                end
                Place(c, p.x, p.y)
                c:Show()
                anchors[#anchors + 1] = p
            end
            for i = #paths + 1, #cartFrames do cartFrames[i]:Hide() end
            anchors[#anchors + 1] = paths[1] and paths[1][1] or { x = 0.5, y = 0.5 }
            previewMap.anchors = anchors
        end

        function previewMap.WinText()
            local sc = Scene()
            local t = GetTime() - previewMap.start
            if sc.key == "wsg" then
                local caps = (t % FLAG_CYCLE >= 24) and 2 or 1
                return string.format("|cff00aaff%s %d|r  |cffaaaaaavs|r  |cffff4444%s 1|r", T("Alliance"), caps, T("Horde"))
            end
            local left = 372 - (t % 300)
            return string.format("|cff00aaffAlliance wins in ~%d:%02d|r", math.floor(left / 60), math.floor(left) % 60)
        end

        local lastCall, lastMark = 0, 0
        function previewMap.Animate(now)
            local sc = Scene()
            local t = now - previewMap.start
            if sc.carts then DrawCarts(now) else HideCarts() end
            local anchors = previewMap.spots or previewMap.anchors
            if not anchors or #anchors == 0 then return end

            for _, d in ipairs(dots) do
                if d ~= me then
                    local spot = anchors[((d.home - 1) % #anchors) + 1]
                    local x = spot.x + 0.025 * math.cos(t * 0.6 + d.phase)
                    local y = spot.y + 0.02 * math.sin(t * 0.8 + d.phase)
                    Place(d.shadow, x, y)
                    Place(d.dot, x, y)
                    if d.ring then
                        Place(d.ring, x, y)
                        d.ring:SetAlpha(0.6 + 0.4 * Pulse(now))
                    end
                end
            end
            -- You run back and forth between two spots
            local a = anchors[math.min(#anchors, 4)]
            local b = anchors[math.min(#anchors, 3)]
            if a == b then b = anchors[1] end
            local f = 0.5 + 0.5 * math.sin(t * 0.25)
            local x, y = a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f
            Place(me.shadow, x, y)
            Place(me.dot, x, y)
            Place(me.arrow, x, y)
            local dir = (math.cos(t * 0.25) >= 0) and 1 or -1
            me.arrow:SetRotation(math.atan2(-(b.y - a.y) * dir, (b.x - a.x) * dir) - math.pi / 2)

            -- Arathi Basin: a teammate call every 4 seconds
            if sc.bases and now - lastCall >= 4 then
                lastCall = now
                local c = CALLS[(math.floor(t / 4) % #CALLS) + 1]
                BuildIndex()
                local base = bases[c.base]
                if base then ShowCall(base, c.kind, "Teammate") end
            end
            -- Every map: an enemy marker every 9 seconds
            if now - lastMark >= 9 then
                lastMark = now
                local spot = anchors[2] or anchors[1]
                ShowMark(spot.x + 0.06, spot.y + 0.08, "Kaelen", false)
            end
        end

        local function PickMap(sc)
            for _, id in ipairs(sc.maps) do
                local ok, layers = pcall(C_Map.GetMapArtLayers, id)
                if ok and type(layers) == "table" and layers[1] then return id end
            end
            return nil
        end

        function BGMap.IsPreview() return previewMap.on end
        function BGMap.PreviewScene() return previewMap.on and Scene().key or nil end

        -- For the options: { key, name, what } for each preview battleground
        function BGMap.PreviewScenes()
            local out = {}
            for _, sc in ipairs(SCENES) do out[#out + 1] = { key = sc.key, name = sc.name, what = sc.what } end
            return out
        end

        local function StopPreview()
            previewMap.on = false
            layer:Hide()
            HideCarts()
            ClearAllCalls()
            BGMap.ResetFlags()
            previewMap.anchors = nil
            currentMapID = nil
            BuildIndex(true)
        end

        -- BGMap.Preview()            toggle, on the last picked battleground
        -- BGMap.Preview(true, "wsg") open (or switch to) one battleground
        -- BGMap.Preview(false)       close
        function BGMap.Preview(on, key)
            if on == nil then on = not previewMap.on end
            if not on then
                if not previewMap.on then return end
                StopPreview()
                manualShow = false
                BGMap.Update()
                return
            end
            if IsInBattleground() then
                print(CHAT_TAG .. T("The map preview is for outside battlegrounds. Your real map is already up."))
                return
            end
            local d = DB()
            key = key or (d and d.previewScene) or "ab"
            local sc = SCENE_BY_KEY[key]
            if not sc then
                -- Asked for one this game doesn't have (carts on Forever)
                if key == "ssm" or key == "carts" or key == "cart" then
                    print(CHAT_TAG .. T("Silvershard Mines isn't in WoW Forever, so here's Arathi Basin instead."))
                end
                sc = SCENES[1]
            end
            local id = PickMap(sc)
            if not id then
                print(CHAT_TAG .. TF("The map preview couldn't load the %s map art on this version of the game.", sc.name))
                return
            end
            if d then d.previewScene = sc.key end
            if previewMap.on then StopPreview() end
            previewMap.scene = sc
            previewMap.id = id
            Setup(sc, id)
            previewMap.on = true
            previewMap.start = GetTime()
            lastCall, lastMark = 0, GetTime() - 6
            manualShow, closedThisBG = true, false
            note:SetText("|cffffd100" .. T("PREVIEW") .. "|r  " .. sc.what .. ". " .. T("Nothing is sent. Turn on Mark and click the map to try a marker."))
            ClearAllCalls()
            currentMapID = nil
            BGMap.Update()
            BuildIndex(true)
            RefreshPOIs()
            layer:Show()
            previewMap.Animate(GetTime())
            print(CHAT_TAG .. TF("Map preview: %s, %s. Nothing is sent. Type /incmap to close it.", sc.name, string.lower(sc.what)))
        end

        -- Zoning into a real battleground ends the preview
        local watch = CreateFrame("Frame")
        watch:RegisterEvent("PLAYER_ENTERING_WORLD")
        watch:SetScript("OnEvent", function()
            if previewMap.on then BGMap.Preview(false) end
        end)
    end)()

    function BGMap.Update()
        if not ShouldShow() then
            frame:Hide()
            return
        end
        local mapID = GetMapID()
        if mapID ~= currentMapID or not artW then
            currentMapID = mapID
            if mapID then BuildArt(mapID) else BuildArt(0) end
            UpdateTitle(mapID)
            BuildIndex(true)
        end
        local d = DB()
        markBar:SetShown(not d or d.clickMarks ~= false)
        UpdateWinText()
        if not markBar:IsShown() then markMode = nil RefreshMarkButtons() end
        Layout()
        frame:SetAlpha(d and d.alpha or 1)
        frame:Show()
        RefreshPOIs()
        RefreshDots()
    end

    function BGMap.Resize()
        Layout()
        for _, c in pairs(calls) do if c.x then PlaceCall(c) end end
        for _, m in ipairs(marks) do if m.x then PlaceMark(m) end end
        if frame:IsShown() then RefreshPOIs() end
    end

    function BGMap.ApplyLook()
        if not addonNamespace.IncDB then return end
        local option = borderOptions[addonNamespace.IncDB.selectedBorderIndex or 1] or borderOptions[1]
        frame:SetBackdrop({
            bgFile   = "Interface/Tooltips/UI-Tooltip-Background",
            edgeFile = option.file,
            tile     = false, tileSize = 16, edgeSize = 8,
            insets   = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        local color = (colorOptions[addonNamespace.IncDB.selectedColorIndex or 1] or colorOptions[1]).color
        frame:SetBackdropColor(unpack(color))
        local d = DB()
        frame:SetAlpha(d and d.alpha or 1)
    end

    function BGMap.ResetPosition()
        local d = DB()
        if d then d.point = nil end
        RestorePosition()
    end

    function BGMap.ClearCalls()
        ClearAllCalls()
    end

    function BGMap.Toggle()
        if frame:IsShown() then
            if previewMap.on and BGMap.Preview then BGMap.Preview(false) end
            manualShow = false
            closedThisBG = IsInBattleground()
            frame:Hide()
        else
            manualShow = true
            closedThisBG = false
            currentMapID = nil
            BGMap.Update()
            if not frame:IsShown() then manualShow = false end
        end
    end

    function BGMap.Init()
        RestorePosition()
        BGMap.ApplyLook()
    end

    -- Dragging by the title bar (the window is not protected, so this works in combat too)

    frame:SetScript("OnDragStart", function(self)
        local d = DB()
        if d and d.locked then return end
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)

    -- Ticker: dots and highlights ten times a second, bases and map changes once a second

    local dotElapsed, slowElapsed = 0, 0
    frame:SetScript("OnUpdate", function(_, dt)
        dotElapsed = dotElapsed + dt
        slowElapsed = slowElapsed + dt
        if dotElapsed >= 0.1 then
            dotElapsed = 0
            local now = GetTime()
            AnimateCalls(now)
            AnimateMarks(now)
            local okFlags, flagErr = pcall(RefreshFlags, now)
            if not okFlags then BGMap.SetFlagError(flagErr) end
            RefreshObjects()
            AnimatePOIs(now)
            RefreshDots()
            if previewMap.on and previewMap.Animate then previewMap.Animate(now) end
            -- Checked directly as well, in case the mouse layer never gets OnEnter
            local over = hover:IsVisible() and hover:IsMouseOver()
            if over then
                hovering = true
                UpdateHoverTooltip()
            elseif hovering then
                hovering = false
                if GameTooltip:GetOwner() == hover then GameTooltip:Hide() end
            end
        end
        if slowElapsed >= 1 then
            slowElapsed = 0
            local mapID = GetMapID()
            if mapID and mapID ~= currentMapID then
                currentMapID = mapID
                BuildArt(mapID)
                UpdateTitle(mapID)
                BuildIndex(true)
                ClearAllCalls()
            end
            RefreshPOIs()
            UpdateClock()
            UpdateWinText()
        end
    end)

    -- ========== Events ==========

    local function OnAddonMessage(prefix, text, _, sender)
        if prefix ~= PREFIX or type(text) ~= "string" or IsSecret(text) then return end
        local short = ShortName(sender)
        if not short or short == MyName() then return end   -- your own calls are already shown

        local parts = {}
        for part in string.gmatch(text, "[^~]+") do parts[#parts + 1] = part end
        local cmd = parts[1]

        if cmd == "C" then
            local kind, mapID, x, y = parts[2], tonumber(parts[3]), tonumber(parts[4]), tonumber(parts[5])
            if not (KINDS[kind] and x and y) then return end
            if mapID and currentMapID and mapID ~= 0 and mapID ~= currentMapID then return end
            local base = BaseNear(x, y)
            if not base then
                base = { x = x, y = y, key = string.format("%.3f:%.3f", x, y) }
            end
            if IsDuplicate(short, base.key) then return end
            ShowCall(base, kind, short)
            AlertIfNearMe(base, kind, short)
        elseif cmd == "U" then
            local kind = parts[2]
            if KINDS[kind] then ShowCallerRing(short, kind) end
        elseif cmd == "M" then
            local mapID, x, y = tonumber(parts[2]), tonumber(parts[3]), tonumber(parts[4])
            if not (x and y) or x < 0 or x > 1 or y < 0 or y > 1 then return end
            if mapID and currentMapID and mapID ~= currentMapID then return end
            ShowMark(x, y, short, false)
        elseif cmd == "R" then
            local mapID, x, y = tonumber(parts[2]), tonumber(parts[3]), tonumber(parts[4])
            if not (x and y) then return end
            if mapID and currentMapID and mapID ~= currentMapID then return end
            local key = MarkKey(x, y)
            for _, m in ipairs(marks) do
                if m:IsShown() and m.key == key and m.who == short then m:Hide() end
            end
        end
    end

    local function OnChatCall(msg, sender)
        if not IsInBattleground() then return end
        if type(msg) ~= "string" or IsSecret(msg) then return end
        local short = ShortName(sender)
        if not short or short == MyName() then return end
        local base, kind = ParseTyped(msg)
        if not base then return end
        if IsDuplicate(short, base.key) then return end
        ShowCall(base, kind, short)
        AlertIfNearMe(base, kind, short)
    end

    local events = CreateFrame("Frame")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    events:RegisterEvent("PLAYER_LEAVING_WORLD")
    events:RegisterEvent("AREA_POIS_UPDATED")
    events:RegisterEvent("CHAT_MSG_ADDON")
    events:RegisterEvent("ZONE_CHANGED")
    events:RegisterEvent("ZONE_CHANGED_INDOORS")
    for _, e in ipairs({ "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
                         "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
                         "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER" }) do
        events:RegisterEvent(e)
    end
    events:SetScript("OnEvent", function(_, event, ...)
        if not addonNamespace.IncDB then return end
        if event == "CHAT_MSG_ADDON" then
            pcall(OnAddonMessage, ...)
        elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
            TrackSubzone()
        elseif string.find(event, "^CHAT_MSG_") then
            local msg, sender = ...
            pcall(OnChatCall, msg, sender)
        elseif event == "PLAYER_LEAVING_WORLD" then
            manualShow = false
            ClearAllCalls()
            frame:Hide()
        elseif event == "AREA_POIS_UPDATED" then
            BuildIndex(true)
            if frame:IsShown() then RefreshPOIs() end
        else
            if event == "PLAYER_ENTERING_WORLD" then
                closedThisBG = false
                BGMap.ResetAlerts()
                lastSubzone, leftSubzone, leftSubzoneTime = nil, nil, 0
                wipe(nearAlertTime)
                BGMap.ResetFlags()
                HideObjects()
                hoverSignature = nil
                HideFlags()
            end
            currentMapID = nil
            BGMap.Update()
        end
    end)
end)()
