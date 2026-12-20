-- Incoming-BG: Extras.lua
-- What's New window and profile sharing.

local addonName, addonNamespace = ...
local S = addonNamespace.S

local CHAT_TAG = S.CHAT_TAG
local IsInPvP = S.IsInPvP
local OnProfileChanged = S.OnProfileChanged
local OpenSettings = S.OpenSettings
local borderOptions = S.borderOptions
local colorOptions = S.colorOptions
local defaults = S.defaults

-- ============================================================
-- What's New window
-- Shows once per release, on the first login after an update (and on a new
-- install), so players actually find the new features. /incnew shows it again.
-- Update WHATS_NEW_ID and WHATS_NEW for each release.
-- ============================================================

local WHATS_NEW_ID = "12.0.3"
local WHATS_NEW = {
    { "Capture Timers", "Every base on the Tactical Grid shows who holds it: a green bar for your team, red for the enemy. When the enemy is taking a base, its row glows red with a big countdown, and the bottom line warns you. Your own captures count down in green." },
    { "Objective Timers", "A new line at the bottom of the Tactical Grid shows the timers that matter right now: the next rez wave and how many teammates are waiting on it, when a captured flag comes back, Focused and Brutal Assault stacks on the flag carriers in Warsong Gulch and Twin Peaks, the Isle of Conquest siege engine, and the Deephaul Ravine carts." },
    { "New Settings Window", "Incoming-BG has its own settings window now. The Horde and Alliance flags hang across the top and the colors follow your faction: blood red and bronze for the Horde, royal blue and gold for the Alliance. Pages run down the left, a search box finds any setting, and preview buttons show the Tactical Grid, the Battleground Map, the Enemy Team panel and the Match Summary. Open it with /inc config or a right click on the minimap button." },
    { "Map Preview", "See the battleground map in action without queueing. Pick a battleground on the Battleground Map page and press Preview Map, or type /incmap preview. Arathi Basin shows bases changing hands with capture countdowns and calls, Warsong Gulch shows flag carriers, a capture and the respawn countdown, and Silvershard Mines shows the carts. Nothing is sent." },
    { "All New PvP Stats", "The PvP Stats window is rebuilt. An Overview with your win rate, recent form and win rate on every map. This Match shows the full scoreboard for every player, live while you play and saved for your last 50 matches. Plus a clickable Match History and your personal Records." },
    { "Update Notices", "When a newer Incoming-BG comes out, you get one popup letting you know, never in combat or during a match. Turn it off under Help in the settings." },
    { "Movable Alerts", "The warnings in the middle of your screen can be moved and resized, and one switch silences every alert sound. Find Move Alerts, Alert Size and Test Alert on the Alerts page." },
    { "Addon Button", "Incoming-BG is in the addon button by the minimap. Left click opens the settings, right click shows or hides the main window." },
    { "Quick Setup", "New players get a short setup on their first login: how you call, the Enemy Team panel and healer marks. Run it any time with /inc setup." },
    { "Problem Reports", "Type /inc report for everything needed to look into a problem in one box, ready to copy into a CurseForge comment." },
    { "Bigger Win Prediction", "The who wins line at the top of the Tactical Grid is now in large text, so you can read it at a glance." },
}

local WhatsNew = {}
addonNamespace.WhatsNew = WhatsNew

do
    local frame

    local function Build()
        frame = CreateFrame("Frame", "IncCalloutWhatsNew", UIParent, "BackdropTemplate")
        frame:SetSize(430, 120)
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
        frame:SetFrameStrata("DIALOG")
        frame:SetClampedToScreen(true)
        frame:SetMovable(true)
        frame:EnableMouse(true)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", frame.StartMoving)
        frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
        tinsert(UISpecialFrames, "IncCalloutWhatsNew")   -- Escape closes it

        local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        title:SetPoint("TOP", frame, "TOP", 0, -14)
        frame.title = title

        local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        close:SetSize(22, 22)
        close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -3, -3)

        local intro = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        intro:SetPoint("TOP", title, "BOTTOM", 0, -6)
        intro:SetWidth(390)
        intro:SetText("Here's what's new. Every feature can be turned on or off in the settings.")

        frame.rows = {}
        local y = -56
        for i, item in ipairs(WHATS_NEW) do
            local name = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            name:SetPoint("TOPLEFT", frame, "TOPLEFT", 22, y)
            name:SetText(item[1])
            local text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            text:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -2)
            text:SetWidth(386)
            text:SetJustifyH("LEFT")
            text:SetText(item[2])
            y = y - 18 - math.max(12, text:GetStringHeight()) - 6
        end

        -- One time choice: try the Tactical Grid or keep the classic window.
        -- Most players never open the settings, so this is where they choose.
        local box = CreateFrame("Frame", nil, frame, "BackdropTemplate")
        box:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, y - 4)
        box:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, y - 4)
        box:SetHeight(132)
        box:SetBackdrop({
            bgFile = "Interface/Tooltips/UI-Tooltip-Background",
            edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
            tile = false, tileSize = 16, edgeSize = 10,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        box:SetBackdropColor(0.1, 0.1, 0.15, 0.9)
        box:SetBackdropBorderColor(1, 0.82, 0, 0.8)

        local boxTitle = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        boxTitle:SetPoint("TOPLEFT", box, "TOPLEFT", 10, -8)
        boxTitle:SetText("Try the Tactical Grid?")
        local boxText = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        boxText:SetPoint("TOPLEFT", boxTitle, "BOTTOMLEFT", 0, -4)
        boxText:SetWidth(366)
        boxText:SetJustifyH("LEFT")
        local ASK = "A button for every spot on the map, so you can call any base or flag room in one click. "
            .. "It works on Arathi Basin, Eye of the Storm, Battle for Gilneas, Darkspear Islands, Isle of Conquest, Warsong Gulch, Twin Peaks and Alterac Valley, plus maps like Deepwind Gorge. "
            .. "Everywhere else you keep the main window. Change it any time under Tactical Grid, Window Style."
        boxText:SetText(ASK)

        local function Choose(style, message)
            local db = addonNamespace.IncDB
            if not db then return end
            db.gridPromptAnswered = true
            if style then db.windowStyle = style end
            local grid = addonNamespace.S and addonNamespace.S.BaseGrid
            if grid and grid.IsPreview() then grid.TogglePreview() end
            if grid then grid.ApplyStyle() end
            box.tryIt:Hide() box.preview:Hide() box.keep:Hide()
            boxText:SetText(message)
        end

        local function BoxButton(text, x)
            local b = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
            b:SetSize(112, 22)
            b:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", x, 8)
            b:SetText(text)
            return b
        end
        box.tryIt = BoxButton("Try It", 10)
        box.tryIt:SetScript("OnClick", function()
            Choose("grid", "|cff00ff00Tactical Grid is on.|r It pops up on maps that have one. Want timers too? Pick Both under Tactical Grid, Window Style.")
        end)
        box.preview = BoxButton("Preview", 128)
        box.preview:SetScript("OnClick", function()
            local grid = addonNamespace.S and addonNamespace.S.BaseGrid
            if not grid then return end
            if InCombatLockdown() then return end
            if grid.IsPreview() then grid.TogglePreview() else grid.TogglePreview("Arathi Basin") end
        end)
        box.keep = BoxButton("Keep Classic", 246)
        box.keep:SetScript("OnClick", function()
            Choose(nil, "Keeping the classic window. You can try the grid any time under Tactical Grid, Window Style.")
        end)
        frame.promptBox = box
        frame.promptText = boxText
        frame.promptAsk = ASK
        frame.heightPlain = -y + 50
        frame.heightPrompt = -y + 50 + 140

        local settings = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        settings:SetSize(130, 24)
        settings:SetPoint("BOTTOMRIGHT", frame, "BOTTOM", -6, 14)
        settings:SetText("Open Settings")
        settings:SetScript("OnClick", function()
            frame:Hide()
            OpenSettings()
        end)

        local ok = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        ok:SetSize(130, 24)
        ok:SetPoint("BOTTOMLEFT", frame, "BOTTOM", 6, 14)
        ok:SetText("Got It")
        ok:SetScript("OnClick", function() frame:Hide() end)

        frame:SetHeight(frame.heightPlain)
    end

    local function ApplyLook()
        local option = borderOptions[addonNamespace.IncDB and addonNamespace.IncDB.selectedBorderIndex or 1] or borderOptions[1]
        frame:SetBackdrop({
            bgFile   = "Interface/Tooltips/UI-Tooltip-Background",
            edgeFile = option.file,
            tile     = false, tileSize = 16, edgeSize = 8,
            insets   = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        local color = (colorOptions[addonNamespace.IncDB and addonNamespace.IncDB.selectedColorIndex or 1] or colorOptions[1]).color
        frame:SetBackdropColor(color[1], color[2], color[3], math.max(color[4] or 1, 0.92))
    end

    function WhatsNew.MarkSeen()
        if addonNamespace.DB then addonNamespace.DB.global.whatsNewSeen = WHATS_NEW_ID end
    end

    function WhatsNew.Show()
        if not frame then Build() end
        ApplyLook()
        local version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName, "Version")
        frame.title:SetText("Incoming BG  |  What's New" .. ((type(version) == "string" and version ~= "") and ("  (v" .. version .. ")") or ""))
        -- The grid question shows until it's answered, for anyone on the classic window
        local db = addonNamespace.IncDB
        local ask = db and not db.gridPromptAnswered and (db.windowStyle or "classic") == "classic"
        if ask then
            frame.promptText:SetText(frame.promptAsk)
            frame.promptBox.tryIt:Show() frame.promptBox.preview:Show() frame.promptBox.keep:Show()
            frame.promptBox:Show()
            frame:SetHeight(frame.heightPrompt)
        else
            frame.promptBox:Hide()
            frame:SetHeight(frame.heightPlain)
        end
        frame:Show()
        if addonNamespace.DB then addonNamespace.DB.global.whatsNewSeen = WHATS_NEW_ID end
    end

    -- Called on every PLAYER_ENTERING_WORLD. Waits until you're out of PvP
    -- and out of combat, so it never pops up mid match.
    local checked = false
    function WhatsNew.Check()
        if checked or not addonNamespace.DB then return end
        if addonNamespace.DB.global.showWhatsNew == false then checked = true return end
        if addonNamespace.DB.global.whatsNewSeen == WHATS_NEW_ID then checked = true return end
        if IsInPvP() then return end
        checked = true
        C_Timer.After(4, function()
            if InCombatLockdown() or IsInPvP() then
                checked = false   -- try again on the next loading screen
                return
            end
            WhatsNew.Show()
        end)
    end
end

-- ============================================================
-- Profile sharing
-- Exports the current profile as one line of text that can be pasted on
-- another account or shared with friends. Only known settings are written
-- or read back, so a bad or edited string can't break anything. Window,
-- map and minimap positions stay with each player.
-- ============================================================

local Share = {}
addonNamespace.Share = Share

do
    local PREFIX = "IBG1:"
    local SKIP = { minimap = true, userClosed = true, summaryPos = true }
    local SKIP_IN = { bgMap = { point = true } }

    -- Small self contained serializer: tables, strings, numbers and booleans.
    -- Strings are length prefixed, so any text (including | codes) is safe.
    local function Encode(v, out)
        local t = type(v)
        if t == "table" then
            out[#out + 1] = "t"
            for k, val in pairs(v) do
                local kt, vt = type(k), type(val)
                if (kt == "string" or kt == "number")
                    and (vt == "table" or vt == "string" or vt == "number" or vt == "boolean") then
                    Encode(k, out)
                    Encode(val, out)
                end
            end
            out[#out + 1] = "e"
        elseif t == "string" then
            out[#out + 1] = "s" .. #v .. ":" .. v
        elseif t == "number" then
            out[#out + 1] = "n" .. string.format("%.17g", v) .. ";"
        elseif t == "boolean" then
            out[#out + 1] = v and "T" or "F"
        end
    end

    local function Decode(str, pos, depth)
        if depth > 20 then error("too deep") end
        local c = str:sub(pos, pos)
        if c == "t" then
            local tbl = {}
            pos = pos + 1
            while str:sub(pos, pos) ~= "e" do
                if pos > #str then error("unfinished table") end
                local k, v
                k, pos = Decode(str, pos, depth + 1)
                v, pos = Decode(str, pos, depth + 1)
                if type(k) == "table" or type(k) == "boolean" then error("bad key") end
                tbl[k] = v
            end
            return tbl, pos + 1
        elseif c == "s" then
            local colon = str:find(":", pos, true)
            local len = colon and tonumber(str:sub(pos + 1, colon - 1))
            if not len or len < 0 then error("bad string") end
            local value = str:sub(colon + 1, colon + len)
            if #value ~= len then error("short string") end
            return value, colon + len + 1
        elseif c == "n" then
            local semi = str:find(";", pos, true)
            local n = semi and tonumber(str:sub(pos + 1, semi - 1))
            if not n then error("bad number") end
            return n, semi + 1
        elseif c == "T" then
            return true, pos + 1
        elseif c == "F" then
            return false, pos + 1
        end
        error("unknown token")
    end

    local function ToHex(s)
        return (s:gsub(".", function(ch) return string.format("%02x", string.byte(ch)) end))
    end

    local function FromHex(h)
        if #h % 2 ~= 0 or h:find("[^%x]") then return nil end
        return (h:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
    end

    local function DeepCopy(v, skip)
        if type(v) ~= "table" then return v end
        local copy = {}
        for k, val in pairs(v) do
            if not (skip and skip[k]) then copy[k] = DeepCopy(val) end
        end
        return copy
    end

    function Share.Export()
        if not addonNamespace.IncDB then return "" end
        local data = {}
        for key in pairs(defaults.profile) do
            if not SKIP[key] and addonNamespace.IncDB[key] ~= nil then
                data[key] = DeepCopy(addonNamespace.IncDB[key], SKIP_IN[key])
            end
        end
        local out = {}
        Encode({ v = 1, profile = data }, out)
        return PREFIX .. ToHex(table.concat(out))
    end

    -- Returns true, or false and a reason
    function Share.Import(text, newProfileName)
        if InCombatLockdown() then return false, "Profiles can't be imported during combat." end
        text = (text or ""):gsub("%s", "")
        if text:sub(1, #PREFIX) ~= PREFIX then
            return false, "That isn't an Incoming BG profile string."
        end
        local raw = FromHex(text:sub(#PREFIX + 1))
        if not raw then return false, "The profile string is damaged. Copy it again and make sure you got all of it." end
        local ok, decoded, stop = pcall(Decode, raw, 1, 0)
        if not ok or type(decoded) ~= "table" or type(decoded.profile) ~= "table" or stop ~= #raw + 1 then
            return false, "The profile string is damaged. Copy it again and make sure you got all of it."
        end

        newProfileName = newProfileName and newProfileName:match("^%s*(.-)%s*$") or ""
        if newProfileName ~= "" then
            addonNamespace.DB:SetProfile(newProfileName)
            addonNamespace.SyncProfile()
        end

        -- Only settings this version knows about, and only the same kind of value
        local applied = 0
        for key, value in pairs(decoded.profile) do
            local default = defaults.profile[key]
            if default ~= nil and not SKIP[key] and type(value) == type(default) then
                if type(value) == "table" then
                    local keep = SKIP_IN[key] and addonNamespace.IncDB[key] and DeepCopy(addonNamespace.IncDB[key]) or nil
                    addonNamespace.IncDB[key] = DeepCopy(value, SKIP_IN[key])
                    if keep then
                        for k in pairs(SKIP_IN[key]) do addonNamespace.IncDB[key][k] = keep[k] end
                    end
                else
                    addonNamespace.IncDB[key] = value
                end
                applied = applied + 1
            end
        end
        if applied == 0 then return false, "That profile string had no settings in it." end
        OnProfileChanged()
        return true
    end

    -- Popup window with a selectable text box, used for both export and import
    local frame, box, nameBox, nameLabel, importButton, hint

    local function Build()
        frame = CreateFrame("Frame", "IncCalloutShareFrame", UIParent, "BackdropTemplate")
        frame:SetSize(460, 300)
        frame:SetPoint("CENTER")
        frame:SetFrameStrata("DIALOG")
        frame:SetClampedToScreen(true)
        frame:SetMovable(true)
        frame:EnableMouse(true)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", frame.StartMoving)
        frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
        frame:SetBackdrop({
            bgFile   = "Interface/Tooltips/UI-Tooltip-Background",
            edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
            tile     = false, tileSize = 16, edgeSize = 12,
            insets   = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        frame:SetBackdropColor(0.05, 0.05, 0.07, 0.95)
        tinsert(UISpecialFrames, "IncCalloutShareFrame")

        frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        frame.title:SetPoint("TOP", frame, "TOP", 0, -12)

        local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        close:SetSize(22, 22)
        close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -3, -3)

        hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        hint:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -38)
        hint:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -38)
        hint:SetJustifyH("LEFT")

        local scroll = CreateFrame("ScrollFrame", "IncCalloutShareScroll", frame, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -72)
        scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -34, 84)
        local scrollBg = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
        scrollBg:SetPoint("TOPLEFT", scroll, "TOPLEFT", -4, 4)
        scrollBg:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 4, -4)
        scrollBg:SetColorTexture(0, 0, 0, 0.5)

        box = CreateFrame("EditBox", nil, scroll)
        box:SetMultiLine(true)
        box:SetMaxLetters(0)
        box:SetAutoFocus(false)
        box:SetFontObject(ChatFontSmall or GameFontHighlightSmall)
        box:SetWidth(400)
        box:SetScript("OnEscapePressed", function() frame:Hide() end)
        scroll:SetScrollChild(box)
        scroll:SetScript("OnMouseDown", function() box:SetFocus() end)

        nameLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        nameLabel:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16, 62)
        nameLabel:SetText("Save as a new profile (optional):")

        nameBox = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
        nameBox:SetSize(200, 20)
        nameBox:SetPoint("LEFT", nameLabel, "RIGHT", 10, 0)
        nameBox:SetAutoFocus(false)
        nameBox:SetMaxLetters(40)
        nameBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

        importButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        importButton:SetSize(130, 24)
        importButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOM", -6, 16)
        importButton:SetText("Import")
        importButton:SetScript("OnClick", function()
            local okImport, reason = Share.Import(box:GetText(), nameBox:GetText())
            if okImport then
                print(CHAT_TAG .. "Profile imported" .. ((nameBox:GetText() or "") ~= "" and (" as \"" .. nameBox:GetText() .. "\"") or "") .. ".")
                frame:Hide()
            else
                print(CHAT_TAG .. reason)
            end
        end)

        frame.closeButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        frame.closeButton:SetSize(130, 24)
        frame.closeButton:SetText("Close")
        frame.closeButton:SetScript("OnClick", function() frame:Hide() end)
    end

    function Share.ShowExport()
        if not frame then Build() end
        frame.title:SetText("Export Profile")
        hint:SetText("Press Ctrl+C to copy this text, then paste it into Import Profile on another account or send it to a friend. Window and map positions aren't included.")
        nameLabel:Hide()
        nameBox:Hide()
        importButton:Hide()
        frame.closeButton:ClearAllPoints()
        frame.closeButton:SetPoint("BOTTOM", frame, "BOTTOM", 0, 16)
        local text = Share.Export()
        box:SetText(text)
        box:SetScript("OnTextChanged", function(self, user)
            if user then self:SetText(text) self:HighlightText() end   -- read only
        end)
        frame:Show()
        box:SetFocus()
        box:HighlightText()
    end

    function Share.ShowImport()
        if not frame then Build() end
        frame.title:SetText("Import Profile")
        hint:SetText("Paste a profile string below with Ctrl+V. Leave the name blank to replace your current profile, or type a name to save it as a new profile.")
        nameLabel:Show()
        nameBox:Show()
        nameBox:SetText("")
        importButton:Show()
        frame.closeButton:ClearAllPoints()
        frame.closeButton:SetPoint("BOTTOMLEFT", frame, "BOTTOM", 6, 16)
        box:SetScript("OnTextChanged", nil)
        box:SetText("")
        frame:Show()
        box:SetFocus()
    end
end

-- Shared with the files that load after this one
addonNamespace.S.WhatsNew = WhatsNew

-- ============================================================
-- Copy window
-- A box of plain text to copy out of the game: the /inc report and the
-- Enemy Team log both use it.
-- ============================================================

local CopyWindow = {}
addonNamespace.CopyWindow = CopyWindow

do
    local frame, box, titleText, hintText

    local function Build()
        frame = CreateFrame("Frame", "IncCalloutCopyFrame", UIParent, "BackdropTemplate")
        frame:SetSize(720, 480)
        frame:SetPoint("CENTER")
        frame:SetFrameStrata("DIALOG")
        frame:SetClampedToScreen(true)
        frame:SetMovable(true)
        frame:EnableMouse(true)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", frame.StartMoving)
        frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
        frame:SetBackdrop({
            bgFile   = "Interface/Tooltips/UI-Tooltip-Background",
            edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
            tile     = false, tileSize = 16, edgeSize = 12,
            insets   = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        frame:SetBackdropColor(0.05, 0.05, 0.07, 0.95)
        tinsert(UISpecialFrames, "IncCalloutCopyFrame")

        titleText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        titleText:SetPoint("TOP", frame, "TOP", 0, -12)

        local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        close:SetSize(22, 22)
        close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -3, -3)

        hintText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        hintText:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -38)
        hintText:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -38)
        hintText:SetJustifyH("LEFT")

        local scroll = CreateFrame("ScrollFrame", "IncCalloutCopyScroll", frame, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -72)
        scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -34, 16)
        local bg = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
        bg:SetPoint("TOPLEFT", scroll, "TOPLEFT", -4, 4)
        bg:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 4, -4)
        bg:SetColorTexture(0, 0, 0, 0.5)

        box = CreateFrame("EditBox", nil, scroll)
        box:SetMultiLine(true)
        box:SetMaxLetters(0)
        box:SetAutoFocus(false)
        box:SetFontObject(ChatFontSmall or GameFontHighlightSmall)
        box:SetWidth(660)
        box:SetScript("OnEscapePressed", function() frame:Hide() end)
        -- Read only: typing puts the text back
        box:SetScript("OnTextChanged", function(self, user)
            if user and self.fullText then self:SetText(self.fullText) end
        end)
        scroll:SetScrollChild(box)
        scroll:SetScript("OnMouseDown", function() box:SetFocus() end)
    end

    function CopyWindow.Show(title, hint, text)
        if not frame then Build() end
        titleText:SetText(title or "Incoming-BG")
        hintText:SetText((hint and (hint .. " ") or "") .. "Click in the box, press Ctrl+A then Ctrl+C to copy it all.")
        box.fullText = text or ""
        box:SetText(box.fullText)
        box:SetCursorPosition(0)
        frame:Show()
        box:SetFocus()
        box:HighlightText()
    end

    function CopyWindow.IsShown() return frame ~= nil and frame:IsShown() end
    function CopyWindow.Text() return box and box.fullText or nil end
end

-- ============================================================
-- /inc report
-- Everything needed to look into a problem, in one box to copy and paste
-- into a CurseForge comment: versions, where you are, the main settings,
-- and the same checks the separate debug commands print.
-- ============================================================

local Report = {}
addonNamespace.Report = Report

do
    -- Chat color codes and icons don't belong in a pasted report
    local function Plain(text)
        text = tostring(text)
        text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
        return text
    end

    -- Runs one of the debug commands and keeps what it would have printed.
    -- This goes through the game's own print handler hook rather than
    -- replacing the global print, which would taint it for Blizzard's code.
    local function Capture(fn)
        local lines = {}
        if not (getprinthandler and setprinthandler) then
            return { "(this game version can't collect this check; type the command for it in chat)" }
        end
        local realHandler = getprinthandler()
        setprinthandler(function(...)
            local parts = {}
            for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
            lines[#lines + 1] = Plain(table.concat(parts, " "))
        end)
        local ok, err = pcall(fn)
        setprinthandler(realHandler)
        if not ok then lines[#lines + 1] = "(this check hit an error: " .. Plain(err) .. ")" end
        if #lines == 0 then lines[1] = "(nothing to show)" end
        return lines
    end

    local function Safe(fn, ...)
        local ok, a, b, c, d = pcall(fn, ...)
        if not ok then return nil end
        if issecretvalue and (issecretvalue(a) or issecretvalue(b)) then return nil end
        return a, b, c, d
    end

    local function Build()
        local out = {}
        local function add(line) out[#out + 1] = line end
        local function section(name) add("") add(name) end
        local db = addonNamespace.IncDB or {}

        local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
        local version = getMeta and Safe(getMeta, addonName, "Version") or "?"
        local gameVersion, build, _, toc = Safe(GetBuildInfo)
        add("Incoming-BG report")
        add("Written " .. date("%Y-%m-%d %H:%M:%S"))

        section("VERSIONS")
        add("  Incoming-BG " .. tostring(version))
        local newest = addonNamespace.Updates and addonNamespace.Updates.Newest and addonNamespace.Updates.Newest()
        if newest then add("  Newest Incoming-BG seen from other players: " .. newest) end
        add("  Game " .. tostring(gameVersion) .. " build " .. tostring(build) .. " (interface " .. tostring(toc) .. ")")
        add("  Client " .. (S.IS_FOREVER and "WoW Forever" or "Retail") .. ", language " .. tostring(Safe(GetLocale)))

        section("CHARACTER")
        local _, class = Safe(UnitClass, "player")
        add("  " .. tostring(class) .. ", level " .. tostring(Safe(UnitLevel, "player")) .. ", " .. tostring(Safe(UnitFactionGroup, "player")))

        section("WHERE")
        local inInstance, instanceType = Safe(IsInInstance)
        local mapID = C_Map and C_Map.GetBestMapForUnit and Safe(C_Map.GetBestMapForUnit, "player")
        add("  Zone " .. tostring(Safe(GetRealZoneText)) .. ", subzone " .. tostring(Safe(GetSubZoneText)) .. ", map " .. tostring(mapID))
        add("  Instance " .. tostring(inInstance) .. " (" .. tostring(instanceType) .. "), in PvP " .. tostring(S.IsInPvP and S.IsInPvP()))
        local matchTime = C_PvP and C_PvP.GetActiveMatchDuration and Safe(C_PvP.GetActiveMatchDuration)
        if type(matchTime) == "number" and matchTime > 0 then
            add(string.format("  Match time %d:%02d", math.floor(matchTime / 60), matchTime % 60))
        end
        add("  In combat " .. tostring(Safe(InCombatLockdown)))

        section("MAIN SETTINGS")
        local profile = addonNamespace.DB and Safe(addonNamespace.DB.GetCurrentProfile, addonNamespace.DB)
        add("  Profile " .. tostring(profile))
        add("  Window style " .. tostring(db.windowStyle or "classic") .. ", objective timers " .. tostring(db.gridTimers ~= false))
        add("  Enemy Team panel " .. tostring(db.enemyPanel and true or false) .. ", auto mark healers " .. tostring(db.autoMarkHealers and true or false))
        add("  Base alerts " .. tostring(db.baseAlerts and true or false) .. ", alert sounds " .. tostring(db.alertSounds ~= false)
            .. ", alert size " .. tostring(db.alertScale or 1))

        section("ENEMY TEAM CHECK")
        local EP = addonNamespace.EnemyPanel
        for _, l in ipairs(Capture(function() if EP and EP.Check then EP.Check() end end)) do add("  " .. l) end

        section("HEALER MARKS")
        for _, l in ipairs(Capture(function() if SlashCmdList.INCMARKS then SlashCmdList.INCMARKS("") end end)) do add("  " .. l) end

        local BGMap = S.BGMap
        if S.IsInPvP and S.IsInPvP() then
            section("BASES")
            for _, l in ipairs(Capture(function() if BGMap and BGMap.DebugBases then BGMap.DebugBases() end end)) do add("  " .. l) end
            section("FLAGS")
            for _, l in ipairs(Capture(function() if BGMap and BGMap.DebugFlags then BGMap.DebugFlags() end end)) do add("  " .. l) end
        end

        section("LAST BATTLEGROUND LOG")
        local okLog, logText = pcall(function() return EP and EP.LogText and (EP.LogText()) end)
        if okLog and type(logText) == "string" then
            for l in (logText .. "\n"):gmatch("(.-)\n") do add("  " .. Plain(l)) end
        else
            add("  (no log)")
        end

        section("OTHER ADDONS LOADED")
        local getNum = (C_AddOns and C_AddOns.GetNumAddOns) or GetNumAddOns
        local getInfo = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
        local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
        local names = {}
        local count = getNum and Safe(getNum) or 0
        for i = 1, count or 0 do
            local name = Safe(getInfo, i)
            if name and name ~= addonName and Safe(isLoaded, i) then names[#names + 1] = name end
        end
        table.sort(names)
        add("  " .. #names .. ": " .. (#names > 0 and table.concat(names, ", ") or "none"))

        return table.concat(out, "\n")
    end

    Report.Build = Build

    function Report.Show()
        local ok, text = pcall(Build)
        if not ok then
            text = "Incoming-BG report\nThe report hit an error while building: " .. tostring(text)
        end
        CopyWindow.Show("Incoming-BG Report",
            "Paste this into your CurseForge comment or message so the problem can be looked into.", text)
    end
end

-- ============================================================
-- Update notice
-- Every copy of Incoming-BG tells the others which version it is, over the
-- addon channel of your battleground, group and guild. Hear a newer one and
-- you get one popup for that version, out of combat and outside a match.
-- ============================================================

local Updates = {}
addonNamespace.Updates = Updates

do
    local PREFIX = "IncBGVer"
    local MIN_GAP = 600          -- seconds between announcing on the same channel
    local lastSent = {}
    local pending = nil          -- a newer version heard, waiting for a good moment

    local function MyVersion()
        local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
        local ok, v = pcall(getMeta, addonName, "Version")
        return ok and type(v) == "string" and v or nil
    end

    -- "12.0.10" > "12.0.9": compare number by number
    local function Newer(a, b)
        local pa, pb = {}, {}
        for n in tostring(a):gmatch("%d+") do pa[#pa + 1] = tonumber(n) end
        for n in tostring(b):gmatch("%d+") do pb[#pb + 1] = tonumber(n) end
        if #pa == 0 or #pb == 0 then return false end
        for i = 1, math.max(#pa, #pb) do
            local x, y = pa[i] or 0, pb[i] or 0
            if x ~= y then return x > y end
        end
        return false
    end
    Updates.Newer = Newer

    local function Global() return addonNamespace.DB and addonNamespace.DB.global end
    local function Enabled() return not (addonNamespace.IncDB and addonNamespace.IncDB.updateNotice == false) end

    local function Send(channel)
        local mine = MyVersion()
        if not (mine and C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
        if InCombatLockdown() then return end
        local now = GetTime()
        if lastSent[channel] and now - lastSent[channel] < MIN_GAP then return end
        local ok = pcall(C_ChatInfo.SendAddonMessage, PREFIX, "V:" .. mine, channel)
        if ok then lastSent[channel] = now end
    end

    local function Announce()
        if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then Send("INSTANCE_CHAT")
        elseif IsInRaid() then Send("RAID")
        elseif IsInGroup() then Send("PARTY") end
        if IsInGuild() then Send("GUILD") end
    end
    Updates.Announce = Announce

    StaticPopupDialogs["INCOMINGBG_UPDATE_OUT"] = {
        text = "A newer Incoming-BG is out: %s\nYou have %s.\n\nUpdate it through the CurseForge app, then restart the game.",
        button1 = OKAY or "OK",
        button2 = "Stop Reminders",
        OnAccept = function() end,
        OnCancel = function(_, _, reason)
            if reason == "clicked" and addonNamespace.IncDB then
                addonNamespace.IncDB.updateNotice = false
                print(S.CHAT_TAG .. "Update reminders are off. Turn them back on under Help in the settings.")
            end
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }

    -- Shows the notice when the moment is right: out of combat, not in a match
    local function TryShow()
        if not pending or not Enabled() then return end
        if InCombatLockdown() or (S.IsInPvP and S.IsInPvP()) then return end
        local g = Global()
        if not g then return end
        if g.updateSeen and not Newer(pending, g.updateSeen) then pending = nil return end
        local mine = MyVersion()
        if not (mine and Newer(pending, mine)) then pending = nil return end
        g.updateSeen = pending
        StaticPopup_Show("INCOMINGBG_UPDATE_OUT", pending, mine)
        print(S.CHAT_TAG .. "A newer Incoming-BG is out (" .. pending .. "). You have " .. mine .. ".")
        pending = nil
    end
    Updates.TryShow = TryShow

    local function Heard(version)
        if type(version) ~= "string" or (issecretvalue and issecretvalue(version)) then return end
        version = version:match("^V:([%d%.]+)$")
        local mine = MyVersion()
        if not (version and mine and Newer(version, mine)) then return end
        local g = Global()
        if g then
            -- Remember the newest version anyone has, for /inc report
            if not g.updateNewest or Newer(version, g.updateNewest) then g.updateNewest = version end
        end
        if not pending or Newer(version, pending) then pending = version end
        TryShow()
    end
    Updates.Heard = Heard   -- for tests

    function Updates.Newest()
        local g = Global()
        return g and g.updateNewest
    end

    local ev = CreateFrame("Frame")
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    end
    ev:RegisterEvent("CHAT_MSG_ADDON")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:RegisterEvent("GROUP_ROSTER_UPDATE")
    ev:RegisterEvent("PLAYER_REGEN_ENABLED")
    ev:SetScript("OnEvent", function(_, event, prefix, message, _, sender)
        if event == "CHAT_MSG_ADDON" then
            if prefix ~= PREFIX then return end
            pcall(Heard, message)
        elseif event == "PLAYER_REGEN_ENABLED" then
            TryShow()
            Announce()
        else
            -- Give the group a moment to settle, then say hello
            C_Timer.After(event == "PLAYER_ENTERING_WORLD" and 12 or 4, function()
                pcall(Announce)
                TryShow()
            end)
        end
    end)
end
