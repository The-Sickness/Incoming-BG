-- Incoming BG: base picker (right click a call button to call any base)
-- Split out of IncCallout.lua. Shares that file's pieces through addonNamespace.Core.
local addonName, addonNamespace = ...

-- The add-on's own tooltip instead of the game's shared one (Gamepad.lua)
local GameTooltip, GameTooltip_Hide = addonNamespace.Tooltip, addonNamespace.TooltipHide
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
do
    local MAX_PICKS   = 8
    local PICK_WIDTH  = 130
    local PICK_HEIGHT = 20
    local PICK_GAP    = 4
    local HEADER      = 24

    -- Backup names for BGs whose map markers aren't readable yet
    local FALLBACK_BASES = {
        ["Arathi Basin"]       = { "Stables", "Gold Mine", "Blacksmith", "Lumber Mill", "Farm" },
        ["Battle for Gilneas"] = { "Lighthouse", "Waterworks", "Mines" },
        ["Eye of the Storm"]   = { "Mage Tower", "Draenei Ruins", "Blood Elf Tower", "Fel Reaver Ruins" },
        ["Isle of Conquest"]   = { "Docks", "Hangar", "Workshop", "Quarry", "Refinery" },
    }
    BasePicker.Fallback = FALLBACK_BASES

    local baseNames = {}

    -- Every button that includes a location gets a picker, worded the same
    -- way its left click call is worded.
    local pickSpecs = {}
    for i = 1, #locationButtons do
        local spec = locationButtons[i]
        pickSpecs[#pickSpecs + 1] = {
            button = spec.button,
            label  = TF("%s Incoming", spec.prefix),
            body   = function(base) return spec.prefix .. " Incoming at " .. base end,
        }
    end
    for i = 1, #messageButtons do
        local spec = messageButtons[i]
        if spec.locationJoin then
            pickSpecs[#pickSpecs + 1] = {
                button = spec.button,
                label  = spec.button:GetText(),
                body   = function(base) return GetMessage(spec.type, spec.fallback) .. spec.locationJoin .. base end,
            }
        end
    end

    -- Picker frame, attached to the side of the main window (side set by BasePicker.Position)
    local picker = CreateFrame("Frame", "IncCalloutBasePicker", IncCallout, "SecureFrameTemplate,BackdropTemplate")
    picker:SetPoint("TOPLEFT", IncCallout, "TOPRIGHT", 4, 0)
    picker:SetSize(PICK_WIDTH + 10, HEADER + 4)
    picker:SetClampedToScreen(true)
    picker:SetFrameLevel(IncCallout:GetFrameLevel() + 10)
    picker:SetBackdrop({
        bgFile   = "Interface/Tooltips/UI-Tooltip-Background",
        edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    picker:SetBackdropColor(0, 0, 0, 0.9)
    picker:Hide()

    local title = picker:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", picker, "TOPLEFT", 8, -8)
    title:SetPoint("TOPRIGHT", picker, "TOPRIGHT", -22, -8)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)

    -- The secure snippet writes which call is being sent; this shows it as the title
    picker:SetScript("OnAttributeChanged", function(_, name, value)
        if name == "label" and type(value) == "string" then
            if value:sub(-3) == " to" then title:SetText(value .. ":") else title:SetText(TF("%s at:", value)) end
        end
    end)

    -- Small X that closes the picker without sending anything (secure, works in combat)
    local close = CreateFrame("Button", nil, picker, "SecureHandlerClickTemplate")
    close:SetSize(16, 16)
    close:SetPoint("TOPRIGHT", picker, "TOPRIGHT", -4, -4)
    local closeText = close:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    closeText:SetPoint("CENTER")
    closeText:SetText("X")
    closeText:SetTextColor(1, 0.3, 0.3)
    close:RegisterForClicks("AnyUp")
    close:SetFrameRef("picker", picker)
    close:SetAttribute("_onclick", [[ self:GetFrameRef("picker"):Hide() ]])

    -- One secure button per base
    local pickButtons = {}
    for i = 1, MAX_PICKS do
        local b = CreateFrame("Button", "IncCalloutPick" .. i, picker, "SecureActionButtonTemplate,BackdropTemplate")
        b:SetSize(PICK_WIDTH, PICK_HEIGHT)
        AttachLabel(b, "")
        b:SetAttribute("type", "macro")
        b:SetAttribute("macrotext", "")
        b:RegisterForClicks("AnyUp", "AnyDown")
        b:SetPoint("TOP", picker, "TOP", 0, -(HEADER + (i - 1) * (PICK_HEIGHT + PICK_GAP)))
        StyleButton(b)
        b:Hide()
        pickButtons[i] = b
    end

    -- Highlight the base you're standing at whenever the picker opens
    picker:SetScript("OnShow", function()
        local here = addonNamespace.S.SendPlace(GetSubZoneText())
        local fc = addonNamespace.IncDB and addonNamespace.IncDB.fontColor
        for i = 1, #baseNames do
            local fs = pickButtons[i]:GetFontString()
            if baseNames[i] == here then
                fs:SetText(baseNames[i] .. " " .. T("(you)"))
                fs:SetTextColor(0.2, 1, 0.2, 1)
            else
                fs:SetText(baseNames[i])
                if fc then fs:SetTextColor(fc.r, fc.g, fc.b, fc.a or 1)
                else fs:SetTextColor(1, 1, 1, 1) end
            end
        end
    end)

    -- Secure header that owns the right click and pick snippets
    local header = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
    header:SetFrameRef("picker", picker)
    for i = 1, MAX_PICKS do
        header:SetFrameRef("pick" .. i, pickButtons[i])
    end

    -- Picking a base: let the macro send, then close on release
    for i = 1, MAX_PICKS do
        header:WrapScript(pickButtons[i], "OnClick", [[
            if not down then
                owner:GetFrameRef("picker"):Hide()
            end
        ]])
    end

    -- Right click on a call button: load its per base macros into the picker and open it.
    -- Returning false stops the button's own macro so right click never sends anything.
    local OPEN_SNIPPET = [[
        if button ~= "RightButton" then return end
        if down then return false end
        local picker = owner:GetFrameRef("picker")
        local count = picker:GetAttribute("count") or 0
        if count == 0 then return false end
        if picker:IsShown() and picker:GetAttribute("caller") == self:GetName() then
            picker:Hide()
            return false
        end
        for i = 1, count do
            owner:GetFrameRef("pick" .. i):SetAttribute("macrotext", self:GetAttribute("pick-macro-" .. i) or "")
        end
        picker:SetAttribute("caller", self:GetName())
        picker:SetAttribute("label", self:GetAttribute("pick-label"))
        picker:Hide()
        picker:Show()
        return false
    ]]

    for i = 1, #pickSpecs do
        local ps = pickSpecs[i]
        ps.button:SetAttribute("pick-label", ps.label)
        header:WrapScript(ps.button, "OnClick", OPEN_SNIPPET)
    end

    -- Reads base names from the markers Blizzard places on the BG map
    local function ReadMapBases()
        local found = {}
        pcall(function()
            local mapID = C_Map.GetBestMapForUnit("player")
            if not mapID or not C_AreaPoiInfo or not C_AreaPoiInfo.GetAreaPOIForMap then return end
            local ids = C_AreaPoiInfo.GetAreaPOIForMap(mapID)
            if type(ids) ~= "table" then return end
            local seen = {}
            for _, id in ipairs(ids) do
                local info = C_AreaPoiInfo.GetAreaPOIInfo(mapID, id)
                local name = info and info.name
                if type(name) == "string" and name ~= "" and not seen[name] then
                    seen[name] = true
                    found[#found + 1] = name
                    if #found >= MAX_PICKS then break end
                end
            end
        end)
        return found
    end

    -- Rebuilds the base list and every per base macro. Out of combat only.
    function BasePicker.Refresh(cmd)
        if InCombatLockdown() then return end

        local names = {}
        if IsInBattleground() then
            names = ReadMapBases()
            if #names == 0 then
                local fallback = FALLBACK_BASES[addonNamespace.S.EnglishZone() or ""]
                if fallback then
                    for i = 1, #fallback do names[i] = fallback[i] end
                end
            end
        end

        wipe(baseNames)
        for i = 1, #names do baseNames[i] = addonNamespace.S.SendPlace(names[i]) end
        local count = #baseNames

        picker:SetAttribute("count", count)
        picker:SetHeight(HEADER + count * (PICK_HEIGHT + PICK_GAP) + 4)
        for i = 1, MAX_PICKS do
            local b = pickButtons[i]
            if i <= count then
                b:SetText(baseNames[i])
                b:Show()
            else
                b:SetAttribute("macrotext", "")
                b:Hide()
            end
        end
        if count == 0 and picker:IsShown() then picker:Hide() end

        for i = 1, #pickSpecs do
            local ps = pickSpecs[i]
            for n = 1, MAX_PICKS do
                if n <= count then
                    ps.button:SetAttribute("pick-macro-" .. n, ChatMacro(cmd, ps.body(baseNames[n])))
                else
                    ps.button:SetAttribute("pick-macro-" .. n, nil)
                end
            end
        end

        BasePicker.Position()
    end

    function BasePicker.Count()
        return #baseNames
    end

    -- A copy of the current map's base names, in map order
    function BasePicker.Names()
        local copy = {}
        for i = 1, #baseNames do copy[i] = baseNames[i] end
        return copy
    end

    -- Puts the picker on the left or right of the main window. "auto" picks
    -- whichever side has more screen room. Out of combat only, but the main
    -- window can't move in combat anyway, so the last placement stays valid.
    function BasePicker.Position()
        if InCombatLockdown() then return end
        local side = (addonNamespace.IncDB and addonNamespace.IncDB.pickerSide) or "auto"

        if side == "auto" then
            local left, right = IncCallout:GetLeft(), IncCallout:GetRight()
            if left and right then
                local ratio = IncCallout:GetEffectiveScale() / UIParent:GetEffectiveScale()
                local roomLeft  = left * ratio
                local roomRight = UIParent:GetWidth() - right * ratio
                side = (roomRight >= roomLeft) and "right" or "left"
            else
                side = "right"
            end
        end

        picker:ClearAllPoints()
        if side == "left" then
            picker:SetPoint("TOPRIGHT", IncCallout, "TOPLEFT", -4, 0)
        else
            picker:SetPoint("TOPLEFT", IncCallout, "TOPRIGHT", 4, 0)
        end
    end

    -- Re-place the picker whenever the main window is dragged somewhere new
    IncCallout:HookScript("OnDragStop", function() BasePicker.Position() end)
    locationArea:HookScript("OnDragStop", function() BasePicker.Position() end)

    -- Tooltip on every button that has a picker
    local function ShowPickTooltip(self)
        if TipsOff() then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self:GetText() or T("Callout"), 1, 1, 1)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(T("Left click: call for your location"), 1, 1, 1, true)
        GameTooltip:AddLine(T("Right click: call for any other base"), 0, 1, 0, true)
        if #baseNames == 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(T("Base picking works in battlegrounds with bases."), 0.6, 0.6, 0.6, true)
        end
        GameTooltip:Show()
    end

    for i = 1, #pickSpecs do
        local b = pickSpecs[i].button
        b:HookScript("OnEnter", ShowPickTooltip)
        b:HookScript("OnLeave", GameTooltip_Hide)
    end

    function BasePicker.Close()
        if not InCombatLockdown() and picker:IsShown() then picker:Hide() end
    end
end
