-- Incoming-BG: SettingsUI.lua
-- Incoming-BG's own settings window.
--
-- The Horde and Alliance flags hang across the top, the same scene is
-- blurred behind the whole window, and the colors follow your character's
-- faction: blood red and bronze for the Horde, royal blue and gold for the
-- Alliance, each with its crest faded into the page. Titles use Cinzel,
-- shipped in the Fonts folder (SIL Open Font License, see Cinzel-OFL.txt).
--
-- It draws the same settings table the addon has always used (Options.lua),
-- so every setting lives in one place and new ones show up here by
-- themselves. Pages run down the left side, a search box finds any setting
-- on any page, preview buttons sit under the title, and the window can be
-- dragged and resized and remembers both.
--
-- Open it with /inc config, a right click on the minimap button, or the
-- button on the Incoming-BG page in the game's own Settings.

local addonName, addonNamespace = ...

-- The add-on's own tooltip instead of the game's shared one (Gamepad.lua)
local GameTooltip, GameTooltip_Hide = addonNamespace.Tooltip, addonNamespace.TooltipHide
local T, TF = addonNamespace.T, addonNamespace.TF   -- translations
local S = addonNamespace.S

local APP_NAME = S.APP_NAME
local AceConfigRegistry = S.AceConfigRegistry
local CHAT_TAG = S.CHAT_TAG

local UI = {}
addonNamespace.SettingsUI = UI
S.SettingsUI = UI

-- ========== Sizes ==========
local DEFAULT_W, DEFAULT_H = 900, 720
local MIN_W, MIN_H = 820, 560
local MAX_W, MAX_H = 1500, 1100
local HEADER_H = 196
local EDGE = 16                 -- gap between the window edge and the panels
local SIDEBAR_W = 200
local PANEL_GAP = 10
local PAD, GAP, VGAP = 18, 14, 9
local FLAGS_W, FLAGS_H = 460, 200

local ADDON_PATH = "Interface\\AddOns\\" .. addonName .. "\\"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local CIRCLE = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"

-- ========== Faction themes ==========
local THEMES = {
    Horde = {
        accent = { 0.67, 0.11, 0.07 },   -- buttons and the picked page
        trim   = { 0.69, 0.47, 0.25 },   -- borders and lines (bronze)
        gold   = { 0.95, 0.68, 0.36 },   -- titles and highlights
        crest  = { "Interface\\Timer\\Horde-Logo", { "Interface\\TargetingFrame\\UI-PVP-Horde", { 0, 0.62, 0, 0.62 } } },
    },
    Alliance = {
        accent = { 0.12, 0.27, 0.67 },
        trim   = { 0.81, 0.67, 0.31 },
        gold   = { 0.96, 0.82, 0.44 },
        crest  = { "Interface\\Timer\\Alliance-Logo", { "Interface\\TargetingFrame\\UI-PVP-Alliance", { 0, 0.62, 0, 0.62 } } },
    },
}
local TEXT  = { 0.90, 0.87, 0.82 }
local MUTED = { 0.64, 0.61, 0.55 }
local FIELD = { 0.02, 0.02, 0.03, 0.92 }

local P = {}   -- the current theme's colors, filled by ApplyTheme

local function MyFaction()
    local f = UnitFactionGroup("player")
    return (f == "Horde") and "Horde" or "Alliance"
end

-- Everything colored by the theme registers here, so a faction change
-- (a Pandaren picking a side) recolors the open window
local themed = {}
local function Paint(entry)
    local obj, kind, role, alpha = entry[1], entry[2], entry[3], entry[4] or 1
    local c = P[role] or TEXT
    if kind == "border" then obj:SetBackdropBorderColor(c[1], c[2], c[3], alpha)
    elseif kind == "bg" then obj:SetBackdropColor(c[1], c[2], c[3], alpha)
    elseif kind == "vertex" then obj:SetVertexColor(c[1], c[2], c[3], alpha)
    elseif kind == "text" then obj:SetTextColor(c[1], c[2], c[3], alpha)
    elseif kind == "color" then obj:SetColorTexture(c[1], c[2], c[3], alpha)
    end
end
local function Theme(obj, kind, role, alpha)
    local entry = { obj, kind, role, alpha }
    themed[#themed + 1] = entry
    if P.accent then Paint(entry) end
    return obj
end

-- A vertical or horizontal fade on a texture, in either game API
local function Gradient(tex, orient, r1, g1, b1, a1, r2, g2, b2, a2)
    tex:SetColorTexture(1, 1, 1, 1)
    if CreateColor then
        local ok = pcall(tex.SetGradient, tex, orient, CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2))
        if ok then return end
    end
    if tex.SetGradientAlpha then
        local ok = pcall(tex.SetGradientAlpha, tex, orient, r1, g1, b1, a1, r2, g2, b2, a2)
        if ok then return end
    end
    tex:SetColorTexture(r2, g2, b2, a2)
end

-- Accent buttons: a dark to bright fade in the faction color
local gradients = {}
local function PaintGradient(g)
    local c = P[g.role] or P.accent
    if g.horizontal then
        Gradient(g.tex, "HORIZONTAL", c[1], c[2], c[3], g.a1 or 0.8, c[1], c[2], c[3], g.a2 or 0)
    else
        local k = g.bright and 1.25 or 1
        Gradient(g.tex, "VERTICAL", c[1] * 0.5, c[2] * 0.5, c[3] * 0.5, 1,
            math.min(1, c[1] * k), math.min(1, c[2] * k), math.min(1, c[3] * k), 1)
    end
end
local function ThemeGradient(tex, role, horizontal, a1, a2)
    local g = { tex = tex, role = role, horizontal = horizontal, a1 = a1, a2 = a2 }
    gradients[#gradients + 1] = g
    if P.accent then PaintGradient(g) end
    return g
end

local applyArtHook   -- set once the window art exists
local function ApplyTheme()
    local t = THEMES[MyFaction()]
    P.accent, P.trim, P.gold, P.crest = t.accent, t.trim, t.gold, t.crest
    P.text, P.muted = TEXT, MUTED
    for _, e in ipairs(themed) do pcall(Paint, e) end
    for _, g in ipairs(gradients) do pcall(PaintGradient, g) end
    if applyArtHook then applyArtHook() end
end

-- ========== Fonts ==========
-- Cinzel for titles, page names and labels; the game's own font for the
-- settings themselves. If Cinzel can't load, the game's fonts stand in.
-- Cinzel has no Cyrillic, Korean or Chinese letters, so those clients use
-- the game's own font at the same size instead.
local NO_CINZEL = { ruRU = true, koKR = true, zhCN = true, zhTW = true }
local function MakeFont(name, file, size, fallback)
    local f = CreateFont(name)
    local loc = GetLocale and GetLocale() or "enUS"
    if NO_CINZEL[loc] then
        if fallback then f:SetFontObject(fallback) end
        local path = STANDARD_TEXT_FONT
        if fallback and fallback.GetFont then
            local p = fallback:GetFont()
            if p then path = p end
        end
        if path then pcall(f.SetFont, f, path, size, "") end
    else
        local ok, result = pcall(f.SetFont, f, ADDON_PATH .. "Fonts\\" .. file, size, "")
        if not ok or result == false then
            if fallback then f:SetFontObject(fallback) end
        end
    end
    f:SetShadowColor(0, 0, 0, 0.9)
    f:SetShadowOffset(1, -1)
    return f
end
local FONT_TITLE  = MakeFont("IncCalloutSettingsTitle",  "Cinzel-Bold.ttf",    28, GameFontNormalHuge)
local FONT_PAGE   = MakeFont("IncCalloutSettingsPage",   "Cinzel-Bold.ttf",    21, GameFontNormalLarge)
local FONT_HEAD   = MakeFont("IncCalloutSettingsHead",   "Cinzel-Bold.ttf",    14, GameFontNormal)
local FONT_NAV    = MakeFont("IncCalloutSettingsNav",    "Cinzel-Regular.ttf", 14, GameFontHighlight)
local FONT_LABEL  = MakeFont("IncCalloutSettingsLabel",  "Cinzel-Regular.ttf", 12, GameFontNormalSmall)
local FONT_BUTTON = MakeFont("IncCalloutSettingsButton", "Cinzel-Bold.ttf",    12, GameFontNormal)
local FONT_SUB    = MakeFont("IncCalloutSettingsSub",    "Cinzel-Regular.ttf", 11, GameFontHighlightSmall)

local function Skin(f, bg, borderRole, borderAlpha)
    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    f:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
    if borderRole then
        Theme(f, "border", borderRole, borderAlpha or 1)
    else
        f:SetBackdropBorderColor(0, 0, 0, 1)
    end
end

-- Sets the first texture file that exists in this version of the game
local function SetArt(tex, list)
    for _, f in ipairs(list) do
        local file, coords = f, nil
        if type(f) == "table" then file, coords = f[1], f[2] end
        local ok, result = pcall(tex.SetTexture, tex, file)
        if ok and result ~= false then
            if coords then tex:SetTexCoord(coords[1], coords[2], coords[3], coords[4]) else tex:SetTexCoord(0, 1, 0, 1) end
            return true
        end
    end
    tex:SetTexture(nil)
    return false
end

local function StripCodes(text)
    if type(text) ~= "string" then return "" end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|n", " ")
    return text
end

local function Opts() return addonNamespace.IncDB end
local function Global() return addonNamespace.DB and addonNamespace.DB.global end

-- ========== Reading the settings table ==========
-- Settings follow the AceConfig rules: get, set, func, disabled, hidden,
-- confirm, validate and handler pass down from the groups above them, and
-- each can be a function or the name of a method on the handler.

local function Root() return S.options end

local function Inherited(node, key)
    local v = node.opt[key]
    if v ~= nil then return v end
    for i = #node.parents, 1, -1 do
        local p = node.parents[i]
        if p[key] ~= nil then return p[key] end
    end
    return nil
end

local function Info(node)
    local info = {
        appName = APP_NAME, options = Root(), option = node.opt, type = node.opt.type,
        arg = node.opt.arg, uiType = "dialog", uiName = addonName,
    }
    info.handler = Inherited(node, "handler")
    for i, k in ipairs(node.path) do info[i] = k end
    return info
end

-- Runs a function or a handler method; anything else is returned as is
local function Resolve(node, v, ...)
    if type(v) == "function" then return v(Info(node), ...) end
    if type(v) == "string" then
        local h = Inherited(node, "handler")
        local m = h and h[v]
        if type(m) == "function" then return m(h, Info(node), ...) end
        return nil
    end
    return v
end

-- name and desc: a function, or plain text
local function Text(node, key)
    local v = node.opt[key]
    if type(v) == "function" then
        local ok, r = pcall(v, Info(node))
        return ok and r or nil
    end
    return v
end

local function Flag(node, key)
    local v = Inherited(node, key)
    if v == nil or v == false then return false end
    if v == true then return true end
    local ok, r = pcall(Resolve, node, v)
    return ok and r and true or false
end

local function GetValue(node)
    local g = Inherited(node, "get")
    if g == nil or g == false then return nil end
    return Resolve(node, g)
end

local function Values(node)
    local v = node.opt.values
    if type(v) == "table" then return v end
    local ok, r = pcall(Resolve, node, v)
    return (ok and type(r) == "table") and r or {}
end

-- SharedMedia lists (fonts, textures) map a name to a file path: show the
-- name, the same way the stock AceConfig widgets do
local function DisplayValues(node, values)
    local control = node.opt.dialogControl
    if type(control) == "string" and control:find("^LSM30_") then
        local named = {}
        for k in pairs(values) do named[k] = tostring(k) end
        return named
    end
    return values
end

local function Order(opt)
    local o = opt.order
    if type(o) == "function" then
        local ok, r = pcall(o)
        o = ok and r or nil
    end
    return type(o) == "number" and o or 100
end

local function SortedKeys(args)
    local keys = {}
    for k in pairs(args) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b)
        local oa, ob = Order(args[a]), Order(args[b])
        if oa ~= ob then return oa < ob end
        return tostring(a) < tostring(b)
    end)
    return keys
end

-- The keys of a select's values in the order to show them
local function SortedValueKeys(node, values)
    local sorting = node.opt.sorting
    if type(sorting) == "function" then
        local ok, r = pcall(sorting, Info(node))
        sorting = ok and r or nil
    end
    if type(sorting) == "table" then return sorting end
    local keys, allNumbers = {}, true
    for k in pairs(values) do
        keys[#keys + 1] = k
        if type(k) ~= "number" then allNumbers = false end
    end
    if allNumbers then
        table.sort(keys)
    else
        table.sort(keys, function(a, b)
            return string.lower(StripCodes(tostring(values[a]))) < string.lower(StripCodes(tostring(values[b])))
        end)
    end
    return keys
end

-- ========== Buttons ==========
-- Faction colored, with a bronze or gold edge and Cinzel lettering
local function AccentButton(parent, label, width, height)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(width or 150, height or 26)
    b:SetBackdrop({ edgeFile = WHITE, edgeSize = 1 })
    Theme(b, "border", "trim", 1)
    b.fill = b:CreateTexture(nil, "BACKGROUND")
    b.fill:SetPoint("TOPLEFT", 1, -1)
    b.fill:SetPoint("BOTTOMRIGHT", -1, 1)
    b.grad = ThemeGradient(b.fill, "accent")
    b.shine = b:CreateTexture(nil, "ARTWORK")
    b.shine:SetPoint("TOPLEFT", 1, -1)
    b.shine:SetPoint("TOPRIGHT", -1, -1)
    b.shine:SetHeight(1)
    b.shine:SetColorTexture(1, 1, 1, 0.18)
    b.t = b:CreateFontString(nil, "OVERLAY")
    b.t:SetFontObject(FONT_BUTTON)
    b.t:SetPoint("CENTER", 0, 0)
    b.t:SetText(label)
    Theme(b.t, "text", "gold", 1)
    b:SetScript("OnEnter", function(s)
        s.grad.bright = true
        PaintGradient(s.grad)
    end)
    b:SetScript("OnLeave", function(s)
        s.grad.bright = false
        PaintGradient(s.grad)
        GameTooltip_Hide()
    end)
    b:SetScript("OnMouseDown", function(s) s.t:SetPoint("CENTER", 1, -1) end)
    b:SetScript("OnMouseUp", function(s) s.t:SetPoint("CENTER", 0, 0) end)
    return b
end

-- ========== Changing a setting ==========
local Update        -- refreshes everything on show; set further down
local confirmFrame

local function AfterChange()
    if AceConfigRegistry then pcall(AceConfigRegistry.NotifyChange, AceConfigRegistry, APP_NAME) end
    if Update then Update() end
end

-- A question with two buttons. Used in place of Blizzard's StaticPopup, which
-- the gamepad interface tracks and add-ons can leave in a broken state.
-- opts (all optional): yes and no are the button labels, onNo runs on the
-- second button.
local function Confirm(text, onYes, opts)
    if not confirmFrame then
        local f = CreateFrame("Frame", "IncCalloutSettingsConfirm", UIParent, "BackdropTemplate")
        f:SetSize(400, 140)
        f:SetPoint("CENTER", 0, 120)
        f:SetFrameStrata("FULLSCREEN_DIALOG")
        f:EnableMouse(true)
        Skin(f, { 0.04, 0.04, 0.05, 0.98 }, "trim", 1)
        f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        f.text:SetPoint("TOPLEFT", 18, -18)
        f.text:SetPoint("TOPRIGHT", -18, -18)
        f.text:SetJustifyH("CENTER")
        f.text:SetWordWrap(true)
        f.yes = AccentButton(f, T("Yes"), 120, 28)
        f.yes:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -6, 16)
        f.no = AccentButton(f, T("No"), 120, 28)
        f.no:SetPoint("BOTTOMLEFT", f, "BOTTOM", 6, 16)
        f:Hide()
        tinsert(UISpecialFrames, "IncCalloutSettingsConfirm")
        confirmFrame = f
    end
    confirmFrame.text:SetText(text)
    confirmFrame:SetHeight(math.max(120, confirmFrame.text:GetStringHeight() + 80))
    confirmFrame.yes.t:SetText(opts and opts.yes or T("Yes"))
    confirmFrame.no.t:SetText(opts and opts.no or T("No"))
    for _, b in ipairs({ confirmFrame.yes, confirmFrame.no }) do
        b:SetWidth(math.max(120, math.min(170, b.t:GetStringWidth() + 24)))
    end
    confirmFrame.yes:SetScript("OnClick", function()
        confirmFrame:Hide()
        if onYes then onYes() end
    end)
    confirmFrame.no:SetScript("OnClick", function()
        confirmFrame:Hide()
        if opts and opts.onNo then opts.onNo() end
    end)
    confirmFrame:Show()
end
addonNamespace.Confirm = Confirm

local function ConfirmText(node, ...)
    local c = Inherited(node, "confirm")
    if not c then return nil end
    local r = c
    if type(c) ~= "boolean" then
        local ok, v = pcall(Resolve, node, c, ...)
        r = ok and v or nil
    end
    if r == true then
        return node.opt.confirmText or ((StripCodes(Text(node, "name") or "")) .. T("\n\nAre you sure?"))
    end
    if type(r) == "string" and r ~= "" then return r end
    return nil
end

-- Sets a value: validate, ask if the setting wants a yes first, then save
local function Commit(node, ...)
    local validate = Inherited(node, "validate")
    if validate then
        local ok, r = pcall(Resolve, node, validate, ...)
        if ok and type(r) == "string" then
            print(CHAT_TAG .. r)
            AfterChange()
            return
        elseif ok and r == false then
            AfterChange()
            return
        end
    end
    local args = { ... }
    local n = select("#", ...)
    local function Do()
        local set = Inherited(node, "set")
        if set then
            local ok, err = pcall(Resolve, node, set, unpack(args, 1, n))
            if not ok then print(CHAT_TAG .. T("That setting hit an error: ") .. tostring(err)) end
        end
        AfterChange()
    end
    local text = ConfirmText(node, ...)
    if text then Confirm(text, Do) else Do() end
end

local function Run(node)
    local function Do()
        local func = Inherited(node, "func")
        if func then
            local ok, err = pcall(Resolve, node, func)
            if not ok then print(CHAT_TAG .. T("That button hit an error: ") .. tostring(err)) end
        end
        AfterChange()
    end
    local text = ConfirmText(node)
    if text then Confirm(text, Do) else Do() end
end

-- ========== Tooltips ==========
local function ShowTip(owner, node)
    local name = StripCodes(Text(node, "name") or "")
    local desc = Text(node, "desc")
    if (not desc or desc == "") and name == "" then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local g = P.gold or TEXT
    GameTooltip:SetText(name ~= "" and name or " ", g[1], g[2], g[3])
    if type(desc) == "string" and desc ~= "" then GameTooltip:AddLine(desc, 1, 1, 1, true) end
    GameTooltip:Show()
end

-- ========== The window ==========
local win = CreateFrame("Frame", "IncCalloutSettings", UIParent, "BackdropTemplate")
win:SetSize(DEFAULT_W, DEFAULT_H)
win:SetPoint("CENTER")
-- Same layer as the grid, map and enemy panel, so a preview can sit beside
-- it; clicking the window brings it to the front
win:SetFrameStrata("MEDIUM")
win:SetToplevel(true)
win:SetClampedToScreen(true)
win:EnableMouse(true)
win:SetMovable(true)
win:SetResizable(true)
if win.SetResizeBounds then
    win:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
elseif win.SetMinResize then
    win:SetMinResize(MIN_W, MIN_H)
    win:SetMaxResize(MAX_W, MAX_H)
end
win:Hide()
tinsert(UISpecialFrames, "IncCalloutSettings")
Skin(win, { 0.035, 0.035, 0.045, 0.97 }, "trim", 1)

local function SavePlace()
    local g = Global()
    if not g then return end
    local left, top = win:GetLeft(), win:GetTop()
    if not (left and top) then return end
    g.settingsWindow = { x = left, y = top, w = win:GetWidth(), h = win:GetHeight() }
end

local function RestorePlace()
    local g = Global()
    local p = g and g.settingsWindow
    win:ClearAllPoints()
    if p and p.x and p.y then
        win:SetSize(math.max(MIN_W, math.min(MAX_W, p.w or DEFAULT_W)), math.max(MIN_H, math.min(MAX_H, p.h or DEFAULT_H)))
        win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p.x, p.y)
    else
        win:SetSize(DEFAULT_W, DEFAULT_H)
        win:SetPoint("CENTER")
    end
end

-- ===== Art: the blurred scene, a faction tint, the flags =====
local backdrop = win:CreateTexture(nil, "BACKGROUND", nil, 1)
backdrop:SetPoint("TOPLEFT", 1, -1)
backdrop:SetPoint("BOTTOMRIGHT", -1, 1)
backdrop:SetTexture(ADDON_PATH .. "Art\\Backdrop.png")
backdrop:SetVertexColor(0.30, 0.30, 0.30, 1)

local tint = win:CreateTexture(nil, "BACKGROUND", nil, 2)
tint:SetPoint("TOPLEFT", 1, -1)
tint:SetPoint("BOTTOMRIGHT", -1, 1)
Theme(tint, "color", "accent", 0.08)

-- Darker toward the bottom so the settings sit on a calm base
local shade = win:CreateTexture(nil, "BACKGROUND", nil, 3)
shade:SetPoint("TOPLEFT", 1, -HEADER_H + 40)
shade:SetPoint("BOTTOMRIGHT", -1, 1)
Gradient(shade, "VERTICAL", 0, 0, 0, 0.55, 0, 0, 0, 0.1)

local flags = win:CreateTexture(nil, "BORDER")
flags:SetSize(FLAGS_W, FLAGS_H)
flags:SetPoint("TOPRIGHT", win, "TOPRIGHT", -34, -1)
flags:SetTexture(ADDON_PATH .. "Art\\Flags.png")
flags:SetTexCoord(0, FLAGS_W / 512, 0, FLAGS_H / 256)

-- ===== Header: title, preview buttons, close =====
local header = CreateFrame("Frame", nil, win)
header:SetPoint("TOPLEFT", 1, -1)
header:SetPoint("TOPRIGHT", -1, -1)
header:SetHeight(HEADER_H - 8)
header:EnableMouse(true)
header:RegisterForDrag("LeftButton")
header:SetScript("OnDragStart", function() win:StartMoving() end)
header:SetScript("OnDragStop", function()
    win:StopMovingOrSizing()
    SavePlace()
end)

local titleText = header:CreateFontString(nil, "OVERLAY")
titleText:SetFontObject(FONT_TITLE)
titleText:SetPoint("TOPLEFT", 44, -34)
titleText:SetText("INCOMING-BG")
Theme(titleText, "text", "gold", 1)

local subText = header:CreateFontString(nil, "OVERLAY")
subText:SetFontObject(FONT_SUB)
subText:SetPoint("TOPLEFT", titleText, "BOTTOMLEFT", 2, -4)
subText:SetTextColor(TEXT[1], TEXT[2], TEXT[3])
do
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local ok, v = pcall(get, addonName, "Version")
    local version = (ok and v) and ("   |cff9d978bv" .. v .. "|r") or ""
    -- Spaced out letters, one UTF-8 character at a time so any language works
    local word = (T("SETTINGS"):gsub("([%z\1-\127\194-\244][\128-\191]*)", "%1 "):gsub(" $", ""))
    subText:SetText(word .. version)
end

local closeButton = CreateFrame("Button", nil, header, "BackdropTemplate")
closeButton:SetSize(26, 24)
closeButton:SetPoint("TOPRIGHT", -8, -8)
Skin(closeButton, { 0, 0, 0, 0.65 }, "trim", 0.8)
closeButton.t = closeButton:CreateFontString(nil, "OVERLAY")
closeButton.t:SetFontObject(FONT_BUTTON)
closeButton.t:SetPoint("CENTER", 0, 0)
closeButton.t:SetText("X")
Theme(closeButton.t, "text", "gold", 1)
closeButton:SetScript("OnClick", function() win:Hide() end)
closeButton:SetScript("OnEnter", function(s)
    local a = P.accent or TEXT
    s:SetBackdropColor(a[1], a[2], a[3], 0.9)
end)
closeButton:SetScript("OnLeave", function(s) s:SetBackdropColor(0, 0, 0, 0.65) end)

-- Each preview button runs the same setting as its page, by path
local PREVIEWS = {
    { label = T("Tactical Grid"), stop = T("End Grid"), path = { "gridSettings", "preview" },
      on = function() return S.BaseGrid and S.BaseGrid.IsOpen and S.BaseGrid.IsOpen() end,
      tip = T("In a battleground: opens the grid of that map, ready to send calls. Anywhere else: shows a preview of the map picked on the Tactical Grid page, and nothing is sent.") },
    { label = T("Battleground Map"), stop = T("End Map"), path = { "mapSettings", "mapPreview" },
      on = function() return S.BGMap and S.BGMap.IsPreview and S.BGMap.IsPreview() end,
      tip = T("A pretend match on the battleground picked on the Battleground Map page: bases, flags or carts. Nothing is sent.") },
    { label = T("Enemy Team"), stop = T("End Enemy Test"), path = { "enemySettings", "enemyPanelTest" },
      on = function() return addonNamespace.EnemyPanel and addonNamespace.EnemyPanel.IsTesting and addonNamespace.EnemyPanel.IsTesting() end,
      tip = T("Fills the Enemy Team panel with a test team, including a flag carrier.") },
    { label = T("PvP Stats"), stop = T("Close PvP Stats"), path = { "summarySettings", "openStats" },
      on = function() return S.Stats and S.Stats.frame and S.Stats.frame:IsShown() end,
      tip = T("Opens the PvP Stats window with your real stats: overview, the full scoreboard of your matches, history and records.") },
}

-- ========== Nodes ==========
-- A node is one setting (or an inline group of them) with the path and
-- parent groups needed to read it. Pages are built once and kept.
local pageNodes = {}

local function BuildNodes(group, path, parents)
    local list = {}
    local args = group.args or {}
    local myParents = {}
    for i, p in ipairs(parents) do myParents[i] = p end
    myParents[#myParents + 1] = group
    for _, key in ipairs(SortedKeys(args)) do
        local opt = args[key]
        if type(opt) == "table" and opt.type then
            local p = {}
            for i, k in ipairs(path) do p[i] = k end
            p[#p + 1] = key
            local node = { opt = opt, path = p, parents = myParents, key = key }
            if opt.type == "group" then
                node.children = BuildNodes(opt, p, myParents)
            end
            list[#list + 1] = node
        end
    end
    return list
end

local function Pages()
    local root = Root()
    local out = {}
    if not root or not root.args then return out end
    for _, key in ipairs(SortedKeys(root.args)) do
        local opt = root.args[key]
        if type(opt) == "table" and opt.type == "group" then
            out[#out + 1] = { key = key, opt = opt }
        end
    end
    return out
end

local function PageNodes(page)
    local cached = pageNodes[page.key]
    if cached and cached.opt == page.opt then return cached.nodes end
    local nodes = BuildNodes(page.opt, { page.key }, { Root() })
    pageNodes[page.key] = { opt = page.opt, nodes = nodes }
    return nodes
end

local function PageName(page)
    return Text({ opt = page.opt, path = { page.key }, parents = { Root() } }, "name") or page.key
end

local function FindNode(nodes, path, depth)
    depth = depth or 1
    for _, n in ipairs(nodes) do
        if n.key == path[depth] then
            if depth == #path then return n end
            if n.children then return FindNode(n.children, path, depth + 1) end
        end
    end
    return nil
end

local function NodeByPath(path)
    for _, page in ipairs(Pages()) do
        if page.key == path[1] then
            return FindNode(PageNodes(page), path, 2)
        end
    end
    return nil
end

-- Preview buttons, two rows of two under the title
local previewButtons = {}
for i, p in ipairs(PREVIEWS) do
    local b = AccentButton(header, p.label, 150, 26)
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    b:SetPoint("TOPLEFT", header, "TOPLEFT", 44 + col * 160, -100 - row * 34)
    b:SetScript("OnClick", function()
        local node = NodeByPath(p.path)
        if node then Run(node) end
    end)
    b:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        local g = P.gold or TEXT
        GameTooltip:SetText(p.label, g[1], g[2], g[3])
        GameTooltip:AddLine(p.tip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    previewButtons[i] = b
end

local function UpdatePreviewButtons()
    for i, p in ipairs(PREVIEWS) do
        local b = previewButtons[i]
        local on = p.on and p.on()
        b.t:SetText(on and (p.stop or p.label) or p.label)
        if on then
            b:SetBackdropBorderColor(1, 1, 1, 0.9)
        else
            local t = P.trim or TEXT
            b:SetBackdropBorderColor(t[1], t[2], t[3], 1)
        end
    end
end

-- ========== Layout areas ==========
-- Sizes come from the window's own size, which is always known, rather than
-- from anchored frames, which can read 0 on the frame a window first shows.
local SEARCH_H = 8 + 26 + 10
local function SideListHeight() return math.max(26, win:GetHeight() - HEADER_H - EDGE - SEARCH_H - 6) end
local function ContentWidth()
    return math.max(300, win:GetWidth() - EDGE * 2 - SIDEBAR_W - PANEL_GAP - 4 - 16 - PAD * 2)
end
local function ViewHeight() return math.max(50, win:GetHeight() - HEADER_H - EDGE - 54 - 4) end

local sidebar = CreateFrame("Frame", nil, win, "BackdropTemplate")
sidebar:SetPoint("TOPLEFT", win, "TOPLEFT", EDGE, -HEADER_H)
sidebar:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", EDGE, EDGE)
sidebar:SetWidth(SIDEBAR_W)
Skin(sidebar, { 0, 0, 0, 0.62 }, "trim", 0.75)

local content = CreateFrame("Frame", nil, win, "BackdropTemplate")
content:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", PANEL_GAP, 0)
content:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -EDGE, EDGE)
Skin(content, { 0, 0, 0, 0.70 }, "trim", 0.75)

-- Your faction's crest, faded into the corner of the page
local crest = content:CreateTexture(nil, "BACKGROUND", nil, 2)
crest:SetSize(300, 300)
crest:SetPoint("BOTTOMRIGHT", -18, 14)
crest:SetAlpha(0.08)

local pageTitle = content:CreateFontString(nil, "OVERLAY")
pageTitle:SetFontObject(FONT_PAGE)
pageTitle:SetPoint("TOPLEFT", PAD, -14)
pageTitle:SetJustifyH("LEFT")
Theme(pageTitle, "text", "gold", 1)

local pageLine = content:CreateTexture(nil, "ARTWORK")
pageLine:SetPoint("TOPLEFT", PAD, -46)
pageLine:SetSize(320, 1)
local pageLineGrad = ThemeGradient(pageLine, "trim", true, 0.9, 0)

local scroll = CreateFrame("ScrollFrame", nil, content)
scroll:SetPoint("TOPLEFT", 4, -54)
scroll:SetPoint("BOTTOMRIGHT", -16, 4)
local canvas = CreateFrame("Frame", nil, scroll)
canvas:SetSize(400, 400)
scroll:SetScrollChild(canvas)

-- A thin scroll bar in the theme's trim
local scrollBar = CreateFrame("Slider", nil, content, "BackdropTemplate")
scrollBar:SetPoint("TOPRIGHT", -5, -56)
scrollBar:SetPoint("BOTTOMRIGHT", -5, 6)
scrollBar:SetWidth(6)
scrollBar:SetOrientation("VERTICAL")
scrollBar:SetBackdrop({ bgFile = WHITE })
scrollBar:SetBackdropColor(0, 0, 0, 0.45)
scrollBar:SetThumbTexture(WHITE)
local thumb = scrollBar:GetThumbTexture()
Theme(thumb, "vertex", "trim", 0.9)
thumb:SetSize(6, 40)
scrollBar:SetMinMaxValues(0, 0)
scrollBar:SetValue(0)
scrollBar:SetValueStep(1)
scrollBar:SetScript("OnValueChanged", function(_, v) scroll:SetVerticalScroll(v) end)

local function UpdateScrollRange()
    local view = ViewHeight()
    local max = math.max(0, canvas:GetHeight() - view)
    scrollBar:SetMinMaxValues(0, max)
    if scrollBar:GetValue() > max then scrollBar:SetValue(max) end
    scrollBar:SetShown(max > 0)
    if max > 0 then
        thumb:SetHeight(math.max(30, (view - 4) * view / canvas:GetHeight()))
    end
end

scroll:EnableMouseWheel(true)
scroll:SetScript("OnMouseWheel", function(_, delta)
    local _, max = scrollBar:GetMinMaxValues()
    scrollBar:SetValue(math.max(0, math.min(max, scrollBar:GetValue() - delta * 48)))
end)

-- ===== The art switch: Settings Window Art on the Appearance page =====
local function ArtOn()
    local o = Opts()
    return not (o and o.settingsArt == false)
end

local function ApplyArt()
    local on = ArtOn()
    flags:SetShown(on)
    backdrop:SetShown(on)
    tint:SetShown(on)
    crest:SetShown(on and P.crest and SetArt(crest, P.crest) or false)
end
applyArtHook = function() pcall(ApplyArt) end

-- ========== Dropdown menu (shared) ==========
local MENU_ROWS, MENU_ROW_H = 14, 22
local menu = CreateFrame("Frame", "IncCalloutSettingsMenu", UIParent, "BackdropTemplate")
menu:SetFrameStrata("FULLSCREEN_DIALOG")
menu:SetClampedToScreen(true)
menu:EnableMouse(true)
menu:EnableMouseWheel(true)
Skin(menu, { 0.03, 0.03, 0.04, 0.98 }, "trim", 1)
menu:Hide()
tinsert(UISpecialFrames, "IncCalloutSettingsMenu")

-- Clicking anywhere else closes the menu
local blocker = CreateFrame("Button", nil, UIParent)
blocker:SetAllPoints(UIParent)
blocker:SetFrameStrata("FULLSCREEN")
blocker:Hide()
blocker:SetScript("OnClick", function() menu:Hide() end)
menu:SetScript("OnHide", function() blocker:Hide() end)

menu.rows = {}
for i = 1, MENU_ROWS do
    local r = CreateFrame("Button", nil, menu)
    r:SetHeight(MENU_ROW_H)
    r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * MENU_ROW_H)
    r:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * MENU_ROW_H)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.bg:SetColorTexture(0, 0, 0, 0)
    r.bar = r:CreateTexture(nil, "BORDER")
    r.bar:SetAllPoints()
    r.bar:Hide()
    r.t = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.t:SetPoint("LEFT", 8, 0)
    r.t:SetPoint("RIGHT", -8, 0)
    r.t:SetJustifyH("LEFT")
    r.t:SetWordWrap(false)
    r:SetScript("OnEnter", function(s)
        local a = P.accent or TEXT
        s.bg:SetColorTexture(a[1], a[2], a[3], 0.75)
    end)
    r:SetScript("OnLeave", function(s)
        local a = P.accent or TEXT
        s.bg:SetColorTexture(a[1], a[2], a[3], s.selected and 0.35 or 0)
    end)
    r:SetScript("OnClick", function(s)
        menu:Hide()
        if menu.onPick then menu.onPick(s.key) end
    end)
    menu.rows[i] = r
end

local function DrawMenu()
    local keys, values = menu.keys, menu.values
    local LSM = S.LSM
    local a, g = P.accent or TEXT, P.gold or TEXT
    for i, r in ipairs(menu.rows) do
        local key = keys[i + menu.offset]
        if key ~= nil then
            r.key = key
            local label = values[key]
            r.selected = (key == menu.current)
            r.bg:SetColorTexture(a[1], a[2], a[3], r.selected and 0.35 or 0)
            r.t:SetFontObject(GameFontHighlightSmall)
            r.bar:Hide()
            if menu.control == "LSM30_Font" and LSM then
                local path = LSM:Fetch("font", key, true)
                if path then pcall(r.t.SetFont, r.t, path, 12, "") end
            elseif menu.control == "LSM30_Statusbar" and LSM then
                local path = LSM:Fetch("statusbar", key, true)
                if path then
                    r.bar:SetTexture(path)
                    r.bar:SetVertexColor(0.5, 0.5, 0.55, 0.6)
                    r.bar:Show()
                end
            end
            r.t:SetText(tostring(label))
            if r.selected then r.t:SetTextColor(g[1], g[2], g[3]) else r.t:SetTextColor(TEXT[1], TEXT[2], TEXT[3]) end
            r:Show()
        else
            r:Hide()
        end
    end
end

menu:SetScript("OnMouseWheel", function(_, delta)
    local max = math.max(0, #menu.keys - MENU_ROWS)
    menu.offset = math.max(0, math.min(max, menu.offset - delta * 3))
    DrawMenu()
end)

local function OpenMenu(owner, keys, values, current, control, onPick)
    if menu:IsShown() and menu.owner == owner then
        menu:Hide()
        return
    end
    menu.owner, menu.keys, menu.values, menu.current, menu.control, menu.onPick = owner, keys, values, current, control, onPick
    menu.offset = 0
    -- Start with the picked entry in view
    for i, k in ipairs(keys) do
        if k == current then menu.offset = math.max(0, math.min(#keys - MENU_ROWS, i - 4)) end
    end
    local rows = math.min(MENU_ROWS, #keys)
    menu:SetSize(math.max(owner:GetWidth(), 200), rows * MENU_ROW_H + 8)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
    DrawMenu()
    blocker:Show()
    menu:Show()
end

-- ========== Controls ==========
-- Every control has :Refresh() to pull its current value and :Measure(w)
-- to size itself to a width and say how tall it is.

local function Label(parent)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFontObject(FONT_LABEL)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    Theme(fs, "text", "trim", 1)
    return fs
end

local function SetEnabled(f, enabled)
    f.enabled = enabled
    f:SetAlpha(enabled and 1 or 0.4)
end

-- A dark field with a trim edge that brightens on hover
local function Field(f)
    Skin(f, FIELD, "trim", 0.55)
end
local function FieldHover(f, on)
    local t = on and (P.gold or TEXT) or (P.trim or TEXT)
    f:SetBackdropBorderColor(t[1], t[2], t[3], on and 1 or 0.55)
end

local Make = {}

function Make.header(node, parent)
    local f = CreateFrame("Frame", nil, parent)
    f.text = f:CreateFontString(nil, "OVERLAY")
    f.text:SetFontObject(FONT_HEAD)
    f.text:SetPoint("BOTTOMLEFT", 0, 7)
    Theme(f.text, "text", "gold", 1)
    f.line = f:CreateTexture(nil, "ARTWORK")
    f.line:SetHeight(1)
    f.line:SetPoint("BOTTOMLEFT", 0, 2)
    f.line:SetPoint("BOTTOMRIGHT", 0, 2)
    ThemeGradient(f.line, "trim", true, 0.8, 0.05)
    function f:Refresh() f.text:SetText(Text(node, "name") or "") end
    function f:Measure() return 34 end
    return f
end

function Make.description(node, parent)
    local f = CreateFrame("Frame", nil, parent)
    local size = node.opt.fontSize
    local template = (size == "large" and "GameFontHighlightLarge") or (size == "medium" and "GameFontHighlight") or "GameFontHighlightSmall"
    f.text = f:CreateFontString(nil, "OVERLAY", template)
    f.text:SetPoint("TOPLEFT")
    f.text:SetJustifyH("LEFT")
    f.text:SetWordWrap(true)
    f.text:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
    if f.text.SetSpacing then f.text:SetSpacing(3) end
    function f:Refresh()
        local t = Text(node, "name") or ""
        t = t:gsub("\n+$", "")
        f.text:SetText(t)
    end
    function f:Measure(w)
        f.text:SetWidth(w)
        local t = f.text:GetText()
        if not t or t == "" or t == " " then return 4 end
        return math.ceil(f.text:GetStringHeight()) + 4
    end
    return f
end

function Make.toggle(node, parent)
    local f = CreateFrame("Button", nil, parent)
    f.box = CreateFrame("Frame", nil, f, "BackdropTemplate")
    f.box:SetSize(18, 18)
    f.box:SetPoint("TOPLEFT", 0, -3)
    Field(f.box)
    f.check = f.box:CreateTexture(nil, "OVERLAY")
    f.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    f.check:SetPoint("CENTER", 1, 1)
    f.check:SetSize(24, 24)
    Theme(f.check, "vertex", "gold", 1)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.text:SetPoint("TOPLEFT", f.box, "TOPRIGHT", 10, -2)
    f.text:SetJustifyH("LEFT")
    f.text:SetWordWrap(true)
    f.text:SetTextColor(TEXT[1], TEXT[2], TEXT[3])
    f:SetScript("OnClick", function()
        if not f.enabled then return end
        Commit(node, not f.value)
    end)
    f:SetScript("OnEnter", function(self)
        if f.enabled then FieldHover(self.box, true) end
        ShowTip(self, node)
    end)
    f:SetScript("OnLeave", function(self)
        FieldHover(self.box, false)
        GameTooltip_Hide()
    end)
    function f:Refresh()
        local ok, v = pcall(GetValue, node)
        f.value = ok and v and true or false
        f.check:SetShown(f.value)
        f.text:SetText(Text(node, "name") or "")
        SetEnabled(f, not Flag(node, "disabled"))
    end
    function f:Measure(w)
        f.text:SetWidth(math.max(40, w - 32))
        return math.max(24, math.ceil(f.text:GetStringHeight()) + 8)
    end
    return f
end

function Make.select(node, parent)
    local f = CreateFrame("Frame", nil, parent)
    f.label = Label(f)
    f.label:SetPoint("TOPLEFT", 0, 0)
    f.label:SetPoint("TOPRIGHT", 0, 0)
    f.button = CreateFrame("Button", nil, f, "BackdropTemplate")
    f.button:SetPoint("TOPLEFT", 0, -18)
    f.button:SetPoint("TOPRIGHT", 0, -18)
    f.button:SetHeight(26)
    Field(f.button)
    f.value = f.button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.value:SetPoint("LEFT", 10, 0)
    f.value:SetPoint("RIGHT", -26, 0)
    f.value:SetJustifyH("LEFT")
    f.value:SetWordWrap(false)
    f.arrow = f.button:CreateTexture(nil, "OVERLAY")
    f.arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    f.arrow:SetSize(14, 14)
    f.arrow:SetPoint("RIGHT", -7, 0)
    f.arrow:SetRotation(-math.pi / 2)
    Theme(f.arrow, "vertex", "gold", 1)
    f.button:SetScript("OnClick", function(self)
        if not f.enabled then return end
        local values = DisplayValues(node, Values(node))
        local keys = SortedValueKeys(node, values)
        local ok, cur = pcall(GetValue, node)
        OpenMenu(self, keys, values, ok and cur or nil, node.opt.dialogControl, function(key)
            Commit(node, key)
        end)
    end)
    f.button:SetScript("OnEnter", function(self)
        if f.enabled then FieldHover(self, true) end
        ShowTip(self, node)
    end)
    f.button:SetScript("OnLeave", function(self)
        FieldHover(self, false)
        GameTooltip_Hide()
    end)
    function f:Refresh()
        f.label:SetText(Text(node, "name") or "")
        local values = DisplayValues(node, Values(node))
        local ok, cur = pcall(GetValue, node)
        local shown = ok and cur ~= nil and values[cur] or ""
        f.value:SetFontObject(GameFontHighlightSmall)
        if node.opt.dialogControl == "LSM30_Font" and ok and cur and S.LSM then
            local path = S.LSM:Fetch("font", cur, true)
            if path then pcall(f.value.SetFont, f.value, path, 12, "") end
        end
        f.value:SetText(tostring(shown))
        f.value:SetTextColor(TEXT[1], TEXT[2], TEXT[3])
        SetEnabled(f, not Flag(node, "disabled"))
    end
    function f:Measure() return 46 end
    return f
end

local function Snap(v, min, max, step)
    if step and step > 0 then v = min + math.floor((v - min) / step + 0.5) * step end
    v = math.max(min, math.min(max, v))
    -- Clean up float noise like 0.30000000000000004
    return tonumber(string.format("%.4f", v))
end

function Make.range(node, parent)
    local f = CreateFrame("Frame", nil, parent)
    f.label = Label(f)
    f.label:SetPoint("TOPLEFT", 0, 0)
    f.label:SetPoint("TOPRIGHT", -64, 0)
    f.box = CreateFrame("EditBox", nil, f, "BackdropTemplate")
    f.box:SetSize(56, 20)
    f.box:SetPoint("TOPRIGHT", 0, 3)
    Field(f.box)
    f.box:SetFontObject(GameFontHighlightSmall)
    f.box:SetJustifyH("CENTER")
    f.box:SetAutoFocus(false)
    f.box:SetTextColor(TEXT[1], TEXT[2], TEXT[3])
    f.slider = CreateFrame("Slider", nil, f, "BackdropTemplate")
    f.slider:SetOrientation("HORIZONTAL")
    f.slider:SetPoint("TOPLEFT", 0, -26)
    f.slider:SetPoint("TOPRIGHT", 0, -26)
    f.slider:SetHeight(14)
    f.slider:SetHitRectInsets(0, 0, -6, -6)
    -- The track: a thin dark line with the filled part in the trim color
    f.track = f.slider:CreateTexture(nil, "BACKGROUND")
    f.track:SetPoint("LEFT", 0, 0)
    f.track:SetPoint("RIGHT", 0, 0)
    f.track:SetHeight(6)
    f.track:SetColorTexture(0, 0, 0, 0.85)
    f.trackEdge = f.slider:CreateTexture(nil, "BORDER")
    f.trackEdge:SetPoint("TOPLEFT", f.track, "TOPLEFT", 0, 0)
    f.trackEdge:SetPoint("TOPRIGHT", f.track, "TOPRIGHT", 0, 0)
    f.trackEdge:SetHeight(1)
    Theme(f.trackEdge, "color", "trim", 0.4)
    f.slider:SetThumbTexture(CIRCLE)
    local th = f.slider:GetThumbTexture()
    th:SetSize(16, 16)
    Theme(th, "vertex", "gold", 1)
    f.fill = f.slider:CreateTexture(nil, "ARTWORK")
    f.fill:SetPoint("LEFT", f.track, "LEFT", 0, 0)
    f.fill:SetPoint("RIGHT", th, "CENTER", 0, 0)
    f.fill:SetHeight(6)
    Theme(f.fill, "color", "trim", 0.9)
    f.slider:SetObeyStepOnDrag(true)
    f.slider:EnableMouseWheel(false)

    local function Bounds()
        local o = node.opt
        local min = o.softMin or o.min or 0
        local max = o.softMax or o.max or 1
        return min, max, o.bigStep or o.step or 0.01
    end
    local function Show(v)
        if node.opt.isPercent then
            f.box:SetText(math.floor(v * 100 + 0.5) .. "%")
        else
            local step = node.opt.step or 0.01
            f.box:SetText((step >= 1) and tostring(math.floor(v + 0.5)) or string.format("%.2f", v))
        end
    end

    f.slider:SetScript("OnValueChanged", function(_, v)
        if f.refreshing or not f.enabled then return end
        local min, max, step = Bounds()
        v = Snap(v, min, max, step)
        Show(v)
        if v ~= f.current then
            f.current = v
            Commit(node, v)
        end
    end)
    f.slider:SetScript("OnMouseDown", function() f.dragging = true end)
    f.slider:SetScript("OnMouseUp", function() f.dragging = false end)
    f.slider:SetScript("OnEnter", function(self) ShowTip(self, node) end)
    f.slider:SetScript("OnLeave", GameTooltip_Hide)

    f.box:SetScript("OnEnterPressed", function(self)
        local text = (self:GetText() or ""):gsub("%%", "")
        local v = tonumber(text)
        self:ClearFocus()
        if not v or not f.enabled then f:Refresh() return end
        if node.opt.isPercent then v = v / 100 end
        local o = node.opt
        v = Snap(v, o.min or 0, o.max or 1, o.step)
        f.current = v
        Commit(node, v)
    end)
    f.box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        f:Refresh()
    end)
    f.box:SetScript("OnEditFocusLost", function() f:Refresh() end)

    function f:Refresh()
        f.label:SetText(Text(node, "name") or "")
        local enabled = not Flag(node, "disabled")
        SetEnabled(f, enabled)
        f.box:EnableMouse(enabled)
        f.slider:EnableMouse(enabled)
        if f.dragging or f.box:HasFocus() then return end
        local min, max, step = Bounds()
        local ok, v = pcall(GetValue, node)
        v = (ok and type(v) == "number") and v or min
        f.refreshing = true
        f.slider:SetMinMaxValues(min, max)
        f.slider:SetValueStep(step)
        f.slider:SetValue(v)
        f.refreshing = false
        f.current = v
        Show(v)
    end
    function f:Measure() return 46 end
    return f
end

function Make.input(node, parent)
    local f = CreateFrame("Frame", nil, parent)
    f.label = Label(f)
    f.label:SetPoint("TOPLEFT", 0, 0)
    f.label:SetPoint("TOPRIGHT", 0, 0)
    local lines = (node.opt.multiline == true and 4) or (type(node.opt.multiline) == "number" and node.opt.multiline) or 1
    f.lines = lines
    f.box = CreateFrame("EditBox", nil, f, "BackdropTemplate")
    f.box:SetPoint("TOPLEFT", 0, -18)
    f.box:SetPoint("TOPRIGHT", 0, -18)
    f.box:SetHeight(lines > 1 and (lines * 14 + 10) or 26)
    Field(f.box)
    f.box:SetFontObject(GameFontHighlightSmall)
    f.box:SetTextColor(TEXT[1], TEXT[2], TEXT[3])
    f.box:SetTextInsets(10, 10, 4, 4)
    f.box:SetAutoFocus(false)
    f.box:SetMultiLine(lines > 1)
    f.box:SetMaxLetters(0)
    local function Save(self)
        local text = self:GetText() or ""
        if text ~= (f.saved or "") then
            f.saved = text
            Commit(node, text)
        end
    end
    f.box:SetScript("OnEnterPressed", function(self)
        if lines > 1 and not IsControlKeyDown() then
            self:Insert("\n")
            return
        end
        self:ClearFocus()
    end)
    f.box:SetScript("OnEscapePressed", function(self)
        self:SetText(f.saved or "")
        self:ClearFocus()
    end)
    f.box:SetScript("OnEditFocusLost", function(self) if f.enabled then Save(self) end end)
    f.box:SetScript("OnEditFocusGained", function(self)
        if not f.enabled then self:ClearFocus() end
    end)
    f.box:SetScript("OnEnter", function(self)
        if f.enabled then FieldHover(self, true) end
        ShowTip(self, node)
    end)
    f.box:SetScript("OnLeave", function(self)
        FieldHover(self, false)
        GameTooltip_Hide()
    end)
    function f:Refresh()
        f.label:SetText(Text(node, "name") or "")
        SetEnabled(f, not Flag(node, "disabled"))
        if f.box:HasFocus() then return end
        local ok, v = pcall(GetValue, node)
        f.saved = (ok and type(v) == "string") and v or ""
        f.box:SetText(f.saved)
        f.box:SetCursorPosition(0)
    end
    function f:Measure() return (lines > 1) and (lines * 14 + 32) or 46 end
    return f
end

function Make.execute(node, parent)
    local f = CreateFrame("Frame", nil, parent)
    f.button = AccentButton(f, "", 130, 28)
    f.button:SetPoint("TOPLEFT", 0, -2)
    f.button:SetScript("OnClick", function()
        if f.enabled then Run(node) end
    end)
    f.button:HookScript("OnEnter", function(self) ShowTip(self, node) end)
    function f:Refresh()
        f.button.t:SetText(Text(node, "name") or "")
        SetEnabled(f, not Flag(node, "disabled"))
    end
    function f:Natural() return math.max(120, math.ceil(f.button.t:GetStringWidth()) + 36) end
    function f:Measure(w)
        f.button:SetWidth(math.min(w, f:Natural()))
        return 34
    end
    return f
end

local function OpenColorPicker(r, g, b, a, hasAlpha, onChange)
    local function Current()
        local nr, ng, nb = ColorPickerFrame:GetColorRGB()
        local na = a
        if hasAlpha then
            if ColorPickerFrame.GetColorAlpha then
                na = ColorPickerFrame:GetColorAlpha()
            elseif OpacitySliderFrame then
                na = 1 - OpacitySliderFrame:GetValue()
            end
        end
        return nr, ng, nb, na
    end
    local function Changed() onChange(Current()) end
    local function Cancel() onChange(r, g, b, a) end
    if ColorPickerFrame.SetupColorPickerAndShow then
        ColorPickerFrame:SetupColorPickerAndShow({
            r = r, g = g, b = b, opacity = a, hasOpacity = hasAlpha,
            swatchFunc = Changed, opacityFunc = Changed, cancelFunc = Cancel,
        })
    else
        ColorPickerFrame.func, ColorPickerFrame.opacityFunc, ColorPickerFrame.cancelFunc = Changed, Changed, Cancel
        ColorPickerFrame.hasOpacity = hasAlpha
        ColorPickerFrame.opacity = 1 - (a or 1)
        ColorPickerFrame:SetColorRGB(r, g, b)
        ColorPickerFrame:Hide()
        ColorPickerFrame:Show()
    end
end

function Make.color(node, parent)
    local f = CreateFrame("Button", nil, parent)
    f.swatch = CreateFrame("Frame", nil, f, "BackdropTemplate")
    f.swatch:SetSize(30, 18)
    f.swatch:SetPoint("TOPLEFT", 0, -3)
    f.swatch:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    f.swatch:SetBackdropColor(1, 1, 1, 1)
    Theme(f.swatch, "border", "trim", 0.8)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.text:SetPoint("LEFT", f.swatch, "RIGHT", 10, 0)
    f.text:SetJustifyH("LEFT")
    f.text:SetTextColor(TEXT[1], TEXT[2], TEXT[3])
    f:SetScript("OnClick", function()
        if not f.enabled then return end
        local r, g, b, a = f.r or 1, f.g or 1, f.b or 1, f.a or 1
        OpenColorPicker(r, g, b, a, node.opt.hasAlpha and true or false, function(nr, ng, nb, na)
            f.swatch:SetBackdropColor(nr, ng, nb, 1)
            Commit(node, nr, ng, nb, na)
        end)
    end)
    f:SetScript("OnEnter", function(self)
        if f.enabled then FieldHover(self.swatch, true) end
        ShowTip(self, node)
    end)
    f:SetScript("OnLeave", function(self)
        local t = P.trim or TEXT
        self.swatch:SetBackdropBorderColor(t[1], t[2], t[3], 0.8)
        GameTooltip_Hide()
    end)
    function f:Refresh()
        local ok, r, g, b, a = pcall(GetValue, node)
        if ok and type(r) == "number" then
            f.r, f.g, f.b, f.a = r, g, b, a or 1
            f.swatch:SetBackdropColor(r, g, b, 1)
        end
        f.text:SetText(Text(node, "name") or "")
        SetEnabled(f, not Flag(node, "disabled"))
    end
    function f:Measure() return 26 end
    return f
end

-- An inline group: a card with a title and its settings inside
local CARD_PAD = 12
function Make.group(node, parent)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    f:SetBackdropColor(1, 1, 1, 0.025)
    Theme(f, "border", "trim", 0.3)
    f.title = f:CreateFontString(nil, "OVERLAY")
    f.title:SetFontObject(FONT_HEAD)
    f.title:SetPoint("TOPLEFT", CARD_PAD, -9)
    Theme(f.title, "text", "gold", 1)
    function f:Refresh() f.title:SetText(Text(node, "name") or "") end
    return f
end

-- ========== Building and placing controls ==========
local function FrameFor(node, parent)
    if node.frame then
        if node.frame:GetParent() ~= parent then node.frame:SetParent(parent) end
        return node.frame
    end
    local maker = Make[node.opt.type]
    if not maker then return nil end
    local f = maker(node, parent)
    node.frame = f
    return f
end

local FULL_TYPES = { header = true, description = true, group = true }

local function WidthFor(node, width)
    local t, w = node.opt.type, node.opt.width
    if FULL_TYPES[t] then
        if t == "description" and type(w) == "string" and w ~= "full" then
            -- A short description sitting next to other settings
            return (w == "half") and math.floor((width - 3 * GAP) / 4) or math.floor((width - GAP) / 2)
        end
        return width
    end
    local half = math.floor((width - GAP) / 2)
    if w == "full" or w == "double" then return width end
    if w == "half" then return math.floor((width - 3 * GAP) / 4) end
    if type(w) == "number" then return math.min(width, math.floor(half * w)) end
    if t == "execute" and node.frame and node.frame.Natural then
        return math.min(width, node.frame:Natural())
    end
    return half
end

local shownFrames = {}

-- Lays out a list of nodes from (x0, y0) in a parent; returns the height
local function LayoutNodes(nodes, parent, x0, y0, width)
    local x, y, rowH = 0, 0, 0
    for _, node in ipairs(nodes) do
        local f = FrameFor(node, parent)
        if f then
            if Flag(node, "hidden") then
                f:Hide()
            else
                shownFrames[#shownFrames + 1] = f
                local ok = pcall(f.Refresh, f)
                if not ok then f:SetAlpha(0.4) end
                local w = WidthFor(node, width)
                local full = FULL_TYPES[node.opt.type] and w >= width
                if x > 0 and (full or x + w > width + 1) then
                    x, y, rowH = 0, y + rowH + VGAP, 0
                end
                local h
                if node.opt.type == "group" then
                    local inner = width - 2 * CARD_PAD
                    local childH = LayoutNodes(node.children or {}, f, CARD_PAD, 34, inner)
                    h = 34 + childH + CARD_PAD
                else
                    h = f:Measure(w)
                end
                f:SetSize(w, h)
                f:ClearAllPoints()
                f:SetPoint("TOPLEFT", parent, "TOPLEFT", x0 + x, -(y0 + y))
                f:Show()
                rowH = math.max(rowH, h)
                if full then
                    x, y, rowH = 0, y + rowH + VGAP + (node.opt.type == "group" and 4 or 0), 0
                else
                    x = x + w + GAP
                end
            end
        end
    end
    return y + rowH
end

-- ========== Pages and search ==========
local current = { page = nil, search = nil }
local searchNodes = {}

local function HideShown()
    for _, f in ipairs(shownFrames) do f:Hide() end
    wipe(shownFrames)
end

local function Lower(s) return string.lower(StripCodes(s or "")) end

local function Matches(node, needle)
    local name = Lower(Text(node, "name"))
    local desc = Lower(Text(node, "desc"))
    return name:find(needle, 1, true) or desc:find(needle, 1, true)
end

-- Every setting that matches, grouped under the page it lives on. A match
-- inside an inline group brings the whole group, so it reads in context.
local function SearchList(text)
    local needle = Lower(text)
    local out = {}
    for _, page in ipairs(Pages()) do
        local hits = {}
        for _, node in ipairs(PageNodes(page)) do
            if node.opt.type == "group" then
                local groupHit = Matches(node, needle)
                if not groupHit then
                    for _, child in ipairs(node.children or {}) do
                        if child.opt.type ~= "description" and Matches(child, needle) then groupHit = true break end
                    end
                end
                if groupHit then hits[#hits + 1] = node end
            elseif node.opt.type ~= "description" and node.opt.type ~= "header" and Matches(node, needle) then
                hits[#hits + 1] = node
            end
        end
        if #hits > 0 then
            local head = searchNodes[page.key]
            if not head then
                head = { opt = { type = "header", name = PageName(page) }, path = { page.key }, parents = { Root() }, key = page.key }
                searchNodes[page.key] = head
            end
            out[#out + 1] = head
            for _, h in ipairs(hits) do out[#out + 1] = h end
        end
    end
    return out
end

local noResults = canvas:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
noResults:SetPoint("TOP", 0, -40)
noResults:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
noResults:SetText(T("No settings match that search."))
noResults:Hide()

local sideButtons = {}
local searchBox

local function Render()
    HideShown()
    noResults:Hide()
    local width = ContentWidth()
    canvas:SetWidth(width + PAD * 2)
    local nodes
    if current.search then
        pageTitle:SetText(T("Search: ") .. current.search)
        nodes = SearchList(current.search)
        if #nodes == 0 then noResults:Show() end
    else
        local page
        for _, p in ipairs(Pages()) do if p.key == current.page then page = p end end
        if not page then page = Pages()[1] end
        if not page then return end
        current.page = page.key
        pageTitle:SetText(PageName(page))
        nodes = PageNodes(page)
    end
    local h = LayoutNodes(nodes, canvas, PAD, 6, width)
    canvas:SetHeight(math.max(h + 30, 10))
    UpdateScrollRange()
    for _, b in ipairs(sideButtons) do b:Highlight() end
end

local renderQueued = false
local function QueueRender()
    if renderQueued then return end
    renderQueued = true
    C_Timer.After(0, function()
        renderQueued = false
        if win:IsShown() then Render() end
    end)
end

-- After a change: lay the page out again (things may have shown or hidden)
function Update()
    if not win:IsShown() then return end
    QueueRender()
    UpdatePreviewButtons()
end

local function ShowPage(key)
    current.page = key
    current.search = nil
    if searchBox and searchBox:GetText() ~= "" then
        searchBox.silent = true
        searchBox:SetText("")
        searchBox.silent = false
    end
    scrollBar:SetValue(0)
    Render()
end

-- Search box at the top of the page list
searchBox = CreateFrame("EditBox", nil, sidebar, "BackdropTemplate")
searchBox:SetPoint("TOPLEFT", 10, -10)
searchBox:SetPoint("TOPRIGHT", -10, -10)
searchBox:SetHeight(26)
Field(searchBox)
searchBox:SetFontObject(GameFontHighlightSmall)
searchBox:SetTextColor(TEXT[1], TEXT[2], TEXT[3])
searchBox:SetTextInsets(26, 8, 0, 0)
searchBox:SetAutoFocus(false)
local searchIcon = searchBox:CreateTexture(nil, "OVERLAY")
searchIcon:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
searchIcon:SetSize(14, 14)
searchIcon:SetPoint("LEFT", 8, -1)
Theme(searchIcon, "vertex", "trim", 1)
local searchHint = searchBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
searchHint:SetPoint("LEFT", 26, 0)
searchHint:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
searchHint:SetText(T("Search settings"))
searchBox:SetScript("OnTextChanged", function(self)
    local text = strtrim(self:GetText() or "")
    searchHint:SetShown(text == "" and not self:HasFocus())
    if self.silent then return end
    if #text >= 2 then
        current.search = text
    else
        current.search = nil
    end
    scrollBar:SetValue(0)
    Render()
end)
searchBox:SetScript("OnEditFocusGained", function(self)
    searchHint:Hide()
    FieldHover(self, true)
end)
searchBox:SetScript("OnEditFocusLost", function(self)
    searchHint:SetShown((self:GetText() or "") == "")
    FieldHover(self, false)
end)
searchBox:SetScript("OnEscapePressed", function(self)
    self:SetText("")
    self:ClearFocus()
end)
searchBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

-- Page list
local SIDE_ROW_H = 30
local sideList = CreateFrame("Frame", nil, sidebar)
sideList:SetPoint("TOPLEFT", searchBox, "BOTTOMLEFT", -6, -10)
sideList:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -4, 6)
sideList:EnableMouseWheel(true)
sideList.offset = 0

local function LayoutSidebar()
    local pages = Pages()
    local visible = math.max(1, math.floor(SideListHeight() / SIDE_ROW_H))
    sideList.offset = math.max(0, math.min(sideList.offset, #pages - visible))
    for i, page in ipairs(pages) do
        local b = sideButtons[i]
        if not b then
            b = CreateFrame("Button", nil, sideList)
            b:SetHeight(SIDE_ROW_H - 2)
            b.bg = b:CreateTexture(nil, "BACKGROUND")
            b.bg:SetAllPoints()
            b.grad = ThemeGradient(b.bg, "accent", true, 0.85, 0)
            b.accent = b:CreateTexture(nil, "ARTWORK")
            b.accent:SetWidth(3)
            b.accent:SetPoint("TOPLEFT")
            b.accent:SetPoint("BOTTOMLEFT")
            Theme(b.accent, "color", "gold", 1)
            b.t = b:CreateFontString(nil, "OVERLAY")
            b.t:SetFontObject(FONT_NAV)
            b.t:SetPoint("LEFT", 14, 0)
            b.t:SetPoint("RIGHT", -4, 0)
            b.t:SetJustifyH("LEFT")
            b.t:SetWordWrap(false)
            function b:Highlight()
                local selected = (not current.search) and current.page == self.key
                self.accent:SetShown(selected)
                local g = P.gold or TEXT
                if selected then
                    self.grad.a1, self.grad.a2 = 0.85, 0
                    PaintGradient(self.grad)
                    self.bg:Show()
                    self.t:SetTextColor(g[1], g[2], g[3])
                elseif self.hover then
                    self.grad.a1, self.grad.a2 = 0.35, 0
                    PaintGradient(self.grad)
                    self.bg:Show()
                    self.t:SetTextColor(1, 1, 1)
                else
                    self.bg:Hide()
                    self.t:SetTextColor(TEXT[1], TEXT[2], TEXT[3])
                end
            end
            b:SetScript("OnClick", function(self) ShowPage(self.key) end)
            b:SetScript("OnEnter", function(self) self.hover = true self:Highlight() end)
            b:SetScript("OnLeave", function(self) self.hover = false self:Highlight() end)
            sideButtons[i] = b
        end
        b.key = page.key
        b.t:SetText(PageName(page))
        local row = i - sideList.offset
        if row >= 1 and row <= visible then
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", sideList, "TOPLEFT", 0, -(row - 1) * SIDE_ROW_H)
            b:SetPoint("TOPRIGHT", sideList, "TOPRIGHT", 0, -(row - 1) * SIDE_ROW_H)
            b:Show()
        else
            b:Hide()
        end
        b:Highlight()
    end
    for i = #pages + 1, #sideButtons do sideButtons[i]:Hide() end
end

sideList:SetScript("OnMouseWheel", function(_, delta)
    sideList.offset = sideList.offset - delta
    LayoutSidebar()
end)

-- Resize grip
local grip = CreateFrame("Button", nil, win)
grip:SetSize(16, 16)
grip:SetPoint("BOTTOMRIGHT", -3, 3)
grip:SetFrameLevel(content:GetFrameLevel() + 10)
grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
grip:SetScript("OnMouseDown", function() win:StartSizing("BOTTOMRIGHT") end)
grip:SetScript("OnMouseUp", function()
    win:StopMovingOrSizing()
    SavePlace()
    LayoutSidebar()
    Render()
end)

local sizeQueued = false
win:SetScript("OnSizeChanged", function()
    if sizeQueued or not win:IsShown() then return end
    sizeQueued = true
    C_Timer.After(0.05, function()
        sizeQueued = false
        if win:IsShown() then
            LayoutSidebar()
            Render()
        end
    end)
end)

-- Names like "End Preview" follow what's running, so check now and then
local tick = 0
win:SetScript("OnUpdate", function(_, elapsed)
    tick = tick + elapsed
    if tick < 1 then return end
    tick = 0
    for _, f in ipairs(shownFrames) do pcall(f.Refresh, f) end
    UpdatePreviewButtons()
end)

win:SetScript("OnShow", function()
    ApplyTheme()
    LayoutSidebar()
    Render()
    Update()
end)
win:SetScript("OnHide", function()
    menu:Hide()
    if confirmFrame then confirmFrame:Hide() end
    GameTooltip_Hide()
end)

-- A Pandaren picking a side mid session: recolor
local factionWatch = CreateFrame("Frame")
factionWatch:RegisterEvent("NEUTRAL_FACTION_SELECT_RESULT")
factionWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
factionWatch:SetScript("OnEvent", function()
    if win:IsShown() then ApplyTheme() end
end)

-- The settings table changed (a setting, a profile switch): redraw
if AceConfigRegistry and AceConfigRegistry.RegisterCallback then
    AceConfigRegistry.RegisterCallback(UI, "ConfigTableChange", function(_, app)
        if app == APP_NAME and win:IsShown() then
            pcall(ApplyArt)
            Update()
        end
    end)
end

-- ========== Public ==========
function UI.Open(pageKey)
    if not Root() then return false end
    if pageKey then current.page, current.search = pageKey, nil end
    if win:IsShown() then
        -- Already open: just go to the page
        if pageKey then ShowPage(pageKey) end
    else
        RestorePlace()
        win:Show()
    end
    win:Raise()
    return true
end

function UI.Toggle()
    if win:IsShown() then win:Hide() else UI.Open() end
end

function UI.IsShown() return win:IsShown() end
-- Redraws the page when something outside the window changed a setting
function UI.Refresh() if win:IsShown() and Update then pcall(Update) end end
function UI.Frame() return win end
function UI.Search(text)
    if not win:IsShown() then UI.Open() end
    searchBox:SetText(text or "")
end

-- A short page in the game's own Settings with a button that opens this
-- window, so players who look there still find everything.
function UI.RegisterLauncher()
    local panel = CreateFrame("Frame")
    panel.name = APP_NAME
    local art = panel:CreateTexture(nil, "ARTWORK")
    art:SetSize(FLAGS_W * 0.75, FLAGS_H * 0.75)
    art:SetPoint("TOPRIGHT", -10, -10)
    art:SetTexture(ADDON_PATH .. "Art\\Flags.png")
    art:SetTexCoord(0, FLAGS_W / 512, 0, FLAGS_H / 256)
    local title = panel:CreateFontString(nil, "OVERLAY")
    title:SetFontObject(FONT_TITLE)
    title:SetPoint("TOPLEFT", 20, -24)
    title:SetText("INCOMING-BG")
    title:SetTextColor(0.96, 0.82, 0.44)
    local text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -16)
    text:SetWidth(330)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(true)
    text:SetText(T("Incoming-BG has its own settings window, with every option, a search box and quick previews of the Tactical Grid, the Battleground Map and the Enemy Team panel.\n\nYou can also open it any time with /inc config or a right click on the minimap button."))
    local open = AccentButton(panel, T("Open Incoming-BG Settings"), 250, 30)
    open:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -20)
    open:SetScript("OnClick", function()
        -- Closing a Blizzard panel from an add-on can upset the gamepad interface
        if addonNamespace.Gamepad.Active() then
            UI.Open()
            return
        end
        if SettingsPanel and SettingsPanel:IsShown() then
            if HideUIPanel then HideUIPanel(SettingsPanel) else SettingsPanel:Hide() end
        elseif InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() then
            InterfaceOptionsFrame:Hide()
        end
        UI.Open()
    end)
    panel:SetScript("OnShow", function() ApplyTheme() end)

    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, panel, APP_NAME)
        if ok and category then
            Settings.RegisterAddOnCategory(category)
            return (category.GetID and category:GetID()) or category.ID
        end
    end
    if InterfaceOptions_AddCategory then InterfaceOptions_AddCategory(panel) end
    return nil
end

ApplyTheme()

-- ============================================================
-- First run setup
-- New installs only, once per account: a few big choices so a new player
-- is set up in under a minute. Updates never see it (they get What's New),
-- it waits until you're out of combat and out of PvP, Skip counts as seen,
-- and /inc setup or the button under General runs it again.
-- ============================================================
;(function()
    local Setup = {}
    addonNamespace.Setup = Setup
    UI.Setup = Setup

    local W, H = 640, 600
    local CARD_W, CARD_H, CARD_GAP = 186, 118, 14
    local started = {}   -- previews this window turned on, ended when it moves on

    local function Grid() return S.BaseGrid end
    local function Enemy() return addonNamespace.EnemyPanel end

    local function EndPreviews()
        if started.grid then
            local g = Grid()
            if g and g.IsPreview and g.IsPreview() and not InCombatLockdown() then pcall(g.TogglePreview) end
            started.grid = nil
        end
        if started.enemy then
            local e = Enemy()
            if e and e.IsTesting and e.IsTesting() and not InCombatLockdown() then pcall(e.Test) end
            started.enemy = nil
        end
    end

    local STEPS = {
        {
            title = T("Welcome to Incoming-BG"),
            text = T("Battleground calls, a live map, objective timers and the enemy team, all in one addon.\n\nThree quick choices and you're ready to queue. Every choice can be changed later in the settings."),
        },
        {
            title = T("How do you want to call?"),
            text = T("Pick how the call buttons show up in a battleground."),
            choices = {
                { value = "classic", label = T("Main Window"), desc = T("Quick calls for where you stand, plus timers and flag info. Works on every map.") },
                { value = "grid",    label = T("Tactical Grid"), desc = T("A button for every spot on the map, on the maps that have one. The main window everywhere else.") },
                { value = "both",    label = T("Both"), desc = T("The grid and the main window side by side, so you keep the timers next to the grid.") },
            },
            get = function() local o = Opts() return o and o.windowStyle or "classic" end,
            set = function(v)
                local o = Opts()
                if not o then return end
                o.windowStyle = v
                o.gridPromptAnswered = true
                local g = Grid()
                if g and g.ApplyStyle and not InCombatLockdown() then pcall(g.ApplyStyle) end
            end,
            preview = {
                label = T("Preview Grid"), stop = T("End Preview"),
                on = function() local g = Grid() return g and g.IsPreview and g.IsPreview() end,
                run = function()
                    local g = Grid()
                    if not g then return end
                    if g.IsPreview() then g.TogglePreview() started.grid = nil
                    else g.TogglePreview("Arathi Basin") started.grid = true end
                end,
            },
        },
        {
            title = T("Enemy Team panel"),
            text = T("A compact list of the enemy team in battlegrounds: class colors and specs, healers on top, live health when the game shares it, and every flag and orb carrier marked."),
            choices = {
                { value = true,  label = T("Show It"), desc = T("The panel shows in every battleground. Drag it where you like with the preview.") },
                { value = false, label = T("No Thanks"), desc = T("Leave it off. Turn it on any time under Enemy Team.") },
            },
            get = function() local o = Opts() return (o and o.enemyPanel) and true or false end,
            set = function(v)
                local o = Opts()
                if not o or InCombatLockdown() then return end
                o.enemyPanel = v
                local e = Enemy()
                if e and e.Apply then pcall(e.Apply) end
            end,
            preview = {
                label = T("Preview Panel"), stop = T("End Preview"),
                on = function() local e = Enemy() return e and e.IsTesting and e.IsTesting() end,
                run = function()
                    local e = Enemy()
                    if not (e and e.Test) then return end
                    started.enemy = not e.IsTesting()
                    e.Test()
                end,
            },
        },
        {
            title = T("Mark your healers"),
            text = T("Puts a mark over your own team's healers in battlegrounds, so you always know who to peel for. Friendly nameplates are turned on while marking and put back after."),
            choices = {
                { value = true,  label = T("Mark Them"), desc = T("Turns on by itself every time you enter a battleground.") },
                { value = false, label = T("No Thanks"), desc = T("Leave it off. The Mark Healers button still works whenever you want it.") },
            },
            get = function() local o = Opts() return (o and o.autoMarkHealers) and true or false end,
            set = function(v)
                local o = Opts()
                if o then o.autoMarkHealers = v end
            end,
        },
        {
            title = T("You're all set"),
            text = T("Incoming-BG shows up on its own when you enter a battleground.\n\nType /inc config any time for every other setting, from fonts and colors to your call messages. Type /inc setup to run this again."),
            last = true,
        },
    }

    local f = CreateFrame("Frame", "IncCalloutSetup", UIParent, "BackdropTemplate")
    f:SetSize(W, H)
    f:SetPoint("CENTER", 0, 40)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    tinsert(UISpecialFrames, "IncCalloutSetup")
    Skin(f, { 0.035, 0.035, 0.045, 0.97 }, "trim", 1)

    local bgArt = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    bgArt:SetPoint("TOPLEFT", 1, -1)
    bgArt:SetPoint("BOTTOMRIGHT", -1, 1)
    bgArt:SetTexture(ADDON_PATH .. "Art\\Backdrop.png")
    bgArt:SetVertexColor(0.30, 0.30, 0.30, 1)
    local tintArt = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    tintArt:SetPoint("TOPLEFT", 1, -1)
    tintArt:SetPoint("BOTTOMRIGHT", -1, 1)
    Theme(tintArt, "color", "accent", 0.08)
    local shadeArt = f:CreateTexture(nil, "BACKGROUND", nil, 3)
    shadeArt:SetPoint("TOPLEFT", 1, -170)
    shadeArt:SetPoint("BOTTOMRIGHT", -1, 1)
    Gradient(shadeArt, "VERTICAL", 0, 0, 0, 0.7, 0, 0, 0, 0.15)

    -- The flags at their own size, so they stay sharp
    local flagArt = f:CreateTexture(nil, "BORDER")
    flagArt:SetSize(FLAGS_W, FLAGS_H)
    flagArt:SetPoint("TOP", f, "TOP", 0, -1)
    flagArt:SetTexture(ADDON_PATH .. "Art\\Flags.png")
    flagArt:SetTexCoord(0, FLAGS_W / 512, 0, FLAGS_H / 256)

    local brand = f:CreateFontString(nil, "OVERLAY")
    brand:SetFontObject(FONT_SUB)
    brand:SetPoint("TOPLEFT", 18, -14)
    brand:SetText("I N C O M I N G - B G")
    Theme(brand, "text", "gold", 0.9)

    local close = CreateFrame("Button", nil, f, "BackdropTemplate")
    close:SetSize(26, 24)
    close:SetPoint("TOPRIGHT", -8, -8)
    Skin(close, { 0, 0, 0, 0.65 }, "trim", 0.8)
    close.t = close:CreateFontString(nil, "OVERLAY")
    close.t:SetFontObject(FONT_BUTTON)
    close.t:SetPoint("CENTER")
    close.t:SetText("X")
    Theme(close.t, "text", "gold", 1)
    close:SetScript("OnClick", function() f:Hide() end)

    local title = f:CreateFontString(nil, "OVERLAY")
    title:SetFontObject(FONT_PAGE)
    title:SetPoint("TOP", f, "TOP", 0, -210)
    Theme(title, "text", "gold", 1)

    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOP", title, "BOTTOM", 0, -8)
    line:SetSize(360, 1)
    ThemeGradient(line, "trim", true, 0.9, 0.9)

    local body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    body:SetPoint("TOP", line, "BOTTOM", 0, -14)
    body:SetWidth(W - 90)
    body:SetJustifyH("CENTER")
    body:SetSpacing(3)
    body:SetTextColor(TEXT[1], TEXT[2], TEXT[3])

    -- Choice cards
    local cards = {}
    for i = 1, 3 do
        local c = CreateFrame("Button", nil, f, "BackdropTemplate")
        c:SetSize(CARD_W, CARD_H)
        Skin(c, { 0, 0, 0, 0.6 }, nil)
        c.fill = c:CreateTexture(nil, "BACKGROUND", nil, 1)
        c.fill:SetPoint("TOPLEFT", 1, -1)
        c.fill:SetPoint("BOTTOMRIGHT", -1, 1)
        c.grad = ThemeGradient(c.fill, "accent")
        c.label = c:CreateFontString(nil, "OVERLAY")
        c.label:SetFontObject(FONT_HEAD)
        c.label:SetPoint("TOP", 0, -14)
        c.desc = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        c.desc:SetPoint("TOP", c.label, "BOTTOM", 0, -8)
        c.desc:SetWidth(CARD_W - 20)
        c.desc:SetJustifyH("CENTER")
        c.check = c:CreateFontString(nil, "OVERLAY")
        c.check:SetFontObject(FONT_SUB)
        c.check:SetPoint("BOTTOM", 0, 8)
        c:SetScript("OnEnter", function(self) if not self.picked then self:SetBackdropColor(1, 1, 1, 0.08) end end)
        c:SetScript("OnLeave", function(self) if not self.picked then self:SetBackdropColor(0, 0, 0, 0.6) end end)
        cards[i] = c
    end

    local previewButton = AccentButton(f, "", 170, 28)
    local backButton = AccentButton(f, T("Back"), 110, 30)
    backButton:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -138, 18)
    local nextButton = AccentButton(f, T("Next"), 110, 30)
    nextButton:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 18)
    local settingsButton = AccentButton(f, T("Open Settings"), 150, 30)
    settingsButton:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -138, 18)

    local skipButton = CreateFrame("Button", nil, f)
    skipButton:SetSize(160, 24)
    skipButton:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 18, 21)
    skipButton.t = skipButton:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    skipButton.t:SetPoint("LEFT")
    skipButton.t:SetText(T("Skip, I'll set it up myself"))
    skipButton.t:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
    skipButton:SetScript("OnEnter", function(self) self.t:SetTextColor(TEXT[1], TEXT[2], TEXT[3]) end)
    skipButton:SetScript("OnLeave", function(self) self.t:SetTextColor(MUTED[1], MUTED[2], MUTED[3]) end)
    skipButton:SetScript("OnClick", function() f:Hide() end)

    local dots = f:CreateFontString(nil, "OVERLAY")
    dots:SetFontObject(FONT_SUB)
    dots:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 18, 26)
    dots:SetTextColor(MUTED[1], MUTED[2], MUTED[3])

    local stepIndex = 1

    local function PaintCards(step)
        local current = step.get and step.get()
        for i, c in ipairs(cards) do
            local choice = step.choices and step.choices[i]
            if choice then
                c.picked = (choice.value == current)
                c.label:SetText(choice.label)
                c.desc:SetText(choice.desc)
                if c.picked then
                    c.fill:Show()
                    c:SetBackdropColor(0, 0, 0, 0)
                    local g = P.gold or TEXT
                    c:SetBackdropBorderColor(g[1], g[2], g[3], 1)
                    c.label:SetTextColor(1, 1, 1)
                    c.check:SetText("SELECTED")
                    c.check:SetTextColor(1, 1, 1, 0.9)
                else
                    c.fill:Hide()
                    c:SetBackdropColor(0, 0, 0, 0.6)
                    local t = P.trim or TEXT
                    c:SetBackdropBorderColor(t[1], t[2], t[3], 0.6)
                    local g = P.gold or TEXT
                    c.label:SetTextColor(g[1], g[2], g[3])
                    c.check:SetText("")
                end
            end
        end
    end

    local function Render()
        local step = STEPS[stepIndex]
        title:SetText(step.title)
        body:SetText(step.text)

        local n = step.choices and #step.choices or 0
        local total = n * CARD_W + math.max(0, n - 1) * CARD_GAP
        for i, c in ipairs(cards) do
            c:ClearAllPoints()
            if i <= n then
                c:SetPoint("TOPLEFT", f, "TOP", -total / 2 + (i - 1) * (CARD_W + CARD_GAP), -330)
                local choice = step.choices[i]
                c:SetScript("OnClick", function()
                    step.set(choice.value)
                    PaintCards(step)
                end)
                c:Show()
            else
                c:Hide()
            end
        end
        if n > 0 then PaintCards(step) end

        if step.preview then
            previewButton:ClearAllPoints()
            previewButton:SetPoint("TOP", f, "TOP", 0, -330 - CARD_H - 18)
            previewButton.t:SetText(step.preview.on() and step.preview.stop or step.preview.label)
            previewButton:Show()
        else
            previewButton:Hide()
        end

        -- Step 1 offers Skip; the middle steps show where you are
        local middle = stepIndex > 1 and not step.last
        skipButton:SetShown(stepIndex == 1)
        dots:SetShown(middle)
        if middle then dots:SetText(TF("STEP %d OF %d", stepIndex - 1, #STEPS - 2)) end
        backButton:SetShown(middle)
        settingsButton:SetShown(step.last == true)
        nextButton.t:SetText(stepIndex == 1 and T("Get Started") or (step.last and T("Finish") or T("Next")))
        nextButton:SetWidth(stepIndex == 1 and 140 or 110)
    end

    previewButton:SetScript("OnClick", function()
        local step = STEPS[stepIndex]
        if not step.preview then return end
        if InCombatLockdown() then
            print(CHAT_TAG .. T("Previews can't open during combat."))
            return
        end
        pcall(step.preview.run)
        Render()
    end)

    local function Go(to)
        EndPreviews()
        stepIndex = math.max(1, math.min(#STEPS, to))
        Render()
    end
    nextButton:SetScript("OnClick", function()
        if STEPS[stepIndex].last then f:Hide() else Go(stepIndex + 1) end
    end)
    backButton:SetScript("OnClick", function() Go(stepIndex - 1) end)
    settingsButton:SetScript("OnClick", function()
        f:Hide()
        UI.Open()
    end)

    f:SetScript("OnShow", function()
        ApplyTheme()
        Render()
    end)
    f:SetScript("OnHide", function()
        EndPreviews()
        GameTooltip_Hide()
    end)

    -- Combat: get out of the way
    local watch = CreateFrame("Frame")
    watch:RegisterEvent("PLAYER_REGEN_DISABLED")
    watch:SetScript("OnEvent", function() if f:IsShown() then f:Hide() end end)

    function Setup.Show()
        if InCombatLockdown() then
            print(CHAT_TAG .. T("Setup can't open during combat."))
            return
        end
        local g = Global()
        if g then g.setupSeen = true end
        -- A new player gets this instead of What's New
        if addonNamespace.WhatsNew and addonNamespace.WhatsNew.MarkSeen then addonNamespace.WhatsNew.MarkSeen() end
        stepIndex = 1
        if f:IsShown() then Render() else f:Show() end
        f:Raise()
    end

    function Setup.IsShown() return f:IsShown() end
    function Setup.Frame() return f end
    function Setup.Step() return stepIndex end

    -- Called on every loading screen. Returns true while setup is still
    -- waiting to show, so What's New stays out of the way.
    local checked = false
    function Setup.Check()
        local g = Global()
        if not g then return false end
        if g.setupSeen then return false end
        if not addonNamespace.freshInstall then
            -- Someone updating: they already have their setup
            g.setupSeen = true
            return false
        end
        if checked then return true end
        if S.IsInPvP and S.IsInPvP() then return true end
        checked = true
        C_Timer.After(5, function()
            if InCombatLockdown() or (S.IsInPvP and S.IsInPvP()) then
                checked = false   -- try again on the next loading screen
                return
            end
            Setup.Show()
        end)
        return true
    end
end)()

-- The look, shared with the PvP Stats window so both match
UI.Kit = {
    Skin = Skin, Theme = Theme, Gradient = Gradient, ThemeGradient = ThemeGradient,
    AccentButton = AccentButton, ApplyTheme = ApplyTheme, MakeFont = MakeFont,
    P = P, TEXT = TEXT, MUTED = MUTED, WHITE = WHITE, ADDON_PATH = ADDON_PATH,
    FLAGS_W = FLAGS_W, FLAGS_H = FLAGS_H,
    FONT_TITLE = FONT_TITLE, FONT_PAGE = FONT_PAGE, FONT_HEAD = FONT_HEAD, FONT_NAV = FONT_NAV,
    FONT_LABEL = FONT_LABEL, FONT_BUTTON = FONT_BUTTON, FONT_SUB = FONT_SUB,
}
