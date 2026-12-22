-- Incoming-BG: StatsWindow.lua
-- The PvP Stats window: Overview, This Match (live or any of your last 50
-- matches, with the full scoreboard), Match History and Records. Same look
-- as the settings window. The numbers come from Stats.lua.

local addonName, addonNamespace = ...

-- The add-on's own tooltip instead of the game's shared one (Gamepad.lua)
local GameTooltip, GameTooltip_Hide = addonNamespace.Tooltip, addonNamespace.TooltipHide
local UnitName = addonNamespace.S.UnitName   -- full names on WoW Forever
local T, TF = addonNamespace.T, addonNamespace.TF   -- translations
local S = addonNamespace.S
local Stats = S and S.Stats
local UI = addonNamespace.SettingsUI
local K = UI and UI.Kit
if not (Stats and K) then return end

;(function()

local W, H = 1060, 820
local HEADER_H = 160
local SIDE_W = 186
local CX = SIDE_W + 30            -- where the pages start
local CW = W - CX - 16            -- page width
local PAGE_H = H - HEADER_H - 24  -- page height
local ALL = "*ALL*"               -- the All Characters entry

local WIN  = { 0.27, 0.75, 0.35 }
local LOSS = { 0.80, 0.24, 0.20 }
local BLUE = { 0.25, 0.48, 0.92 }
local RED  = { 0.84, 0.25, 0.20 }
local GOLDT = { 1, 0.82, 0.3 }
local TEXT, MUTED = K.TEXT, K.MUTED

local Skin, Theme, ThemeGradient, Gradient = K.Skin, K.Theme, K.ThemeGradient, K.Gradient

local V = {
    key = nil,         -- the character picked in the sidebar, or ALL
    page = "overview",
    matchIndex = nil,  -- which match This Match shows; nil means the newest
    team = nil,        -- scoreboard filter: 0 Horde, 1 Alliance, "both"
    sortKey = "dmg", sortDesc = true,
    boardOffset = 0, historyOffset = 0,
    charOffset = 0,    -- how far the character list is scrolled
}

-- ========== Fonts ==========
local FBIG   = K.MakeFont("IncCalloutStatsBig",   "Cinzel-Bold.ttf", 30, GameFontNormalHuge)
local FHUGE  = K.MakeFont("IncCalloutStatsHuge",  "Cinzel-Bold.ttf", 36, GameFontNormalHuge)
local FMID   = K.MakeFont("IncCalloutStatsMid",   "Cinzel-Bold.ttf", 22, GameFontNormalLarge)
local FSMALL = K.MakeFont("IncCalloutStatsSmall", "Cinzel-Bold.ttf", 14, GameFontNormal)
local FRES   = K.MakeFont("IncCalloutStatsResult", "Cinzel-Bold.ttf", 32, GameFontNormalHuge)

-- ========== Small helpers ==========
local function Num(v) return (type(v) == "number" and not (issecretvalue and issecretvalue(v))) and v or nil end

local function Commas(n)
    n = Num(n)
    if not n then return "?" end
    if BreakUpLargeNumbers then
        local ok, s = pcall(BreakUpLargeNumbers, math.floor(n + 0.5))
        if ok and type(s) == "string" then return s end
    end
    return tostring(math.floor(n + 0.5))
end

local function Short(n)
    n = Num(n)
    if not n then return "?" end
    if n >= 1000000 then return string.format("%.2fM", n / 1000000) end
    if n >= 100000 then return string.format("%.0fK", n / 1000) end
    if n >= 10000 then return string.format("%.1fK", n / 1000) end
    return Commas(n)
end

local function Clock(sec)
    sec = Num(sec)
    if not sec or sec <= 0 then return "?" end
    return string.format("%d:%02d", math.floor(sec / 60), math.floor(sec % 60))
end

local function Ordinal(n)
    local s = "th"
    if n % 100 < 11 or n % 100 > 13 then
        if n % 10 == 1 then s = "st" elseif n % 10 == 2 then s = "nd" elseif n % 10 == 3 then s = "rd" end
    end
    return n .. s
end

local function When(t)
    if type(t) ~= "number" then return "" end
    local today = date("%Y%m%d")
    local clock = date("%I:%M %p", t):gsub("^0", "")
    if date("%Y%m%d", t) == today then return TF("Today %s", clock) end
    if date("%Y%m%d", t + 86400) == today then return TF("Yesterday %s", clock) end
    return date("%b %d", t) .. "  " .. clock
end

local function ClassColor(token)
    local c = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    if c then return c.r, c.g, c.b end
    return TEXT[1], TEXT[2], TEXT[3]
end

local function TeamName(f) return (f == 1) and T("Alliance") or T("Horde") end
local function TeamColor(f) return (f == 1) and BLUE or RED end

local function Chars() return addonNamespace.DB and addonNamespace.DB.global.characters or {} end

-- Battleground matches only, oldest first, for one character or all of them
local function BGList(field)
    local out = {}
    local function Take(list)
        for _, e in ipairs(list or {}) do
            if e.kind ~= "arena" then out[#out + 1] = e end
        end
    end
    if V.key == ALL then
        for _, c in pairs(Chars()) do Take(c[field]) end
        table.sort(out, function(a, b) return (a.time or 0) < (b.time or 0) end)
    else
        local c = Chars()[V.key]
        Take(c and c[field])
    end
    return out
end

local function MyRow(m)
    for _, p in ipairs(m and m.players or {}) do
        if p.me then return p end
    end
    local me = UnitName("player")
    for _, p in ipairs(m and m.players or {}) do
        if p.short == me then return p end
    end
end

-- ========== Building blocks ==========
local function FS(parent, font, color, justify)
    local t = parent:CreateFontString(nil, "OVERLAY")
    if type(font) == "string" then t:SetFontObject(_G[font] or GameFontHighlight) else t:SetFontObject(font) end
    if color then t:SetTextColor(color[1], color[2], color[3], color[4] or 1) end
    if justify then t:SetJustifyH(justify) end
    t:SetWordWrap(false)
    return t
end

local function Card(parent, x, y, w, h)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    f:SetSize(w, h)
    Skin(f, { 0, 0, 0, 0.6 }, "trim", 0.45)
    return f
end

local function Label(card, text, x, y)
    local t = FS(card, "GameFontNormalSmall", MUTED)
    t:SetPoint("TOPLEFT", card, "TOPLEFT", x or 12, -(y or 10))
    t:SetText(text)
    return t
end

-- A flat bar: back, fill, value 0 to 1. reverse fills from the right.
local function Bar(parent, w, h, reverse)
    local b = CreateFrame("Frame", nil, parent)
    b:SetSize(w, h)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(1, 1, 1, 0.08)
    b.fill = b:CreateTexture(nil, "ARTWORK")
    b.fill:SetPoint(reverse and "TOPRIGHT" or "TOPLEFT")
    b.fill:SetPoint(reverse and "BOTTOMRIGHT" or "BOTTOMLEFT")
    function b:Set(frac, c)
        frac = math.max(0, math.min(1, Num(frac) or 0))
        self.fill:SetWidth(math.max(0.01, self:GetWidth() * frac))
        self.fill:SetShown(frac > 0)
        Gradient(self.fill, "HORIZONTAL", c[1] * 0.7, c[2] * 0.7, c[3] * 0.7, 1, math.min(1, c[1] * 1.1), math.min(1, c[2] * 1.1), math.min(1, c[3] * 1.1), 1)
    end
    return b
end

local function Button(parent, text, w, h)
    local b = K.AccentButton(parent, text, w, h)
    return b
end

-- A flat toggle used for the scoreboard team filter
local function Tab(parent, text, w)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(w, 18)
    Skin(b, { 0, 0, 0, 0.6 }, "trim", 0.4)
    b.t = FS(b, "GameFontHighlightSmall", TEXT)
    b.t:SetPoint("CENTER")
    b.t:SetText(text)
    function b:SetOn(on, c)
        if on then
            self:SetBackdropColor(c[1], c[2], c[3], 0.85)
            self.t:SetTextColor(1, 1, 1)
        else
            self:SetBackdropColor(0, 0, 0, 0.6)
            self.t:SetTextColor(TEXT[1], TEXT[2], TEXT[3])
        end
    end
    return b
end

-- ========== The window ==========
local f = CreateFrame("Frame", "IncCalloutPvPStatsFrame", UIParent, "BackdropTemplate")
f:SetSize(W, H)
f:SetPoint("CENTER")
f:SetFrameStrata("HIGH")
f:SetClampedToScreen(true)
f:SetMovable(true)
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", f.StartMoving)
f:SetScript("OnDragStop", f.StopMovingOrSizing)
f:Hide()
tinsert(UISpecialFrames, "IncCalloutPvPStatsFrame")
Skin(f, { 0.035, 0.035, 0.045, 0.97 }, "trim", 1)

do
    local art = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    art:SetPoint("TOPLEFT", 1, -1)
    art:SetPoint("BOTTOMRIGHT", -1, 1)
    art:SetTexture(K.ADDON_PATH .. "Art\\Backdrop.png")
    art:SetVertexColor(0.30, 0.30, 0.30, 1)
    local tint = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    tint:SetPoint("TOPLEFT", 1, -1)
    tint:SetPoint("BOTTOMRIGHT", -1, 1)
    Theme(tint, "color", "accent", 0.08)
    local shade = f:CreateTexture(nil, "BACKGROUND", nil, 3)
    shade:SetPoint("TOPLEFT", 1, -HEADER_H)
    shade:SetPoint("BOTTOMRIGHT", -1, 1)
    Gradient(shade, "VERTICAL", 0, 0, 0, 0.75, 0, 0, 0, 0.35)

    local scale = HEADER_H / K.FLAGS_H
    local flags = f:CreateTexture(nil, "BORDER")
    flags:SetSize(K.FLAGS_W * scale, K.FLAGS_H * scale)
    flags:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    flags:SetTexture(K.ADDON_PATH .. "Art\\Flags.png")
    flags:SetTexCoord(0, K.FLAGS_W / 512, 0, K.FLAGS_H / 256)

    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -HEADER_H)
    line:SetPoint("TOPRIGHT", f, "TOPRIGHT", -18, -HEADER_H)
    line:SetHeight(1)
    ThemeGradient(line, "trim", true, 0.2, 0.9)

    local brand = FS(f, K.FONT_SUB)
    brand:SetPoint("TOPLEFT", 28, -22)
    brand:SetText("I N C O M I N G - B G")
    Theme(brand, "text", "gold", 0.85)

    local title = FS(f, K.FONT_TITLE)
    title:SetPoint("TOPLEFT", 26, -42)
    title:SetText(T("PvP Stats"))
    Theme(title, "text", "gold", 1)

    V.who = FS(f, "GameFontHighlight", TEXT)
    V.who:SetPoint("TOPLEFT", 28, -86)
    V.updated = FS(f, "GameFontHighlightSmall", MUTED)
    V.updated:SetPoint("TOPLEFT", 28, -106)

    local close = CreateFrame("Button", nil, f, "BackdropTemplate")
    close:SetSize(26, 24)
    close:SetPoint("TOPRIGHT", -12, -12)
    Skin(close, { 0, 0, 0, 0.7 }, "trim", 0.9)
    close.t = FS(close, K.FONT_BUTTON)
    close.t:SetPoint("CENTER")
    close.t:SetText("X")
    Theme(close.t, "text", "gold", 1)
    close:SetScript("OnClick", function() f:Hide() end)
end

-- ========== Sidebar ==========
local side = CreateFrame("Frame", nil, f, "BackdropTemplate")
side:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -(HEADER_H + 14))
side:SetSize(SIDE_W, H - HEADER_H - 28)
Skin(side, { 0, 0, 0, 0.55 }, "trim", 0.4)

local Render   -- set further down

local charLabel = FS(side, "GameFontNormalSmall", MUTED)
charLabel:SetPoint("TOPLEFT", 12, -12)
charLabel:SetText(T("CHARACTER"))

local MAX_CHARS = 9
local MIN_PVP_LEVEL = 10
local charButtons = {}
-- Mouse wheel over the character list scrolls it when there are more
-- characters than rows. Render is defined further down.
local function ScrollCharacters(delta)
    local maxOff = V.charMaxOffset or 0
    if maxOff <= 0 then return end
    V.charOffset = math.max(0, math.min(maxOff, (V.charOffset or 0) - delta))
    if Render then Render() end
end
for i = 1, MAX_CHARS + 1 do
    local b = CreateFrame("Button", nil, side)
    b:SetSize(SIDE_W - 12, 22)
    b:SetPoint("TOPLEFT", side, "TOPLEFT", 6, -(28 + (i - 1) * 23))
    b.hl = b:CreateTexture(nil, "BACKGROUND")
    b.hl:SetAllPoints()
    b.hl:SetColorTexture(1, 1, 1, 0.07)
    b.dot = b:CreateTexture(nil, "ARTWORK")
    b.dot:SetSize(8, 8)
    b.dot:SetPoint("LEFT", 9, 0)
    b.t = FS(b, "GameFontHighlight", TEXT, "LEFT")
    b.t:SetPoint("LEFT", 24, 0)
    b.t:SetWidth(SIDE_W - 44)
    b:EnableMouseWheel(true)
    b:SetScript("OnMouseWheel", function(_, delta) ScrollCharacters(delta) end)
    b:SetScript("OnClick", function(self)
        V.key = self.key
        V.matchIndex, V.boardOffset, V.historyOffset = nil, 0, 0
        Render()
    end)
    charButtons[i] = b
end

local pageLabel = FS(side, "GameFontNormalSmall", MUTED)
local pageLine = side:CreateTexture(nil, "ARTWORK")
pageLine:SetHeight(1)
pageLine:SetColorTexture(1, 1, 1, 0.12)

local PAGES = {
    { key = "overview", name = T("Overview") },
    { key = "match",    name = T("This Match") },
    { key = "history",  name = T("Match History") },
    { key = "records",  name = T("Records") },
    { key = "trends",   name = T("Trends") },
}
local pageButtons = {}
for i, p in ipairs(PAGES) do
    local b = CreateFrame("Button", nil, side)
    b:SetSize(SIDE_W - 12, 28)
    b.fill = b:CreateTexture(nil, "BACKGROUND")
    b.fill:SetAllPoints()
    b.grad = ThemeGradient(b.fill, "accent", true, 0.9, 0.05)
    b.edge = b:CreateTexture(nil, "ARTWORK")
    b.edge:SetPoint("TOPLEFT")
    b.edge:SetPoint("BOTTOMLEFT")
    b.edge:SetWidth(3)
    Theme(b.edge, "color", "gold", 1)
    b.t = FS(b, K.FONT_NAV, TEXT, "LEFT")
    b.t:SetPoint("LEFT", 14, 0)
    b.t:SetText(T(p.name):upper())
    b:SetScript("OnClick", function()
        V.page = p.key
        Render()
    end)
    b.key = p.key
    pageButtons[i] = b
end

-- This session, at the bottom of the sidebar
local sess = CreateFrame("Frame", nil, side, "BackdropTemplate")
sess:SetPoint("BOTTOMLEFT", side, "BOTTOMLEFT", 8, 8)
sess:SetSize(SIDE_W - 16, 128)
Skin(sess, { 0, 0, 0, 0.5 }, "trim", 0.35)
Label(sess, T("THIS SESSION"))
sess.w = FS(sess, FBIG, WIN)
sess.w:SetPoint("TOPLEFT", 12, -28)
sess.wl = FS(sess, "GameFontNormal", WIN)
sess.wl:SetPoint("BOTTOMLEFT", sess.w, "BOTTOMRIGHT", 4, 4)
sess.wl:SetText("W")
sess.l = FS(sess, FBIG, LOSS)
sess.l:SetPoint("LEFT", sess.wl, "RIGHT", 18, -4)
sess.ll = FS(sess, "GameFontNormal", LOSS)
sess.ll:SetPoint("BOTTOMLEFT", sess.l, "BOTTOMRIGHT", 4, 4)
sess.ll:SetText("L")
sess.honor = FS(sess, "GameFontHighlight", TEXT)
sess.honor:SetPoint("TOPLEFT", 12, -78)
sess.rate = FS(sess, "GameFontHighlightSmall", MUTED)
sess.rate:SetPoint("TOPLEFT", 12, -98)

-- ========== Pages ==========
local pages = {}
local function NewPage(key, title)
    local p = CreateFrame("Frame", nil, f)
    p:SetPoint("TOPLEFT", f, "TOPLEFT", CX, -(HEADER_H + 10))
    p:SetSize(CW, PAGE_H)
    p.title = FS(p, K.FONT_HEAD)
    p.title:SetPoint("TOPLEFT", 0, -2)
    p.title:SetText(title)
    Theme(p.title, "text", "gold", 1)
    p.empty = FS(p, "GameFontHighlight", MUTED)
    p.empty:SetPoint("TOP", p, "TOP", 0, -120)
    p.empty:SetWidth(CW - 80)
    p.empty:SetWordWrap(true)
    p.empty:SetJustifyH("CENTER")
    p.body = CreateFrame("Frame", nil, p)
    p.body:SetAllPoints()
    pages[key] = p
    return p
end

-- ----- Overview -----
local ov = NewPage("overview", T("OVERVIEW"))
do
    local cw = (CW - 36) / 4
    ov.cards = {}
    for i = 1, 4 do
        local c = Card(ov.body, (i - 1) * (cw + 12), 24, cw, 96)
        c.label = Label(c, "")
        c.value = FS(c, FBIG)
        c.value:SetPoint("TOPLEFT", 12, -26)
        Theme(c.value, "text", "gold", 1)
        c.bar = Bar(c, cw - 24, 7)
        c.bar:SetPoint("TOPLEFT", 12, -66)
        c.sub = FS(c, "GameFontHighlightSmall", MUTED)
        c.sub:SetPoint("TOPLEFT", 12, -78)
        c.sub:SetWidth(cw - 24)
        ov.cards[i] = c
    end

    local wr = Card(ov.body, 0, 132, 230, 150)
    Label(wr, T("BATTLEGROUND WIN RATE"))
    wr.scope = FS(wr, "GameFontHighlightSmall", MUTED)
    wr.scope:SetPoint("TOPRIGHT", -12, -10)
    wr.pct = FS(wr, FHUGE)
    wr.pct:SetPoint("TOPLEFT", 12, -30)
    wr.bar = Bar(wr, 206, 8)
    wr.bar:SetPoint("TOPLEFT", 12, -80)
    wr.won = FS(wr, FMID, WIN)
    wr.won:SetPoint("TOPLEFT", 12, -96)
    wr.wonL = FS(wr, "GameFontHighlightSmall", MUTED)
    wr.wonL:SetPoint("BOTTOMLEFT", wr.won, "BOTTOMRIGHT", 4, 3)
    wr.wonL:SetText("won")
    wr.lost = FS(wr, FMID, LOSS)
    wr.lost:SetPoint("TOPLEFT", 118, -96)
    wr.lostL = FS(wr, "GameFontHighlightSmall", MUTED)
    wr.lostL:SetPoint("BOTTOMLEFT", wr.lost, "BOTTOMRIGHT", 4, 3)
    wr.lostL:SetText("lost")
    wr.played = FS(wr, "GameFontHighlightSmall", MUTED)
    wr.played:SetPoint("TOPLEFT", 12, -128)
    ov.wr = wr

    local fx = 242
    local form = Card(ov.body, fx, 132, CW - fx, 150)
    Label(form, T("RECENT FORM   last 20 battlegrounds, newest on the right"))
    form.pips = {}
    local pw = (CW - fx - 24 - 19 * 6) / 20
    for i = 1, 20 do
        local pip = CreateFrame("Frame", nil, form)
        pip:SetSize(pw, 30)
        pip:SetPoint("TOPLEFT", form, "TOPLEFT", 12 + (i - 1) * (pw + 6), -34)
        pip.bg = pip:CreateTexture(nil, "ARTWORK")
        pip.bg:SetAllPoints()
        pip.t = FS(pip, "GameFontNormalSmall", { 1, 1, 1 })
        pip.t:SetPoint("CENTER")
        pip:EnableMouse(true)
        pip:SetScript("OnEnter", function(self)
            if not self.entry then return end
            local e = self.entry
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(e.map or T("Unknown"), 1, 1, 1)
            GameTooltip:AddLine((e.won == true and T("Won") or e.won == false and T("Lost") or T("Finished")) .. "  " .. Clock(e.duration), 0.8, 0.8, 0.8)
            if Num(e.honor) and e.honor > 0 then GameTooltip:AddLine(TF("+%s honor", Commas(e.honor)), 0.3, 0.75, 1) end
            GameTooltip:AddLine(When(e.time), 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        pip:SetScript("OnLeave", GameTooltip_Hide)
        form.pips[i] = pip
    end
    form.streak = FS(form, FSMALL)
    form.streak:SetPoint("TOPLEFT", 12, -78)
    form.line1 = FS(form, "GameFontHighlight", TEXT)
    form.line1:SetPoint("TOPLEFT", 12, -102)
    form.line2 = FS(form, "GameFontHighlightSmall", MUTED)
    form.line2:SetPoint("TOPLEFT", 12, -124)
    ov.form = form

    local mw = math.floor(CW * 0.6)
    local maps = Card(ov.body, 0, 294, mw, PAGE_H - 294 - 4)
    Label(maps, T("WIN RATE BY MAP   most played first"))
    maps.rows = {}
    for i = 1, 10 do
        local r = {}
        local y = 34 + (i - 1) * 26
        r.name = FS(maps, "GameFontHighlight", TEXT, "LEFT")
        r.name:SetPoint("TOPLEFT", 12, -y)
        r.name:SetWidth(140)
        r.bar = Bar(maps, mw - 150 - 130, 12)
        r.bar:SetPoint("TOPLEFT", 150, -(y + 1))
        r.pct = FS(maps, "GameFontNormal", WIN, "RIGHT")
        r.pct:SetPoint("TOPLEFT", mw - 124, -y)
        r.pct:SetWidth(40)
        r.games = FS(maps, "GameFontHighlightSmall", MUTED, "LEFT")
        r.games:SetPoint("TOPLEFT", mw - 78, -(y + 1))
        maps.rows[i] = r
    end
    ov.maps = maps

    local rx = mw + 12
    local rec = Card(ov.body, rx, 294, CW - rx, PAGE_H - 294 - 4)
    Label(rec, T("PERSONAL RECORDS"))
    rec.rows = {}
    for i = 1, 7 do
        local r = {}
        local y = 32 + (i - 1) * 42
        r.label = FS(rec, "GameFontHighlightSmall", MUTED, "LEFT")
        r.label:SetPoint("TOPLEFT", 12, -y)
        r.value = FS(rec, FSMALL)
        r.value:SetPoint("TOPLEFT", 12, -(y + 14))
        Theme(r.value, "text", "gold", 1)
        r.note = FS(rec, "GameFontHighlightSmall", MUTED, "RIGHT")
        r.note:SetPoint("TOPRIGHT", rec, "TOPRIGHT", -12, -(y + 17))
        rec.rows[i] = r
    end
    ov.rec = rec
end

-- Records worked out from the history and saved scoreboards
local function BuildRecords(history, matches)
    local out = {}
    local function Best(list, pick, better)
        local best, at
        for _, e in ipairs(list) do
            local v = pick(e)
            if v and (best == nil or better(v, best)) then best, at = v, e end
        end
        return best, at
    end
    local function MyField(field)
        return function(m) local me = MyRow(m) return me and Num(me[field]) end
    end
    local more = function(a, b) return a > b end
    local v, e = Best(matches, MyField("kb"), more)
    if v then out[#out + 1] = { T("Most killing blows"), Commas(v), e.map } end
    v, e = Best(matches, MyField("hk"), more)
    if v then out[#out + 1] = { T("Most honorable kills"), Commas(v), e.map } end
    v, e = Best(matches, MyField("dmg"), more)
    if v then out[#out + 1] = { T("Most damage"), Short(v), e.map } end
    v, e = Best(matches, MyField("heal"), more)
    if v and v > 0 then out[#out + 1] = { T("Most healing"), Short(v), e.map } end
    -- Best win streak
    local run, bestRun = 0, 0
    for _, h in ipairs(history) do
        if h.won == true then run = run + 1 if run > bestRun then bestRun = run end
        elseif h.won == false then run = 0 end
    end
    if bestRun > 0 then out[#out + 1] = { T("Best win streak"), TF("%d in a row", bestRun), "" } end
    v, e = Best(history, function(h) return h.won == true and Num(h.duration) and h.duration > 60 and h.duration or nil end, function(a, b) return a < b end)
    if v then out[#out + 1] = { T("Fastest win"), Clock(v), e.map } end
    v, e = Best(history, function(h) return Num(h.honor) and h.honor > 0 and h.honor or nil end, more)
    if v then out[#out + 1] = { T("Most honor in a match"), Commas(v), e.map } end
    v, e = Best(history, function(h) return Num(h.duration) end, more)
    if v then out[#out + 1] = { T("Longest match"), Clock(v), e.map } end
    return out
end

local function MapTable(history)
    local byMap, list = {}, {}
    for _, e in ipairs(history) do
        local m = byMap[e.map or T("Unknown")]
        if not m then
            m = { name = e.map or T("Unknown"), won = 0, lost = 0 }
            byMap[m.name] = m
            list[#list + 1] = m
        end
        if e.won == true then m.won = m.won + 1 elseif e.won == false then m.lost = m.lost + 1 end
    end
    table.sort(list, function(a, b)
        local ga, gb = a.won + a.lost, b.won + b.lost
        if ga ~= gb then return ga > gb end
        return a.name < b.name
    end)
    return list
end

local function RenderOverview()
    local history = BGList("history")
    local matches = BGList("matches")
    local c = V.key ~= ALL and Chars()[V.key] or nil
    local isMe = (V.key == S.GetCharacterKey())
    local session = Stats.Session()

    -- Cards
    local cards = ov.cards
    local function SetCard(i, label, value, sub, frac, color)
        local card = cards[i]
        card.label:SetText(label)
        card.value:SetText(value)
        card.sub:SetText(sub or "")
        card.sub:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
        if frac then card.bar:Show() card.bar:Set(frac, color or K.P.accent or BLUE) else card.bar:Hide() end
        card.sub:ClearAllPoints()
        card.sub:SetPoint("TOPLEFT", 12, frac and -78 or -70)
    end
    if c then
        SetCard(1, T("HONOR"), Commas(c.honorValue), isMe and session.honor > 0 and TF("+%s this session", Commas(session.honor)) or "")
        if isMe and session.honor > 0 then cards[1].sub:SetTextColor(WIN[1], WIN[2], WIN[3]) end
        local earned, max = Num(c.conquestEarned), Num(c.conquestMax)
        if earned and max and max > 0 then
            SetCard(2, T("CONQUEST"), Commas(c.conquestValue), TF("%s / %s this week", Commas(earned), Commas(max)), earned / max, { 0.85, 0.62, 0.2 })
        else
            SetCard(2, T("CONQUEST"), Commas(c.conquestValue), earned and TF("%s earned, no cap", Commas(earned)) or "")
        end
        local lvl = Num(c.honorLevelValue)
        local xp, xpMax = Num(c.honorXP), Num(c.honorXPMax)
        if lvl and xp and xpMax and xpMax > 0 then
            SetCard(3, T("HONOR LEVEL"), tostring(lvl), math.floor(xp / xpMax * 100) .. "% to " .. (lvl + 1), xp / xpMax)
        else
            SetCard(3, T("HONOR LEVEL"), lvl and tostring(lvl) or "?", "")
        end
        local shuffle, blitz = Num(c.soloShuffleRatingValue), Num(c.blitzRating)
        SetCard(4, T("RATINGS"), shuffle and Commas(shuffle) or T("None"), TF("Solo Shuffle   ·   Blitz %s", blitz and Commas(blitz) or T("none")))
    else
        local n, honor, won = 0, 0, 0
        for _ in pairs(Chars()) do n = n + 1 end
        for _, e in ipairs(history) do
            honor = honor + (Num(e.honor) or 0)
            if e.won == true then won = won + 1 end
        end
        SetCard(1, T("CHARACTERS"), tostring(n), T("with stats saved"))
        SetCard(2, T("BATTLEGROUNDS"), Commas(#history), "recorded")
        SetCard(3, T("WINS"), Commas(won), "recorded")
        SetCard(4, T("HONOR EARNED"), Short(honor), T("in recorded matches"))
    end

    -- Win rate: the game's own lifetime count when we have it
    local wr = ov.wr
    local won, played = c and Num(tonumber(c.bgWon)), c and Num(tonumber(c.bgPlayed))
    if won and played and played > 0 then
        wr.scope:SetText(T("all time"))
    else
        won, played = 0, 0
        for _, e in ipairs(history) do
            if e.won ~= nil then played = played + 1 end
            if e.won == true then won = won + 1 end
        end
        wr.scope:SetText("recorded")
    end
    if played > 0 then
        local pct = won / played
        wr.pct:SetText(math.floor(pct * 100 + 0.5) .. "%")
        local col = pct >= 0.5 and WIN or LOSS
        wr.pct:SetTextColor(col[1], col[2], col[3])
        wr.bar:Set(pct, WIN)
        wr.won:SetText(Commas(won))
        wr.lost:SetText(Commas(played - won))
        wr.played:SetText(TF("%s played", Commas(played)))
    else
        wr.pct:SetText("?")
        wr.pct:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
        wr.bar:Set(0, WIN)
        wr.won:SetText("0") wr.lost:SetText("0")
        wr.played:SetText(T("No battlegrounds yet"))
    end

    -- Recent form
    local form = ov.form
    local last = {}
    for i = math.max(1, #history - 19), #history do last[#last + 1] = history[i] end
    local w20, l20 = 0, 0
    for i, pip in ipairs(form.pips) do
        local e = last[i]
        pip.entry = e
        if e then
            local col = (e.won == true and WIN) or (e.won == false and LOSS) or MUTED
            pip.bg:SetColorTexture(col[1], col[2], col[3], 0.9)
            pip.t:SetText(e.won == true and "W" or e.won == false and "L" or "?")
            if e.won == true then w20 = w20 + 1 elseif e.won == false then l20 = l20 + 1 end
        else
            pip.bg:SetColorTexture(1, 1, 1, 0.05)
            pip.t:SetText("")
        end
    end
    local streak, kind = 0, nil
    for i = #history, 1, -1 do
        local w = history[i].won
        if w == nil then break end
        if kind == nil then kind = w end
        if w ~= kind then break end
        streak = streak + 1
    end
    if streak >= 2 then
        form.streak:SetText(kind and TF("On a %d win streak", streak) or TF("%d losses in a row", streak))
        local col = kind and WIN or LOSS
        form.streak:SetTextColor(col[1], col[2], col[3])
    elseif #history > 0 then
        form.streak:SetText(kind and T("Won the last one") or T("Lost the last one"))
        form.streak:SetTextColor(TEXT[1], TEXT[2], TEXT[3])
    else
        form.streak:SetText(T("No battlegrounds recorded yet"))
        form.streak:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
    end
    local run, bestRun, durSum, durN, honSum, honN = 0, 0, 0, 0, 0, 0
    for _, e in ipairs(history) do
        if e.won == true then run = run + 1 if run > bestRun then bestRun = run end elseif e.won == false then run = 0 end
        if Num(e.duration) and e.duration > 0 then durSum, durN = durSum + e.duration, durN + 1 end
        if Num(e.honor) and e.honor > 0 then honSum, honN = honSum + e.honor, honN + 1 end
    end
    form.line1:SetText(#last > 0 and TF("%d won, %d lost in your last %d   ·   Best streak: %d", w20, l20, #last, bestRun) or "")
    form.line2:SetText((durN > 0 and TF("Average match %s", Clock(durSum / durN)) or "")
        .. ((durN > 0 and honN > 0) and "   ·   " or "") .. (honN > 0 and TF("Average honor %s", Commas(honSum / honN)) or ""))

    -- Maps
    local list = MapTable(history)
    for i, r in ipairs(ov.maps.rows) do
        local m = list[i]
        local shown = m ~= nil
        r.name:SetShown(shown) r.bar:SetShown(shown) r.pct:SetShown(shown) r.games:SetShown(shown)
        if m then
            local games = m.won + m.lost
            local pct = games > 0 and m.won / games or 0
            local col = pct >= 0.5 and WIN or LOSS
            r.name:SetText(m.name)
            r.bar:Set(pct, col)
            r.pct:SetText(math.floor(pct * 100 + 0.5) .. "%")
            r.pct:SetTextColor(col[1], col[2], col[3])
            r.games:SetText(games == 1 and T("1 game") or TF("%d games", games))
        end
    end

    -- Records
    local recs = BuildRecords(history, matches)
    if list[1] then table.insert(recs, 1, { T("Favorite map"), list[1].name, TF("%d games", list[1].won + list[1].lost) }) end
    for i, r in ipairs(ov.rec.rows) do
        local x = recs[i]
        r.label:SetText(x and x[1] or "")
        r.value:SetText(x and x[2] or "")
        r.note:SetText(x and x[3] or "")
    end
    if #recs == 0 then ov.rec.rows[1].label:SetText(T("Play a few battlegrounds to set your records.")) end
end

-- ----- This Match -----
local mp = NewPage("match", T("THIS MATCH"))
local MAX_OBJ = 3
do
    -- Picker: previous, the match, next
    mp.prev = Button(mp, "<", 26, 22)
    mp.next = Button(mp, ">", 26, 22)
    mp.next:SetPoint("TOPRIGHT", mp, "TOPRIGHT", 0, 0)
    mp.pick = CreateFrame("Frame", nil, mp, "BackdropTemplate")
    mp.pick:SetSize(300, 22)
    mp.pick:SetPoint("RIGHT", mp.next, "LEFT", -6, 0)
    Skin(mp.pick, { 0, 0, 0, 0.7 }, "trim", 0.6)
    mp.prev:SetPoint("RIGHT", mp.pick, "LEFT", -6, 0)
    mp.pickText = FS(mp.pick, "GameFontHighlight", TEXT)
    mp.pickText:SetPoint("CENTER")
    mp.prev:SetScript("OnClick", function() V.matchIndex = math.max(1, (V.matchIndex or 1) - 1) V.team, V.boardOffset = nil, 0 Render() end)
    mp.next:SetScript("OnClick", function() V.matchIndex = (V.matchIndex or 1) + 1 V.team, V.boardOffset = nil, 0 Render() end)
    mp.live = FS(mp, "GameFontNormal", WIN)
    mp.live:SetPoint("RIGHT", mp.prev, "LEFT", -10, 0)

    -- Banner
    local b = Card(mp.body, 0, 28, CW, 86)
    b.glow = b:CreateTexture(nil, "BACKGROUND", nil, 2)
    b.glow:SetPoint("TOPLEFT", 1, -1)
    b.glow:SetPoint("BOTTOMLEFT", 1, 1)
    b.glow:SetWidth(280)
    b.result = FS(b, FRES)
    b.result:SetPoint("TOPLEFT", 16, -10)
    b.info = FS(b, "GameFontHighlight", TEXT)
    b.info:SetPoint("TOPLEFT", 16, -52)
    b.info2 = FS(b, "GameFontHighlightSmall", MUTED)
    b.info2:SetPoint("TOPLEFT", 16, -70)
    local sx, sw = 340, 250
    b.scoreLabel = Label(b, T("FINAL SCORE"), sx, 12)
    b.aName = FS(b, "GameFontNormal", BLUE) b.aName:SetPoint("TOPLEFT", sx, -30) b.aName:SetText(T("Alliance"))
    b.aVal = FS(b, FSMALL, BLUE, "RIGHT") b.aVal:SetPoint("TOPRIGHT", b, "TOPLEFT", sx + sw, -28)
    b.aBar = Bar(b, sw, 7) b.aBar:SetPoint("TOPLEFT", sx, -48)
    b.hName = FS(b, "GameFontNormal", RED) b.hName:SetPoint("TOPLEFT", sx, -58) b.hName:SetText(T("Horde"))
    b.hVal = FS(b, FSMALL, RED, "RIGHT") b.hVal:SetPoint("TOPRIGHT", b, "TOPLEFT", sx + sw, -56)
    b.hBar = Bar(b, sw, 7) b.hBar:SetPoint("TOPLEFT", sx, -76)
    local rx = CW - 210
    b.rewLabel = Label(b, T("REWARDS"), rx, 12)
    b.rew1 = FS(b, FSMALL) b.rew1:SetPoint("TOPLEFT", rx, -30)
    Theme(b.rew1, "text", "gold", 1)
    b.rew2 = FS(b, "GameFontHighlight", TEXT) b.rew2:SetPoint("TOPLEFT", rx, -52)
    b.rew3 = FS(b, "GameFontHighlightSmall", MUTED) b.rew3:SetPoint("TOPLEFT", rx, -70)
    mp.banner = b

    -- Your match tiles
    mp.youLabel = FS(mp.body, "GameFontNormalSmall", MUTED)
    mp.youLabel:SetPoint("TOPLEFT", 0, -124)
    mp.youLabel:SetText(T("YOUR MATCH"))
    mp.tiles = {}
    for i = 1, 8 do
        local t = CreateFrame("Frame", nil, mp.body, "BackdropTemplate")
        t:SetSize(100, 72)
        Skin(t, { 0, 0, 0, 0.6 }, "trim", 0.45)
        t.label = FS(t, "GameFontNormalSmall", MUTED)
        t.label:SetPoint("TOPLEFT", 8, -8)
        t.value = FS(t, FMID)
        t.value:SetPoint("TOPLEFT", 8, -24)
        Theme(t.value, "text", "gold", 1)
        t.note = FS(t, "GameFontHighlightSmall", MUTED)
        t.note:SetPoint("BOTTOMLEFT", 8, 8)
        t.note:SetPoint("BOTTOMRIGHT", -4, 8)
        t.note:SetJustifyH("LEFT")
        mp.tiles[i] = t
    end
    mp.noMe = FS(mp.body, "GameFontHighlight", MUTED)
    mp.noMe:SetPoint("TOPLEFT", 0, -160)

    -- Team vs team
    local tw = math.floor(CW * 0.56)
    local tv = Card(mp.body, 0, 226, tw, 176)
    Label(tv, T("TEAM VS TEAM"))
    tv.a = FS(tv, "GameFontNormalSmall", BLUE, "RIGHT") tv.a:SetPoint("TOPRIGHT", tv, "TOPLEFT", tw / 2 - 20, -10) tv.a:SetText(T("ALLIANCE"))
    tv.h = FS(tv, "GameFontNormalSmall", RED) tv.h:SetPoint("TOPLEFT", tw / 2 + 20, -10) tv.h:SetText(T("HORDE"))
    tv.rows = {}
    local bw = tw / 2 - 115
    for i = 1, 5 + MAX_OBJ - 1 do
        local r = {}
        local y = 30 + (i - 1) * 19
        r.label = FS(tv, "GameFontHighlightSmall", TEXT, "CENTER")
        r.label:SetPoint("TOP", tv, "TOPLEFT", tw / 2, -y)
        r.label:SetWidth(116)
        r.aBar = Bar(tv, bw, 9, true) r.aBar:SetPoint("TOPRIGHT", tv, "TOPLEFT", tw / 2 - 60, -(y + 2))
        r.hBar = Bar(tv, bw, 9) r.hBar:SetPoint("TOPLEFT", tw / 2 + 60, -(y + 2))
        r.aVal = FS(tv, "GameFontNormalSmall", BLUE, "RIGHT") r.aVal:SetPoint("TOPRIGHT", tv, "TOPLEFT", tw / 2 - 64 - bw, -y)
        r.hVal = FS(tv, "GameFontNormalSmall", RED, "LEFT") r.hVal:SetPoint("TOPLEFT", tw / 2 + 64 + bw, -y)
        tv.rows[i] = r
    end
    mp.tv = tv

    local sx = tw + 12
    local so = Card(mp.body, sx, 226, CW - sx, 176)
    Label(so, T("MATCH STANDOUTS"))
    so.rows = {}
    for i = 1, 6 do
        local r = {}
        local y = 32 + (i - 1) * 23
        r.label = FS(so, "GameFontHighlightSmall", MUTED, "LEFT") r.label:SetPoint("TOPLEFT", 12, -y)
        r.name = FS(so, "GameFontNormal", TEXT, "LEFT") r.name:SetPoint("TOPLEFT", 150, -(y - 1)) r.name:SetWidth(100)
        r.value = FS(so, FSMALL, nil, "RIGHT") r.value:SetPoint("TOPRIGHT", so, "TOPRIGHT", -64, -(y - 2))
        Theme(r.value, "text", "gold", 1)
        r.side = FS(so, "GameFontHighlightSmall", MUTED, "RIGHT") r.side:SetPoint("TOPRIGHT", so, "TOPRIGHT", -12, -y)
        so.rows[i] = r
    end
    mp.so = so

    -- Scoreboard
    local sbY = 414
    local sb = Card(mp.body, 0, sbY, CW, PAGE_H - sbY - 4)
    Label(sb, T("SCOREBOARD"))
    sb.tabs = {}
    for i, def in ipairs({ { 1, T("Alliance") }, { 0, T("Horde") }, { "both", T("Both") } }) do
        local t = Tab(sb, def[2], 86)
        t:SetPoint("TOPLEFT", 110 + (i - 1) * 90, -7)
        t.team = def[1]
        t:SetScript("OnClick", function(self) V.team = self.team V.boardOffset = 0 Render() end)
        sb.tabs[i] = t
    end
    sb.hint = FS(sb, "GameFontHighlightSmall", MUTED, "RIGHT")
    sb.hint:SetPoint("TOPRIGHT", -12, -10)
    sb.hint:SetText(T("Click a column to sort   ·   Mouse wheel to scroll"))
    sb.heads = {}
    sb.rows = {}
    sb.visible = math.floor((PAGE_H - sbY - 4 - 52) / 16)
    for i = 1, sb.visible do
        local r = CreateFrame("Frame", nil, sb)
        r:SetSize(CW - 12, 16)
        r:SetPoint("TOPLEFT", 6, -(50 + (i - 1) * 16))
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints()
        r.cells = {}
        sb.rows[i] = r
    end
    sb:EnableMouseWheel(true)
    sb:SetScript("OnMouseWheel", function(_, delta)
        V.boardOffset = math.max(0, V.boardOffset - delta * 3)
        Render()
    end)
    mp.sb = sb
end

-- Scoreboard columns for one match: fixed ones plus the map's own
local function BoardColumns(m)
    local cols = {
        { key = "name", name = T("NAME"), w = 128, left = true },
        { key = "spec", name = T("SPEC"), w = 96, left = true },
        { key = "kb", name = T("KB"), w = 36 },
        { key = "hk", name = T("HK"), w = 38 },
        { key = "deaths", name = T("DEATHS"), w = 54 },
        { key = "dmg", name = T("DAMAGE"), w = 62, short = true },
        { key = "heal", name = T("HEALING"), w = 64, short = true },
    }
    for c = 1, math.min(MAX_OBJ, #(m.columns or {})) do
        cols[#cols + 1] = { key = "obj", obj = c, name = (m.columns[c] or ""):upper(), w = 104 }
    end
    cols[#cols + 1] = { key = "honor", name = T("HONOR"), w = 50 }
    -- Spread the numbers across the width that's left
    local fixed = 0
    for _, col in ipairs(cols) do fixed = fixed + col.w end
    local spare = (CW - 24) - fixed
    local numeric = #cols - 2
    local x = 6
    for i, col in ipairs(cols) do
        if not col.left then col.w = col.w + spare / numeric end
        col.x = x
        x = x + col.w
    end
    return cols
end

local function Value(p, col)
    if col.key == "obj" then return p.obj and p.obj[col.obj] end
    return p[col.key]
end

local function MatchList()
    local list = BGList("matches")
    local live = nil
    if (V.key == S.GetCharacterKey() or V.key == ALL) and S.IsInPvP and S.IsInPvP() and Stats.ReadMatch then
        local ok, m = pcall(Stats.ReadMatch)
        if ok and m and m.kind ~= "arena" then live = m end
    end
    if live then list[#list + 1] = live end
    return list
end

local function TeamSum(m, faction, pick)
    local total, any, missing = 0, false, false
    for _, p in ipairs(m.players) do
        if p.faction == faction then
            local v = Num(pick(p))
            if v then total, any = total + v, true else missing = true end
        end
    end
    if not any then return nil end
    return total, missing
end

local function RenderMatch()
    local list = MatchList()
    local n = #list
    if V.matchIndex == nil or V.matchIndex > n then V.matchIndex = n end
    if V.matchIndex < 1 then V.matchIndex = math.min(1, n) end
    local m = list[V.matchIndex]
    mp.prev:SetEnabled(V.matchIndex > 1)
    mp.next:SetEnabled(V.matchIndex < n)
    mp.prev:SetAlpha(V.matchIndex > 1 and 1 or 0.4)
    mp.next:SetAlpha(V.matchIndex < n and 1 or 0.4)
    mp.body:SetShown(m ~= nil)
    mp.empty:SetShown(m == nil)
    if not m then
        mp.pickText:SetText(T("No matches yet"))
        mp.live:SetText("")
        mp.empty:SetText(T("Play a battleground and the full scoreboard shows up here, live while you play and saved after. Your most recent matches are kept."))
        return
    end
    mp.pickText:SetText((m.map or T("Unknown")) .. "   ·   " .. (m.live and T("Now") or When(m.time)))
    mp.live:SetText(m.live and T("LIVE") or TF("%d of %d", V.matchIndex, n))
    mp.live:SetTextColor(m.live and WIN[1] or MUTED[1], m.live and WIN[2] or MUTED[2], m.live and WIN[3] or MUTED[3])

    local my = m.myFaction or 1
    local me = MyRow(m)

    -- Banner
    local b = mp.banner
    local res, col
    if m.live then res, col = T("IN PROGRESS"), GOLDT
    elseif m.won == true then res, col = T("VICTORY"), WIN
    elseif m.won == false then res, col = T("DEFEAT"), LOSS
    else res, col = T("MATCH OVER"), GOLDT end
    b.result:SetText(res)
    b.result:SetTextColor(col[1], col[2], col[3])
    Gradient(b.glow, "HORIZONTAL", col[1], col[2], col[3], 0.35, col[1], col[2], col[3], 0)
    b.info:SetText((m.map or T("Unknown")) .. "   ·   " .. Clock(m.duration) .. "   ·   " .. T("Battleground"))
    b.info2:SetText(((me and me.spec) or m.mySpec) and (TF("You played %s", (me and me.spec) or m.mySpec) .. "   ·   " .. TeamName(my)) or TeamName(my))
    local a, h = Num(m.scoreA), Num(m.scoreH)
    local showScore = a ~= nil and h ~= nil
    for _, o in ipairs({ b.scoreLabel, b.aName, b.aVal, b.aBar, b.hName, b.hVal, b.hBar }) do o:SetShown(showScore) end
    if showScore then
        local cap = Num(m.scoreMax)
        if not cap or cap <= 0 then cap = math.max(a, h, 1) end
        b.scoreLabel:SetText(m.live and "SCORE" or T("FINAL SCORE"))
        b.aVal:SetText(Commas(a)) b.hVal:SetText(Commas(h))
        b.aBar:Set(a / cap, BLUE) b.hBar:Set(h / cap, RED)
    end
    local honor = Num(m.honor) or (me and Num(me.honor))
    b.rewLabel:SetShown(not m.live)
    b.rew1:SetText((not m.live and honor and honor > 0) and TF("+%s honor", Commas(honor)) or "")
    b.rew2:SetText((not m.live and Num(m.conquest) and m.conquest > 0) and TF("+%s conquest", Commas(m.conquest)) or "")
    local rc = me and Num(me.ratingChange)
    b.rew3:SetText((rc and rc ~= 0) and TF("Rating %s", (rc > 0 and "+" or "") .. rc) or "")

    -- Your match tiles, with where you ranked on your team
    local function Rank(field, obj, ascending)
        local mine = me and (obj and me.obj and me.obj[obj] or me[field])
        mine = Num(mine)
        if not mine then return nil end
        local better = 1
        for _, p in ipairs(m.players) do
            if p.faction == my and p ~= me then
                local v = Num(obj and p.obj and p.obj[obj] or p[field])
                if v and ((ascending and v < mine) or (not ascending and v > mine)) then better = better + 1 end
            end
        end
        return better
    end
    local tiles = {
        { T("KILLING BLOWS"), "kb" }, { T("HONOR KILLS"), "hk" }, { T("DEATHS"), "deaths", nil, true },
        { T("DAMAGE"), "dmg", nil, false, true }, { T("HEALING"), "heal", nil, false, true },
    }
    for c = 1, math.min(2, #(m.columns or {})) do
        tiles[#tiles + 1] = { (m.columns[c] or ""):upper(), nil, c }
    end
    tiles[#tiles + 1] = { T("HONOR"), "honor", nil, false, false, true }
    mp.noMe:SetShown(me == nil)
    mp.noMe:SetText(T("Your line isn't on the scoreboard yet. It fills in once the game shares it."))
    local count = #tiles
    local tw = (CW - (count - 1) * 8) / count
    for i, t in ipairs(mp.tiles) do
        local def = tiles[i]
        t:SetShown(def ~= nil and me ~= nil)
        if def and me then
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", mp.body, "TOPLEFT", (i - 1) * (tw + 8), -140)
            t:SetWidth(tw)
            t.label:SetText(def[1])
            t.label:SetWidth(tw - 12)
            local v = def[3] and me.obj and me.obj[def[3]] or me[def[2]]
            t.value:SetText(def[5] and Short(v) or Commas(v))
            local r = (not def[6]) and Rank(def[2], def[3], def[4]) or nil
            if r then
                if def[4] then
                    t.note:SetText(r == 1 and T("fewest on team") or TF("%s fewest", Ordinal(r)))
                else
                    t.note:SetText(TF("%s on team", Ordinal(r)))
                end
                local c = (r == 1) and WIN or MUTED
                t.note:SetTextColor(c[1], c[2], c[3])
            else
                t.note:SetText("")
            end
        end
    end

    -- Team vs team
    local rows = {
        { T("Killing Blows"), function(p) return p.kb end },
        { T("Honorable Kills"), function(p) return p.hk end },
        { T("Deaths"), function(p) return p.deaths end },
        { T("Damage"), function(p) return p.dmg end, true },
        { T("Healing"), function(p) return p.heal end, true },
    }
    for c = 1, math.min(MAX_OBJ - 1, #(m.columns or {})) do
        rows[#rows + 1] = { m.columns[c], function(p) return p.obj and p.obj[c] end }
    end
    for i, r in ipairs(mp.tv.rows) do
        local def = rows[i]
        local shown = def ~= nil
        for _, o in ipairs({ r.label, r.aBar, r.hBar, r.aVal, r.hVal }) do o:SetShown(shown) end
        if def then
            local av = TeamSum(m, 1, def[2])
            local hv = TeamSum(m, 0, def[2])
            r.label:SetText(def[1])
            local fmt = def[3] and Short or Commas
            r.aVal:SetText(av and fmt(av) or "?")
            r.hVal:SetText(hv and fmt(hv) or "?")
            local tot = (av or 0) + (hv or 0)
            r.aBar:Set(tot > 0 and (av or 0) / tot or 0, BLUE)
            r.hBar:Set(tot > 0 and (hv or 0) / tot or 0, RED)
        end
    end

    -- Standouts: who led the whole match
    local stand = {
        { T("Top damage"), function(p) return p.dmg end, true },
        { T("Top healing"), function(p) return p.heal end, true },
        { T("Most killing blows"), function(p) return p.kb end },
        { T("Most honorable kills"), function(p) return p.hk end },
        { T("Fewest deaths"), function(p) return p.deaths end, false, true },
    }
    if m.columns and m.columns[1] then
        stand[#stand + 1] = { TF("Most %s", m.columns[1]:lower()), function(p) return p.obj and p.obj[1] end }
    end
    for i, r in ipairs(mp.so.rows) do
        local def = stand[i]
        local best, who
        if def then
            for _, p in ipairs(m.players) do
                local v = Num(def[2](p))
                if v and (best == nil or (def[4] and v < best) or (not def[4] and v > best)) then best, who = v, p end
            end
        end
        if def and who and (def[4] or best > 0) then
            r.label:SetText(def[1])
            r.name:SetText(who.short or who.name)
            r.name:SetTextColor(ClassColor(who.class))
            r.value:SetText(def[3] and Short(best) or Commas(best))
            if who == me then
                r.side:SetText("you") r.side:SetTextColor(WIN[1], WIN[2], WIN[3])
            else
                local c = TeamColor(who.faction)
                r.side:SetText(TeamName(who.faction)) r.side:SetTextColor(c[1], c[2], c[3])
            end
        else
            r.label:SetText(def and def[1] or "") r.name:SetText(def and "?" or "") r.value:SetText("") r.side:SetText("")
            r.name:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
        end
    end

    -- Scoreboard
    local sb = mp.sb
    if V.team == nil then V.team = my end
    for _, t in ipairs(sb.tabs) do
        local c = (t.team == 1 and BLUE) or (t.team == 0 and RED) or K.P.accent or BLUE
        t:SetOn(V.team == t.team, c)
    end
    local cols = BoardColumns(m)
    for i, col in ipairs(cols) do
        local hdr = sb.heads[i]
        if not hdr then
            hdr = CreateFrame("Button", nil, sb)
            hdr:SetHeight(16)
            hdr.t = FS(hdr, "GameFontNormalSmall", MUTED)
            hdr.t:SetAllPoints()
            hdr:SetScript("OnClick", function(self)
                local key = self.col.key == "obj" and ("obj" .. self.col.obj) or self.col.key
                if V.sortKey == key then V.sortDesc = not V.sortDesc
                else V.sortKey, V.sortDesc = key, not (key == "name" or key == "spec" or key == "deaths") end
                Render()
            end)
            sb.heads[i] = hdr
        end
        hdr.col = col
        hdr:ClearAllPoints()
        hdr:SetPoint("TOPLEFT", sb, "TOPLEFT", col.x + 6, -32)
        hdr:SetWidth(col.w - 6)
        hdr.t:SetJustifyH(col.left and "LEFT" or "RIGHT")
        local key = col.key == "obj" and ("obj" .. col.obj) or col.key
        local arrow = (V.sortKey == key) and (V.sortDesc and " v" or " ^") or ""
        hdr.t:SetText(col.name .. arrow)
        local c = (V.sortKey == key) and GOLDT or MUTED
        hdr.t:SetTextColor(c[1], c[2], c[3])
        hdr:Show()
    end
    for i = #cols + 1, #sb.heads do sb.heads[i]:Hide() end

    local shown = {}
    for _, p in ipairs(m.players) do
        if V.team == "both" or p.faction == V.team then shown[#shown + 1] = p end
    end
    local sortCol
    for _, col in ipairs(cols) do
        local key = col.key == "obj" and ("obj" .. col.obj) or col.key
        if key == V.sortKey then sortCol = col end
    end
    if sortCol then
        table.sort(shown, function(x, y)
            local a1, b1 = Value(x, sortCol), Value(y, sortCol)
            if type(a1) == "string" or type(b1) == "string" then
                a1, b1 = tostring(a1 or ""), tostring(b1 or "")
            else
                a1, b1 = Num(a1) or -1, Num(b1) or -1
            end
            if a1 == b1 then return (x.short or "") < (y.short or "") end
            if V.sortDesc then return a1 > b1 end
            return a1 < b1
        end)
    end
    V.boardOffset = math.max(0, math.min(V.boardOffset, #shown - sb.visible))
    for i, r in ipairs(sb.rows) do
        local p = shown[i + V.boardOffset]
        r:SetShown(p ~= nil)
        if p then
            if p == me then r.bg:SetColorTexture(1, 0.82, 0.3, 0.13)
            elseif i % 2 == 1 then r.bg:SetColorTexture(1, 1, 1, 0.03)
            else r.bg:SetColorTexture(0, 0, 0, 0) end
            for c, col in ipairs(cols) do
                local cell = r.cells[c]
                if not cell then
                    cell = FS(r, "GameFontHighlightSmall", TEXT)
                    r.cells[c] = cell
                end
                cell:ClearAllPoints()
                cell:SetPoint("LEFT", r, "LEFT", col.x, 0)
                cell:SetWidth(col.w - 6)
                cell:SetJustifyH(col.left and "LEFT" or "RIGHT")
                local v = Value(p, col)
                if col.key == "name" then
                    cell:SetText((p.short or p.name or "?") .. (p == me and ("  " .. T("(you)")) or ""))
                    cell:SetTextColor(ClassColor(p.class))
                elseif col.key == "spec" then
                    cell:SetText(v or "")
                    cell:SetTextColor(TEXT[1], TEXT[2], TEXT[3])
                else
                    cell:SetText(col.short and Short(v) or Commas(v))
                    local key = col.key == "obj" and ("obj" .. col.obj) or col.key
                    local c2 = (key == V.sortKey) and GOLDT or TEXT
                    cell:SetTextColor(c2[1], c2[2], c2[3])
                end
                cell:Show()
            end
            for c = #cols + 1, #r.cells do r.cells[c]:Hide() end
        end
    end
end

-- ----- Match History -----
local hp = NewPage("history", T("MATCH HISTORY"))
do
    hp.reset = Button(hp, T("Reset History"), 130, 22)
    hp.reset:SetPoint("TOPRIGHT", hp, "TOPRIGHT", 0, 0)
    hp.reset:SetScript("OnClick", function()
        if V.key == ALL then
            print(S.CHAT_TAG .. T("Pick one character in the sidebar to reset their history."))
            return
        end
        Stats.ResetHistory(V.key)
    end)
    hp.note = FS(hp, "GameFontHighlightSmall", MUTED, "RIGHT")
    hp.note:SetPoint("RIGHT", hp.reset, "LEFT", -12, 0)
    hp.note:SetText(T("Click a match for its full scoreboard   ·   Mouse wheel to scroll"))

    local card = Card(hp.body, 0, 28, CW, PAGE_H - 32)
    hp.card = card
    hp.cols = {
        { T("RESULT"), 64, true }, { T("MAP"), 170, true }, { T("LENGTH"), 66 }, { T("KB"), 50 }, { T("DEATHS"), 64 },
        { T("DAMAGE"), 80 }, { T("HEALING"), 80 }, { T("HONOR"), 70 }, { "WHEN", CW - 24 - 644 },
    }
    local x = 12
    for _, c in ipairs(hp.cols) do
        c.x = x
        local t = FS(card, "GameFontNormalSmall", MUTED, c[3] and "LEFT" or "RIGHT")
        t:SetPoint("TOPLEFT", card, "TOPLEFT", x, -12)
        t:SetWidth(c[2] - 8)
        t:SetText(c[1])
        x = x + c[2]
    end
    hp.rows = {}
    hp.visible = math.floor((PAGE_H - 32 - 40) / 22)
    for i = 1, hp.visible do
        local r = CreateFrame("Button", nil, card)
        r:SetSize(CW - 12, 22)
        r:SetPoint("TOPLEFT", 6, -(32 + (i - 1) * 22))
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints()
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints()
        r.hl:SetColorTexture(1, 1, 1, 0.08)
        r.cells = {}
        for c, col in ipairs(hp.cols) do
            local t = FS(r, "GameFontHighlight", TEXT, col[3] and "LEFT" or "RIGHT")
            t:SetPoint("LEFT", r, "LEFT", col.x - 6, 0)
            t:SetWidth(col[2] - 8)
            r.cells[c] = t
        end
        r:SetScript("OnClick", function(self)
            if not self.matchTime then return end
            Stats.OpenMatch(self.matchTime, true)
        end)
        r:SetScript("OnEnter", function(self)
            if self.matchTime then return end
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            GameTooltip:AddLine(T("No full scoreboard for this one"), 1, 1, 1)
            GameTooltip:AddLine(T("Full scoreboards are kept for your most recent matches. Set how many on the PvP Stats settings page."), 1, 0.82, 0, true)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", GameTooltip_Hide)
        hp.rows[i] = r
    end
    card:EnableMouseWheel(true)
    card:SetScript("OnMouseWheel", function(_, delta)
        V.historyOffset = math.max(0, V.historyOffset - delta * 4)
        Render()
    end)
end

local function RenderHistory()
    local history = BGList("history")
    local matches = BGList("matches")
    local byTime = {}
    for _, m in ipairs(matches) do if m.time then byTime[m.time] = m end end
    hp.body:SetShown(#history > 0)
    hp.empty:SetShown(#history == 0)
    hp.empty:SetText(T("No battlegrounds recorded yet. Every battleground you finish shows up here."))
    local n = #history
    V.historyOffset = math.max(0, math.min(V.historyOffset, n - hp.visible))
    for i, r in ipairs(hp.rows) do
        local e = history[n - V.historyOffset - i + 1]   -- newest first
        r:SetShown(e ~= nil)
        if e then
            local m = e.time and byTime[e.time]
            local me = m and MyRow(m)
            r.matchTime = m and m.time or nil
            r.bg:SetColorTexture(1, 1, 1, (i % 2 == 1) and 0.03 or 0)
            local res = (e.won == true and T("Won")) or (e.won == false and T("Lost")) or T("Done")
            local rc = (e.won == true and WIN) or (e.won == false and LOSS) or MUTED
            local vals = {
                res, e.map or T("Unknown"), Clock(e.duration),
                me and Commas(me.kb) or "", me and Commas(me.deaths) or "",
                me and Short(me.dmg) or "", me and Short(me.heal) or "",
                (Num(e.honor) and e.honor > 0) and ("+" .. Commas(e.honor)) or "", When(e.time),
            }
            for c, t in ipairs(r.cells) do
                t:SetText(vals[c])
                if c == 1 then t:SetTextColor(rc[1], rc[2], rc[3])
                elseif c == 8 then t:SetTextColor(0.3, 0.75, 1)
                elseif c == 9 then t:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
                else t:SetTextColor(TEXT[1], TEXT[2], TEXT[3]) end
            end
            r:SetAlpha(m and 1 or 0.75)
        end
    end
end

-- ----- Records -----
local rp = NewPage("records", T("RECORDS"))
do
    local w = (CW - 24) / 3
    rp.cards = {}
    for i, title in ipairs({ T("PERSONAL RECORDS"), "CAREER", "RATED" }) do
        local c = Card(rp.body, (i - 1) * (w + 12), 28, w, PAGE_H - 32)
        Label(c, title)
        c.rows = {}
        for j = 1, 22 do
            local r = {}
            local y = 34 + (j - 1) * 25
            r.label = FS(c, "GameFontHighlight", TEXT, "LEFT")
            r.label:SetPoint("TOPLEFT", 12, -y)
            r.label:SetWidth(w - 90)
            r.value = FS(c, "GameFontNormal", GOLDT, "RIGHT")
            r.value:SetPoint("TOPRIGHT", c, "TOPRIGHT", -12, -y)
            r.value:SetWidth(80)
            r.note = FS(c, "GameFontHighlightSmall", MUTED, "LEFT")
            r.note:SetPoint("TOPLEFT", 12, -(y + 13))
            c.rows[j] = r
        end
        rp.cards[i] = c
    end
end

local function FillCard(card, rows)
    local j = 1
    for _, x in ipairs(rows) do
        local r = card.rows[j]
        if not r then break end
        if x == "" then
            r.label:SetText("") r.value:SetText("") r.note:SetText("")
        elseif x.head then
            r.label:SetText(x.head)
            r.label:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
            r.value:SetText("") r.note:SetText("")
        else
            r.label:SetText(x[1])
            r.label:SetTextColor(TEXT[1], TEXT[2], TEXT[3])
            r.value:SetText(x[2] ~= nil and tostring(x[2]) or "?")
            r.note:SetText("")
        end
        j = j + 1
    end
    for k = j, #card.rows do
        local r = card.rows[k]
        r.label:SetText("") r.value:SetText("") r.note:SetText("")
    end
end

local function Val(v)
    if v == nil or v == "N/A" or v == "--" then return "?" end
    if type(v) == "number" then return Commas(v) end
    local n = tonumber(v)
    if n then return Commas(n) end
    return tostring(v)
end

local function RenderRecords()
    local history = BGList("history")
    local matches = BGList("matches")
    local recs = BuildRecords(history, matches)
    local list = MapTable(history)
    local rows = {}
    for _, x in ipairs(recs) do
        rows[#rows + 1] = { x[1] .. ((x[3] and x[3] ~= "") and ("   |cff9d978b" .. x[3] .. "|r") or ""), x[2] }
    end
    if list[1] then rows[#rows + 1] = { T("Favorite map") .. "   |cff9d978b" .. list[1].name .. "|r", TF("%d games", list[1].won + list[1].lost) } end
    local bestMap, bestPct
    for _, mm in ipairs(list) do
        local g = mm.won + mm.lost
        if g >= 5 then
            local pct = mm.won / g
            if not bestPct or pct > bestPct then bestMap, bestPct = mm.name, pct end
        end
    end
    if bestMap then rows[#rows + 1] = { T("Best map") .. "   |cff9d978b" .. bestMap .. ", " .. T("5+ games") .. "|r", math.floor(bestPct * 100 + 0.5) .. "%" } end
    if #rows == 0 then rows[1] = { T("Play a few battlegrounds to set records"), "" } end
    FillCard(rp.cards[1], rows)

    local c = V.key ~= ALL and Chars()[V.key] or nil
    if c then
        FillCard(rp.cards[2], {
            { head = T("BATTLEGROUNDS") },
            { T("Played"), Val(c.bgPlayed) }, { T("Won"), Val(c.bgWon) }, { T("Lost"), Val(c.bgLost) },
            "",
            { head = T("KILLS") },
            { T("Honorable kills"), Val(c.totalHonorableKills) },
            { T("In battlegrounds"), Val(c.battlegroundHonorableKills) },
            { T("Killing blows"), Val(c.totalKillingBlowsValue) },
            { T("In battlegrounds"), Val(c.battlegroundKillingBlowsValue) },
            { T("Total kills"), Val(c.totalKillsValue) },
            "",
            { head = T("DEATHS") },
            { T("Total deaths"), Val(c.totalDeathsValue) },
            { T("In battlegrounds"), Val(c.battlegroundDeathsValue) },
        })
        FillCard(rp.cards[3], {
            { head = T("SOLO BATTLEGROUND BLITZ") },
            { T("Rating"), Val(c.blitzRating) }, { T("Season best"), Val(c.bestRatingValue) },
            { T("Rank"), Val(c.currentRankValue) }, { T("Games won"), Val(c.gamesWonValue) },
            { T("Games played"), Val(c.gamesPlayedValue) }, { T("Most played spec"), Val(c.mostPlayedSpecValue) },
            "",
            { head = T("SOLO SHUFFLE") },
            { T("Rating"), Val(c.soloShuffleRatingValue) }, { T("Season best"), Val(c.shuffleBestRatingValue) },
            { T("Rounds won"), Val(c.shuffleRoundsWonValue) }, { T("Rounds played"), Val(c.shuffleRoundsPlayedValue) },
            { T("Most played spec"), Val(c.shuffleMostPlayedSpecValue) },
            "",
            { head = T("CONQUEST") },
            { T("Conquest"), Val(c.conquestValue) }, { T("This week"), Val(c.conquestCapValue) },
        })
    else
        local played, won, hk = 0, 0, 0
        for _, ch in pairs(Chars()) do
            played = played + (tonumber(ch.bgPlayed) or 0)
            won = won + (tonumber(ch.bgWon) or 0)
            hk = hk + (tonumber(ch.totalHonorableKills) or 0)
        end
        FillCard(rp.cards[2], {
            { head = T("ALL CHARACTERS") },
            { T("Battlegrounds played"), Commas(played) }, { T("Won"), Commas(won) }, { T("Lost"), Commas(played - won) },
            { T("Honorable kills"), Commas(hk) },
        })
        FillCard(rp.cards[3], { { head = T("Pick a character to see their rated stats.") } })
    end
end

-- ----- Trends -----
-- Win rate by the spec you played, by time of day and by day of the week,
-- from your saved matches. Matches from before the spec was saved take it
-- from their saved scoreboard when there is one.
local tp = NewPage("trends", T("TRENDS"))
do
    local w = (CW - 24) / 3
    tp.cards = {}
    for i, title in ipairs({ T("BY SPEC"), T("BY TIME OF DAY"), T("BY DAY OF THE WEEK") }) do
        local c = Card(tp.body, (i - 1) * (w + 12), 28, w, PAGE_H - 32)
        Label(c, title)
        c.rows = {}
        for j = 1, 22 do
            local r = {}
            local y = 34 + (j - 1) * 25
            r.label = FS(c, "GameFontHighlight", TEXT, "LEFT")
            r.label:SetPoint("TOPLEFT", 12, -y)
            r.label:SetWidth(w - 90)
            r.value = FS(c, "GameFontNormal", GOLDT, "RIGHT")
            r.value:SetPoint("TOPRIGHT", c, "TOPRIGHT", -12, -y)
            r.value:SetWidth(80)
            r.note = FS(c, "GameFontHighlightSmall", MUTED, "LEFT")
            r.note:SetPoint("TOPLEFT", 12, -(y + 13))
            c.rows[j] = r
        end
        tp.cards[i] = c
    end
end

local WEEKDAYS = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
local DAY_PARTS = {
    { key = "Morning",   from = 6,  to = 12 },
    { key = "Afternoon", from = 12, to = 18 },
    { key = "Evening",   from = 18, to = 24 },
    { key = "Night",     from = 0,  to = 6 },
}

-- One row: label with games played, win rate as the value. The best group
-- with at least 5 games gets a star.
local function TrendRows(groups, order, best)
    local rows = {}
    for _, key in ipairs(order) do
        local g = groups[key]
        if g and g.games > 0 then
            local decided = g.won + g.lost
            local pct = decided > 0 and (math.floor(g.won / decided * 100 + 0.5) .. "%") or "?"
            local star = (best and key == best) and " |cffffd100*|r" or ""
            local label = (g.label or key) .. star .. "   |cff9d978b"
                .. (g.games == 1 and T("1 game") or TF("%d games", g.games)) .. "|r"
            rows[#rows + 1] = { label, pct }
        end
    end
    return rows
end

local function Best(groups)
    local bestKey, bestPct
    for key, g in pairs(groups) do
        local decided = g.won + g.lost
        if decided >= 5 then
            local pct = g.won / decided
            if not bestPct or pct > bestPct then bestKey, bestPct = key, pct end
        end
    end
    return bestKey
end

local function Add(groups, key, label, e)
    local g = groups[key]
    if not g then g = { games = 0, won = 0, lost = 0, label = label }; groups[key] = g end
    g.games = g.games + 1
    if e.won == true then g.won = g.won + 1 elseif e.won == false then g.lost = g.lost + 1 end
end

local function RenderTrends()
    local history = BGList("history")
    local matches = BGList("matches")
    if #history == 0 then
        tp.body:Hide()
        tp.empty:SetText(T("No battlegrounds recorded yet. Every battleground you finish shows up here."))
        tp.empty:Show()
        return
    end
    -- Specs saved with older matches live in their scoreboards
    local specAt = {}
    for _, m in ipairs(matches) do
        if m.time and m.mySpec then specAt[m.time] = m.mySpec end
    end

    local bySpec, specOrder = {}, {}
    local byPart, byDay = {}, {}
    for _, e in ipairs(history) do
        local spec = e.spec or (e.time and specAt[e.time])
        if spec then
            if not bySpec[spec] then specOrder[#specOrder + 1] = spec end
            Add(bySpec, spec, spec, e)
        end
        if e.time then
            local okD, t = pcall(date, "*t", e.time)
            if okD and type(t) == "table" then
                for _, part in ipairs(DAY_PARTS) do
                    if t.hour >= part.from and t.hour < part.to then
                        Add(byPart, part.key, T(part.key), e)
                        break
                    end
                end
                local day = WEEKDAYS[t.wday]
                if day then Add(byDay, day, T(day), e) end
            end
        end
    end
    table.sort(specOrder, function(a, b) return bySpec[a].games > bySpec[b].games end)

    local specRows = TrendRows(bySpec, specOrder, Best(bySpec))
    if #specRows == 0 then specRows[1] = { T("Play a few battlegrounds to see this"), "" } end
    local partOrder = {}
    for _, part in ipairs(DAY_PARTS) do partOrder[#partOrder + 1] = part.key end
    local partRows = TrendRows(byPart, partOrder, Best(byPart))
    partRows[#partRows + 1] = ""
    for _, part in ipairs(DAY_PARTS) do
        partRows[#partRows + 1] = { head = TF("%s: %d:00 to %d:00", T(part.key), part.from, part.to % 24) }
    end
    local dayRows = TrendRows(byDay, WEEKDAYS, Best(byDay))
    dayRows[#dayRows + 1] = ""
    dayRows[#dayRows + 1] = { head = T("* best win rate, 5+ games") }

    FillCard(tp.cards[1], specRows)
    FillCard(tp.cards[2], partRows)
    FillCard(tp.cards[3], dayRows)
end

-- ========== Drawing ==========
local function SidebarAndHeader()
    local list = Stats.CharacterList()
    local mine = S.GetCharacterKey()
    -- Characters under level 10 can't join battlegrounds, so they're left
    -- out. A character saved before levels were kept still shows.
    local function CanPvP(k)
        local c = Chars()[k]
        local level = c and tonumber(c.level)
        return not (level and level < MIN_PVP_LEVEL)
    end
    local keys = {}
    if mine and Chars()[mine] and CanPvP(mine) then keys[1] = mine end
    for _, k in ipairs(list) do if k ~= mine and CanPvP(k) then keys[#keys + 1] = k end end
    local listed = false
    for _, k in ipairs(keys) do if k == V.key then listed = true break end end
    if V.key == nil or (V.key ~= ALL and not listed) then V.key = keys[1] or ALL end

    -- More characters than rows: the one you're on stays at the top and
    -- the rest scroll with the mouse wheel
    local pinned = (mine and keys[1] == mine) and 1 or 0
    local scrollable = #keys - pinned
    local rowsFree = MAX_CHARS - pinned
    V.charMaxOffset = math.max(0, scrollable - rowsFree)
    V.charOffset = math.max(0, math.min(V.charOffset or 0, V.charMaxOffset))
    local shown = {}
    if pinned == 1 then shown[1] = keys[1] end
    for n = pinned + 1 + V.charOffset, #keys do
        if #shown >= MAX_CHARS then break end
        shown[#shown + 1] = keys[n]
    end
    if #keys > MAX_CHARS then
        charLabel:SetText(TF("CHARACTERS (%d)", #keys) .. "  |cff9d978b"
            .. TF("%d of %d", V.charOffset + 1, V.charMaxOffset + 1) .. "|r")
    else
        charLabel:SetText(T("CHARACTER"))
    end

    local i = 0
    for _, k in ipairs(shown) do
        i = i + 1
        local b = charButtons[i]
        local c = Chars()[k]
        local cc = c and c.classColor
        b.key = k
        b.t:SetText(k:match("^[^%-]+") or k)
        local r, g, bl = (cc and cc.r) or TEXT[1], (cc and cc.g) or TEXT[2], (cc and cc.b) or TEXT[3]
        b.t:SetTextColor(r, g, bl)
        b.dot:SetColorTexture(r, g, bl, 1)
        b.hl:SetShown(V.key == k)
        b:Show()
    end
    i = i + 1
    local all = charButtons[i]
    all.key = ALL
    all.t:SetText(T("All Characters"))
    all.t:SetTextColor(TEXT[1], TEXT[2], TEXT[3])
    all.dot:SetColorTexture(TEXT[1], TEXT[2], TEXT[3], 1)
    all.hl:SetShown(V.key == ALL)
    all:Show()
    for j = i + 1, #charButtons do charButtons[j]:Hide() end

    local y = 28 + i * 23 + 10
    pageLine:ClearAllPoints()
    pageLine:SetPoint("TOPLEFT", side, "TOPLEFT", 12, -y)
    pageLine:SetPoint("TOPRIGHT", side, "TOPRIGHT", -12, -y)
    pageLabel:ClearAllPoints()
    pageLabel:SetPoint("TOPLEFT", side, "TOPLEFT", 12, -(y + 12))
    pageLabel:SetText(T("PAGES"))
    for n, b in ipairs(pageButtons) do
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", side, "TOPLEFT", 6, -(y + 30 + (n - 1) * 31))
        local on = (b.key == V.page)
        b.fill:SetShown(on)
        b.edge:SetShown(on)
        b.t:SetTextColor(on and 1 or TEXT[1], on and 1 or TEXT[2], on and 1 or TEXT[3])
    end

    -- Header line about the character
    local c = V.key ~= ALL and Chars()[V.key] or nil
    if c then
        local name = V.key:match("^[^%-]+") or V.key
        local class = c.class and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[c.class]
            or (c.class and (c.class:sub(1, 1) .. c.class:sub(2):lower():gsub("knight", " Knight"):gsub("hunter", " Hunter"))) or ""
        local bits = { name }
        if Num(c.level) then bits[#bits + 1] = TF("Level %s", c.level) .. " " .. (c.specName and (c.specName .. " ") or "") .. class end
        if c.faction then bits[#bits + 1] = c.faction end
        V.who:SetText(table.concat(bits, "   ·   "))
        V.updated:SetText(c.lastUpdated and TF("Updated %s", When(c.lastUpdated)) or "")
    else
        V.who:SetText(T("All Characters"))
        V.updated:SetText(T("Every character you've logged in with Incoming-BG"))
    end

    -- Session (only ever the character you're on)
    local s = Stats.Session()
    sess.w:SetText(tostring(s.wins))
    sess.l:SetText(tostring(s.losses))
    sess.honor:SetText(TF("+%s honor", Commas(s.honor)) .. ((s.conquest or 0) > 0 and ("   " .. TF("+%s conquest", Commas(s.conquest))) or ""))
    local hours = (time() - (s.startedAt or time())) / 3600
    sess.rate:SetText(hours >= 0.1 and TF("%s honor an hour", Commas(s.honor / hours)) or T("Just logged in"))
end

Render = function()
    if not f:IsShown() then return end
    K.ApplyTheme()
    SidebarAndHeader()
    for key, p in pairs(pages) do p:SetShown(key == V.page) end
    local p = pages[V.page]
    p.body:Show()
    p.empty:Hide()
    if V.page == "overview" then RenderOverview()
    elseif V.page == "match" then RenderMatch()
    elseif V.page == "history" then RenderHistory()
    elseif V.page == "records" then RenderRecords()
    elseif V.page == "trends" then RenderTrends() end
end

-- Live match: the scoreboard refreshes every few seconds while you watch
local liveTick = 0
f:SetScript("OnUpdate", function(_, elapsed)
    if V.page ~= "match" then return end
    if not (S.IsInPvP and S.IsInPvP()) then return end
    liveTick = liveTick + elapsed
    local every = tonumber(addonNamespace.IncDB and addonNamespace.IncDB.statsLiveRefresh) or 3
    if liveTick < math.max(2, every) then return end
    liveTick = 0
    pcall(RequestBattlefieldScoreData)
    pcall(Render)
end)

local function FitScale()
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    local scale = 1
    if sw and sh and sw > 0 and sh > 0 then scale = math.min(1, (sh - 40) / H, (sw - 40) / W) end
    f:SetScale(math.max(0.6, scale))
end

f:SetScript("OnShow", function()
    FitScale()
    V.key = S.GetCharacterKey()
    V.team, V.boardOffset, V.historyOffset = nil, 0, 0
    V.page = (addonNamespace.IncDB and addonNamespace.IncDB.statsStartPage == "match") and "match" or "overview"
    V.matchIndex = nil
    -- In a battleground the live match is what you want to see
    if S.IsInPvP and S.IsInPvP() then V.page, V.matchIndex = "match", nil end
    Stats.RequestRefresh(0)
    pcall(RequestBattlefieldScoreData)
    Render()
end)
f:SetScript("OnHide", GameTooltip_Hide)

-- ========== What the rest of the addon uses ==========
Stats.frame = f
Stats.Render = function() if f:IsShown() then Render() end end

-- Opens This Match on the saved match that ended at matchTime (the newest
-- when nil). Used by the history rows and the summary's Full Match button.
function Stats.OpenMatch(matchTime, keepCharacter)
    local key = keepCharacter and V.key or S.GetCharacterKey()
    if not f:IsShown() then f:Show() end
    V.key = key
    V.page = "match"
    V.matchIndex, V.team, V.boardOffset = nil, nil, 0
    if matchTime then
        local list = MatchList()
        for i, m in ipairs(list) do
            if m.time == matchTime then V.matchIndex = i end
        end
    end
    Render()
end

function Stats.ShowPage(page)
    V.page = page or "overview"
    if not f:IsShown() then f:Show() else Render() end
end

end)()
