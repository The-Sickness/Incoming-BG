-- Incoming-BG: Options.lua
-- Window button scripts, minimap button and the settings panel.

local addonName, addonNamespace = ...
local T, TF = addonNamespace.T, addonNamespace.TF   -- translations
local S = addonNamespace.S

local APP_NAME = S.APP_NAME
local AceConfig = S.AceConfig
local AceConfigDialog = S.AceConfigDialog
local AceConfigRegistry = S.AceConfigRegistry
local ApplyAllAppearance = S.ApplyAllAppearance
local ApplyFontSettings = S.ApplyFontSettings
local ApplyLogo = S.ApplyLogo
local BGMap = S.BGMap
local BasePicker = S.BasePicker
local CHAT_TAG = S.CHAT_TAG
local ICON_NAME = S.ICON_NAME
local IncCallout = S.IncCallout
local LDB = S.LDB
local LDBIcon = S.LDBIcon
local LSM = S.LSM
local RebuildMacros = S.RebuildMacros
local Stats = S.Stats
local borderOptions = S.borderOptions
local buttonMessages = S.buttonMessages
local colorOptions = S.colorOptions
local logoValues = S.logoValues
local pvpStatsButton = S.pvpStatsButton
local shareButton = S.shareButton

-- Other button scripts

pvpStatsButton:SetScript("OnClick", function()
    Stats.frame:SetShown(not Stats.frame:IsShown())
end)

pvpStatsButton:SetScript("OnEnter", function(self)
    if addonNamespace.IncDB and addonNamespace.IncDB.showButtonTooltips == false then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(T("PVP Stats"), nil, nil, nil, nil, true)
    GameTooltip:AddLine(T("Honor, Conquest, ratings, and battleground records for all your characters."), 1, 1, 1, true)
    GameTooltip:Show()
end)
pvpStatsButton:SetScript("OnLeave", GameTooltip_Hide)

shareButton:SetScript("OnEnter", function(self)
    if addonNamespace.IncDB and addonNamespace.IncDB.showButtonTooltips == false then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(T("Share Incoming-BG Addon"), 1, 1, 1)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(T("Let your teammates know about Incoming-BG!"), 0, 1, 0, true)
    GameTooltip:AddLine(T("In a battleground: sends to instance chat."), 1, 1, 1, true)
    GameTooltip:AddLine(T("Outside PvP: sends in /say."), 1, 1, 1, true)
    GameTooltip:Show()
end)
shareButton:SetScript("OnLeave", GameTooltip_Hide)

-- Minimap and settings panel

local settingsCategoryID = nil
function addonNamespace.SetSettingsCategory(id) settingsCategoryID = id end

local function ResolveSettingsCategoryID()
    if settingsCategoryID ~= nil then return settingsCategoryID end
    if SettingsPanel and SettingsPanel.GetAllCategories then
        local ok, categories = pcall(SettingsPanel.GetAllCategories, SettingsPanel)
        if ok and type(categories) == "table" then
            for _, category in ipairs(categories) do
                local name = (category.GetName and category:GetName()) or category.name
                if name == APP_NAME then
                    settingsCategoryID = (category.GetID and category:GetID()) or category.ID
                    return settingsCategoryID
                end
            end
        end
    end
    return nil
end

local function OpenSettings()
    -- Incoming-BG's own settings window (SettingsUI.lua)
    local ui = addonNamespace.SettingsUI
    if ui and ui.Open then
        local ok, opened = pcall(ui.Open)
        if ok and opened then return end
    end
    local id = ResolveSettingsCategoryID()
    if id ~= nil and Settings and Settings.OpenToCategory then
        if pcall(Settings.OpenToCategory, id) then return end
    end
    AceConfigDialog:Open(APP_NAME)
end

local function ToggleMainWindow()
    if InCombatLockdown() then
        print(CHAT_TAG .. T("The window can't be shown or hidden during combat."))
        return
    end
    local show = not IncCallout:IsShown()
    if addonNamespace.IncDB then addonNamespace.IncDB.userClosed = not show end
    IncCallout:SetShown(show)
end

-- Globals for the Toggle keybinds in Bindings.xml
function IncomingBG_ToggleMainWindow() ToggleMainWindow() end
function IncomingBG_ToggleMap() BGMap.Toggle() end
function IncomingBG_ToggleStats()
    if Stats.frame:IsShown() then Stats.frame:Hide() else Stats.frame:Show() end
end

local ldbObject = LDB:NewDataObject(APP_NAME, {
    type = "data source",
    text = APP_NAME,
    icon = "Interface\\AddOns\\IncCallout\\Icon\\INC.png",
    OnClick = function(_, button)
        if button == "MiddleButton" or (button == "LeftButton" and IsShiftKeyDown()) then
            BGMap.Toggle()
        elseif button == "LeftButton" then
            ToggleMainWindow()
        else
            OpenSettings()
        end
    end,
    OnTooltipShow = function(tooltip)
        tooltip:AddLine("|cff00ff00Incoming-BG|r")
        tooltip:AddLine("|cffffff00" .. T("Left Click:") .. "|r " .. T("Toggle the main window"), 1, 1, 1)
        tooltip:AddLine("|cffffff00" .. T("Shift Left Click:") .. "|r " .. T("Toggle the battleground map"), 1, 1, 1)
        tooltip:AddLine("|cffffff00" .. T("Middle Click:") .. "|r " .. T("Toggle the battleground map"), 1, 1, 1)
        tooltip:AddLine("|cffffff00" .. T("Right Click:") .. "|r " .. T("Open settings"), 1, 1, 1)
    end,
})

-- The addon button by the minimap (the addon compartment). The TOC names
-- these three functions. Clients without the compartment ignore them.
function IncomingBG_OnAddonCompartmentClick(_, button)
    if button == "LeftButton" and IsShiftKeyDown() then
        BGMap.Toggle()
    elseif button == "RightButton" then
        ToggleMainWindow()
    else
        OpenSettings()
    end
end

function IncomingBG_OnAddonCompartmentEnter(_, frame)
    GameTooltip:SetOwner(frame or UIParent, "ANCHOR_LEFT")
    GameTooltip:AddLine("|cff00ff00Incoming-BG|r")
    GameTooltip:AddLine("|cffffff00" .. T("Left Click:") .. "|r " .. T("Open settings"), 1, 1, 1)
    GameTooltip:AddLine("|cffffff00" .. T("Right Click:") .. "|r " .. T("Toggle the main window"), 1, 1, 1)
    GameTooltip:AddLine("|cffffff00" .. T("Shift Left Click:") .. "|r " .. T("Toggle the battleground map"), 1, 1, 1)
    GameTooltip:Show()
end

function IncomingBG_OnAddonCompartmentLeave()
    GameTooltip:Hide()
end

local function ApplyMinimapVisibility()
    if not addonNamespace.IncDB or not LDBIcon:IsRegistered(ICON_NAME) then return end
    LDBIcon:Refresh(ICON_NAME, addonNamespace.IncDB.minimap)
    if addonNamespace.IncDB.minimap.hide then
        LDBIcon:Hide(ICON_NAME)
    else
        LDBIcon:Show(ICON_NAME)
    end
end

-- Options

local function NotifyOptions()
    AceConfigRegistry:NotifyChange(APP_NAME)
end

local function MessageChanged()
    RebuildMacros()
    NotifyOptions()
end

local MESSAGE_GROUPS = {
    { key = "sendMore",    name = "Send More Message",    button = "Send More" },
    { key = "inc",         name = "INC Message",          button = "Inc" },
    { key = "allClear",    name = "All Clear Message",    button = "All Clear" },
    { key = "buffRequest", name = "Buff Request Message", button = "Buffs" },
    { key = "healRequest", name = "Heal Request Message", button = "Heals" },
    { key = "efcRequest",  name = "EFC Request Message",  button = "EFC" },
    { key = "fcRequest",   name = "FC Request Message",   button = "FC" },
}

local messageArgs = {
    englishPlaces = {
        type = "toggle", name = "Base Names in English", order = 0.5, width = "full",
        desc = "Calls name every base in English, like Blacksmith and Lumber Mill, so players on every game language understand them. Turn it off to send the names your game uses.",
        hidden = function()
            local l = GetLocale and GetLocale() or "enUS"
            return l == "enUS" or l == "enGB"
        end,
        get = function() return addonNamespace.IncDB.englishPlaces ~= false end,
        set = function(_, v)
            addonNamespace.IncDB.englishPlaces = v
            RebuildMacros()
            AceConfigRegistry:NotifyChange(APP_NAME)
        end,
    },
    randomMode = {
        type = "toggle", name = "Random Messages", order = 0, width = "full",
        desc = "Each button picks a random message from its list instead of the one selected below, and rolls a new one after every call. Custom messages are always used as written. Messages can't change during combat, so a new roll waits for combat to end.",
        get = function() return addonNamespace.IncDB.randomMessages end,
        set = function(_, v)
            addonNamespace.IncDB.randomMessages = v
            RebuildMacros()
            AceConfigRegistry:NotifyChange(APP_NAME)
        end,
    },
}
for order, group in ipairs(MESSAGE_GROUPS) do
    local key = group.key
    messageArgs[key] = {
        type = "group", name = group.name, inline = true, order = order,
        args = {
            predefined = {
                type = "select", name = "Predefined", order = 1,
                desc = addonNamespace.TF("Select the message for the '%s' button.", addonNamespace.T(group.button)),
                values = buttonMessages[key],
                disabled = function() return addonNamespace.IncDB.randomMessages end,
                get = function() return addonNamespace.IncDB[key .. "Index"] end,
                set = function(_, v)
                    addonNamespace.IncDB[key .. "Index"] = v
                    MessageChanged()
                end,
            },
            custom = {
                type = "input", name = "Custom", order = 2,
                desc = "Overrides the predefined message. Chat messages are limited to 255 characters, including the location, so very long messages are shortened.",
                get = function() return addonNamespace.IncDB.customMessages[key] end,
                set = function(_, v)
                    addonNamespace.IncDB.customMessages[key] = v or ""
                    MessageChanged()
                end,
            },
            clear = {
                type = "execute", name = "Clear", order = 3,
                func = function()
                    addonNamespace.IncDB.customMessages[key] = ""
                    MessageChanged()
                end,
            },
            preview = {
                type = "description", order = 4, fontSize = "medium",
                name = function() return addonNamespace.getPreviewText(key) end,
            },
        },
    }
end

-- Tactical Grid messages: one group per call, each with 5 predefined messages
-- and a custom one. {n} is how many are coming and {base} is the base.
local GRID_MESSAGE_GROUPS = {
    { key = "gridInc",  name = "1 to 5+ Incoming", sample = "3" },
    { key = "gridHelp", name = "Help" },
    { key = "gridSafe", name = "Safe" },
    { key = "gridOmw",  name = "OMW" },
    { key = "gridFlagInc", name = "INC (flag maps)" },
    { key = "gridEfc",     name = "EFC (flag maps)" },
    { key = "gridFc",      name = "FC (flag maps)" },
    { key = "gridRogue",   name = "Rogue (MORE line)" },
    { key = "gridStealth", name = "Stealth (MORE line)" },
    { key = "gridDef",     name = "Def (MORE line)" },
    { key = "gridLeaving", name = "Leaving (MORE line)" },
}

local function GridPreview(key, sample)
    local base = (key == "gridFlagInc" or key == "gridEfc" or key == "gridFc") and "Ally Ramp" or nil
    local o = addonNamespace.IncDB
    local custom = o.customMessages and o.customMessages[key]
    local template
    if custom and custom ~= "" then
        template = custom
    elseif o.randomMessages then
        return "|cff00ff00Random message from the list|r"
    else
        local list = buttonMessages[key]
        template = list and list[o[key .. "Index"] or 1] or ""
    end
    base = base or (o.gridShortCalls and "BS" or "Blacksmith")
    local fill = S.BaseGrid and S.BaseGrid.FillTemplate
    local text = fill and fill(template, sample, base) or template
    return "|cff00ff00Sends: " .. text .. "|r"
end

local function GridMessageChanged()
    RebuildMacros()
    if InCombatLockdown() then print(CHAT_TAG .. T("Grid messages will update when combat ends.")) end
end

local gridMessageArgs = {}
for order, group in ipairs(GRID_MESSAGE_GROUPS) do
    local key = group.key
    gridMessageArgs[key] = {
        type = "group", name = group.name, inline = true, order = 20 + order,
        args = {
            predefined = {
                type = "select", name = "Predefined", order = 1,
                values = buttonMessages[key],
                disabled = function() return addonNamespace.IncDB.randomMessages end,
                get = function() return addonNamespace.IncDB[key .. "Index"] end,
                set = function(_, v)
                    addonNamespace.IncDB[key .. "Index"] = v
                    GridMessageChanged()
                end,
            },
            custom = {
                type = "input", name = "Custom", order = 2,
                desc = group.sample
                    and addonNamespace.T("Write your own. Use {base} where the base name goes and {n} for how many are coming. If you leave them out, they're added for you.")
                    or addonNamespace.T("Write your own. Use {base} where the base name goes. If you leave them out, they're added for you."),
                get = function() return addonNamespace.IncDB.customMessages[key] end,
                set = function(_, v)
                    addonNamespace.IncDB.customMessages[key] = v or ""
                    GridMessageChanged()
                end,
            },
            clear = {
                type = "execute", name = "Clear", order = 3,
                func = function()
                    addonNamespace.IncDB.customMessages[key] = ""
                    GridMessageChanged()
                end,
            },
            preview = {
                type = "description", order = 4, fontSize = "medium",
                name = function() return GridPreview(key, group.sample) end,
            },
        },
    }
end

local function ResetProfile()
    if addonNamespace.DB then
        addonNamespace.DB:ResetProfile()
        print(CHAT_TAG .. T("Settings reset to defaults."))
    end
end

-- Use the same profile value and increments as the grid's -/+ buttons.
-- PLAYER_REGEN_ENABLED rebuilds the grid from this value after combat.
local function SetGridScale(_, value)
    local db = addonNamespace.IncDB
    if not db then return end
    local scale = math.max(0.6, math.min(1.5, math.floor(value * 10 + 0.5) / 10))
    db.gridScale = scale
    -- Only change the frame scale. Rebuilding secure buttons on every
    -- slider tick would also interrupt the current preview.
    if not InCombatLockdown() and _G.IncCalloutBaseGrid then
        _G.IncCalloutBaseGrid:SetScale(scale)
    end
end

-- Buttons page: a checkbox for every call button
local function ApplyButtonChange()
    ApplyAllAppearance()
    if InCombatLockdown() then
        print(CHAT_TAG .. T("The window will update when combat ends."))
    end
end

local buttonArgs = {
    info = {
        type = "description", order = 0, fontSize = "medium",
        name = "Untick any button you don't use. The remaining buttons close the gaps and the window shrinks to fit, in both the standard window and Compact Mode.\n\nHidden buttons keep their keybinds, so you can hide a button and still use it from the keyboard.\n",
    },
    showAll = {
        type = "execute", name = "Show All", order = 1,
        desc = "Puts every button back.",
        func = function()
            wipe(addonNamespace.IncDB.hiddenButtons)
            ApplyButtonChange()
        end,
    },
    spacer = { type = "description", name = " ", order = 2 },
}
for i, entry in ipairs(S.CallButtonList) do
    local label = entry.name
    buttonArgs["btn_" .. entry.id] = {
        type = "toggle", name = label, order = 10 + i,
        desc = (entry.id == "share") and "The Share button only shows in the standard window."
            or (entry.id == "healers") and "Lists your team's healers in chat."
            or (entry.id == "markHealers") and "Turns healer icons over your team's nameplates on and off."
            or (entry.id == "pvpStats") and "Opens the PvP Stats window."
            or nil,
        get = function()
            local hidden = addonNamespace.IncDB.hiddenButtons
            return not (hidden and hidden[entry.id])
        end,
        set = function(_, v)
            local o = addonNamespace.IncDB
            o.hiddenButtons = o.hiddenButtons or {}
            o.hiddenButtons[entry.id] = (not v) or nil
            ApplyButtonChange()
        end,
    }
end

local options = {
    name = APP_NAME,
    type = "group",
    args = {
        messageSettings = {
            type = "group", name = "Message Settings", order = 1,
            args = messageArgs,
        },
        appearanceSettings = {
            type = "group", name = "Appearance Settings", order = 2,
            args = {
                fontColor = {
                    type = "color", name = "Button Font Color", hasAlpha = true, order = 1,
                    get = function()
                        local c = addonNamespace.IncDB.fontColor
                        return c.r, c.g, c.b, c.a
                    end,
                    set = function(_, r, g, b, a)
                        addonNamespace.IncDB.fontColor = { r = r, g = g, b = b, a = a }
                        ApplyFontSettings()
                    end,
                },
                buttonColor = {
                    type = "color", name = "Button Color", hasAlpha = true, order = 2,
                    get = function()
                        local c = addonNamespace.IncDB.buttonColor
                        return c.r, c.g, c.b, c.a
                    end,
                    set = function(_, r, g, b, a)
                        addonNamespace.IncDB.buttonColor = { r = r, g = g, b = b, a = a }
                        ApplyAllAppearance()
                    end,
                },
                borderStyle = {
                    type = "select", name = "Border Style", style = "dropdown", order = 3,
                    values = function()
                        local v = {}
                        for i, o in ipairs(borderOptions) do v[i] = o.name end
                        return v
                    end,
                    get = function() return addonNamespace.IncDB.selectedBorderIndex end,
                    set = function(_, v)
                        addonNamespace.IncDB.selectedBorderIndex = v
                        ApplyAllAppearance()
                    end,
                },
                backdropColor = {
                    type = "select", name = "Backdrop Color", style = "dropdown", order = 4,
                    values = function()
                        local v = {}
                        for i, o in ipairs(colorOptions) do v[i] = o.name end
                        return v
                    end,
                    get = function() return addonNamespace.IncDB.selectedColorIndex end,
                    set = function(_, v)
                        addonNamespace.IncDB.selectedColorIndex = v
                        ApplyAllAppearance()
                    end,
                },
                statusbarTexture = {
                    type = "select", name = "Button Texture", order = 5,
                    dialogControl = "LSM30_Statusbar",
                    values = function() return LSM:HashTable("statusbar") end,
                    get = function() return addonNamespace.IncDB.statusbarTexture end,
                    set = function(_, v)
                        addonNamespace.IncDB.statusbarTexture = v
                        ApplyAllAppearance()
                    end,
                },
                scaleOption = {
                    type = "range", name = "GUI Window Scale", order = 6, min = 0.5, max = 2.0, step = 0.05,
                    get = function() return addonNamespace.IncDB.scale end,
                    set = function(_, v)
                        addonNamespace.IncDB.scale = v
                        ApplyAllAppearance()
                        BasePicker.Position()
                    end,
                },
                lockGUI = {
                    type = "toggle", name = "Lock GUI Window", order = 7,
                    get = function() return addonNamespace.IncDB.isLocked end,
                    set = function(_, v) addonNamespace.IncDB.isLocked = v end,
                },
                pickerSide = {
                    type = "select", name = "Base Picker Side", style = "dropdown", order = 7.5,
                    desc = "Where the base picker opens when you right click a call button. Auto opens on whichever side of the window has more screen room.",
                    values = { auto = "Auto", left = "Left", right = "Right" },
                    sorting = { "auto", "left", "right" },
                    get = function() return addonNamespace.IncDB.pickerSide or "auto" end,
                    set = function(_, v)
                        addonNamespace.IncDB.pickerSide = v
                        BasePicker.Position()
                    end,
                },
                logoSelection = {
                    type = "select", name = "Logo Selection", style = "dropdown", order = 8,
                    values = logoValues,
                    get = function() return addonNamespace.IncDB.selectedLogo end,
                    set = function(_, v)
                        addonNamespace.IncDB.selectedLogo = v
                        ApplyLogo()
                    end,
                },
                logoColor = {
                    type = "color", name = "Logo Color", hasAlpha = true, order = 9,
                    get = function()
                        local c = addonNamespace.IncDB.logoColor
                        return c.r, c.g, c.b, c.a
                    end,
                    set = function(_, r, g, b, a)
                        addonNamespace.IncDB.logoColor = { r = r, g = g, b = b, a = a }
                        ApplyLogo()
                    end,
                },
                enemySpecLabels = {
                    type = "toggle", name = "Show Enemy Specs", order = 11, width = "full",
                    desc = "In battlegrounds, shows each enemy player's spec above their nameplate so you can spot healers. Enemy nameplates must be turned on.",
                    get = function() return addonNamespace.IncDB.enemySpecLabels end,
                    set = function(_, v)
                        addonNamespace.IncDB.enemySpecLabels = v
                        if addonNamespace.RefreshSpecLabels then addonNamespace.RefreshSpecLabels() end
                    end,
                },
                settingsArt = {
                    type = "toggle", name = "Settings Window Art", order = 10.5,
                    desc = "The Horde and Alliance flags across the top of this settings window, the battlefield behind it, and your faction's crest on each page. Turn it off for a plain dark window. The colors still follow your faction either way.",
                    get = function() return addonNamespace.IncDB.settingsArt ~= false end,
                    set = function(_, v) addonNamespace.IncDB.settingsArt = v end,
                },
                minimapButtonEnable = {
                    type = "toggle", name = "Enable MiniMap Button", order = 10,
                    get = function() return not addonNamespace.IncDB.minimap.hide end,
                    set = function(_, v)
                        addonNamespace.IncDB.minimap.hide = not v
                        ApplyMinimapVisibility()
                    end,
                },
            },
        },
        shareSettings = {
            type = "group", name = "Share Profile", order = 98,
            args = {
                shareInfo = {
                    type = "description", order = 1, fontSize = "medium",
                    name = "Copy your whole Incoming BG setup as text, then paste it on another account or send it to friends and your guild. Colors, fonts, borders, button textures, messages, map settings and every option are included. Window and map positions are not.\n",
                },
                exportProfile = {
                    type = "execute", name = "Export Profile", order = 2,
                    desc = "Opens a window with your current profile as text, ready to copy.",
                    func = function() addonNamespace.Share.ShowExport() end,
                },
                importProfile = {
                    type = "execute", name = "Import Profile", order = 3,
                    desc = "Opens a window to paste a profile string into. You can replace your current profile or save it as a new one.",
                    func = function() addonNamespace.Share.ShowImport() end,
                },
            },
        },
        buttonSettings = {
            type = "group", name = "Buttons", order = 2.05,
            args = buttonArgs,
        },
        gridSettings = {
            type = "group", name = "Tactical Grid", order = 2.07,
            args = {
                info = {
                    type = "description", order = 0, fontSize = "medium",
                    name = "A window with a row for every spot on the map and every call on every row. Call a fight anywhere in one click, even one you can only see from somewhere else.\n\nBase maps like Arathi Basin, Eye of the Storm, Battle for Gilneas, Darkspear Islands and Isle of Conquest get 1 to 5+, Help, Safe and OMW on every base. Warsong Gulch and Twin Peaks get INC, EFC, FC, Help and OMW on every spot, plus Kill EFC, Protect FC, Return and Regroup. Alterac Valley gets INC, Help, Safe and OMW on every tower, bunker, graveyard and mine, in sections you can fold up. Other maps with a few bases use the points on the map.\n\nThe top line shows who wins and when. Click it to send that to your team.\n",
                },
                windowStyle = {
                    type = "select", name = "Window Style", order = 1, width = "double",
                    desc = "Classic: the main window everywhere, like always.\n\nTactical Grid: the grid on the maps that have one, the main window on every other map. Never both at once.\n\nBoth: the grid and the main window together, so you keep the main window's timers and flag info next to the grid.",
                    values = { classic = "Classic", grid = "Tactical Grid", both = "Both" },
                    sorting = { "classic", "grid", "both" },
                    get = function() return addonNamespace.IncDB.windowStyle or "classic" end,
                    set = function(_, v)
                        addonNamespace.IncDB.windowStyle = v
                        addonNamespace.IncDB.gridPromptAnswered = true
                        if not (S.BaseGrid and S.BaseGrid.ApplyStyle()) then
                            print(CHAT_TAG .. T("Your window style will change when combat ends."))
                        end
                    end,
                },
                windowStyleInfo = {
                    type = "description", order = 1.1, fontSize = "medium",
                    name = function()
                        local maps = S.IS_FOREVER
                            and "Warsong Gulch, Arathi Basin, Darkspear Islands and Alterac Valley"
                            or "Arathi Basin, Eye of the Storm, Battle for Gilneas, Darkspear Islands, Isle of Conquest, Warsong Gulch, Twin Peaks and Alterac Valley, plus maps like Deepwind Gorge"
                        return "|cffffd100Main window:|r quick calls where you're standing, keybinds, timers and flag info. Works on every map.\n|cffffd100Tactical Grid:|r a button for every spot on the map, on the maps that have one: " .. maps .. ". On every other map you get the main window.\n"
                    end,
                },
                gridScale = {
                    type = "range", name = "Tactical Grid Size", order = 1.2, width = "full",
                    desc = "Resize the entire grid, including text and buttons. Use Preview to see changes outside a match. Changes made in combat apply when combat ends.",
                    min = 0.6, max = 1.5, step = 0.1, isPercent = true,
                    get = function() return addonNamespace.IncDB.gridScale or 1 end,
                    set = SetGridScale,
                },
                resetGridScale = {
                    type = "execute", name = "Reset Grid Size", order = 1.3,
                    desc = "Restore the default grid size and keep the saved position.",
                    func = function() SetGridScale(nil, 1) end,
                },
                premadeMode = {
                    type = "toggle", name = "Pre-made Mode", order = 1.5, width = "full",
                    desc = "One switch for coordinated groups: turns on the MORE line, short base names and the short message for every grid call, like \"3 INC BS\" and \"EFC Ally Ramp\". Turn it off to put your own settings back. Custom messages you wrote stay as they are.",
                    get = function() return addonNamespace.IncDB.premadeMode end,
                    set = function(_, v)
                        if S.BaseGrid then S.BaseGrid.SetPremade(v) end
                        if InCombatLockdown() then print(CHAT_TAG .. T("The grid will update when combat ends.")) end
                    end,
                },
                gridMore = {
                    type = "toggle", name = "Show the MORE Line", order = 1.6, width = "full",
                    desc = "Adds a line under each grid row with Rogue and Stealth, plus Def and Leaving on base maps, and EFC and FC on Eye of the Storm and Darkspear Islands. The MORE and LESS button on the grid does the same thing.",
                    get = function() return addonNamespace.IncDB.gridMore end,
                    set = function(_, v)
                        addonNamespace.IncDB.gridMore = v
                        RebuildMacros()
                        if InCombatLockdown() then print(CHAT_TAG .. T("The grid will update when combat ends.")) end
                    end,
                },
                gridShortCalls = {
                    type = "toggle", name = "Short Base Names", order = 3, width = "full",
                    desc = "Uses short base names in grid calls, like BS, LM and GM instead of Blacksmith, Lumber Mill and Gold Mine. Pair it with the short messages below for quick calls like \"3 INC BS\".",
                    get = function() return addonNamespace.IncDB.gridShortCalls end,
                    set = function(_, v)
                        addonNamespace.IncDB.gridShortCalls = v
                        RebuildMacros()
                    end,
                },
                gridTimers = {
                    type = "toggle", name = "Objective Timers", order = 3.4, width = "full",
                    desc = "A line at the bottom of the grid with the timers that matter right now: the next spirit healer rez wave and how many teammates are waiting on it, when a captured flag comes back, Focused and Brutal Assault stacks on the flag carriers in Warsong Gulch and Twin Peaks, the Isle of Conquest siege engine build, and the Deephaul Ravine carts.",
                    get = function() return addonNamespace.IncDB.gridTimers ~= false end,
                    set = function(_, v)
                        addonNamespace.IncDB.gridTimers = v
                        RebuildMacros()
                        if InCombatLockdown() then print(CHAT_TAG .. T("The grid will update when combat ends.")) end
                    end,
                },
                gridTypeColors = {
                    type = "toggle", name = "Color Buttons by Call", order = 3.5, width = "full",
                    desc = "Red for incoming and EFC, orange for Help, green for Safe and FC, blue for OMW. Turn it off to use your button color everywhere.",
                    get = function() return addonNamespace.IncDB.gridTypeColors ~= false end,
                    set = function(_, v)
                        addonNamespace.IncDB.gridTypeColors = v
                        RebuildMacros()
                    end,
                },
                gridLocked = {
                    type = "toggle", name = "Lock the Tactical Grid", order = 4, width = "full",
                    desc = "Stops the Tactical Grid from being dragged.",
                    get = function() return addonNamespace.IncDB.gridLocked end,
                    set = function(_, v) addonNamespace.IncDB.gridLocked = v end,
                },
                previewMap = {
                    type = "select", name = "Preview Map", order = 4.5,
                    disabled = function() return S.IsInBattleground() end,
                    desc = "Pick a battleground to see its grid outside a match.",
                    values = function()
                        local v = {}
                        for _, name in ipairs(S.BaseGrid and S.BaseGrid.PreviewMaps() or {}) do v[name] = name end
                        return v
                    end,
                    sorting = function() return S.BaseGrid and S.BaseGrid.PreviewMaps() or {} end,
                    get = function()
                        -- A map saved on the other game falls back to this game's first one
                        local list = S.BaseGrid and S.BaseGrid.PreviewMaps() or {}
                        local want = addonNamespace.IncDB.gridPreviewMap
                        for _, m in ipairs(list) do if m == want then return want end end
                        return list[1] or "Arathi Basin"
                    end,
                    set = function(_, v)
                        addonNamespace.IncDB.gridPreviewMap = v
                        -- Switch maps straight away when a preview is already open
                        if S.BaseGrid and S.BaseGrid.IsPreview() and S.BaseGrid.PreviewName() ~= v then
                            S.BaseGrid.TogglePreview(v)
                        end
                    end,
                },
                preview = {
                    type = "execute", order = 5,
                    name = function() return S.BaseGrid.ActionName() end,
                    desc = function() return S.BaseGrid.ActionTip() end,
                    func = function() S.BaseGrid.ToggleFromSettings() end,
                },
                messagesHeader = { type = "header", name = "Grid Messages", order = 20 },
                messagesInfo = {
                    type = "description", order = 20.5, fontSize = "medium",
                    name = "Pick a message for each grid call or write your own. {base} becomes the base and {n} becomes how many are coming. Random Messages under Message Settings works here too.\n",
                },
                resetPos = {
                    type = "execute", name = "Reset Position", order = 6,
                    desc = "Moves the Tactical Grid back to the middle of the screen.",
                    func = function()
                        addonNamespace.IncDB.gridPos = nil
                        if S.BaseGrid then S.BaseGrid.ResetPosition() end
                    end,
                },
            },
        },
        windowSettings = {
            type = "group", name = "Window", order = 2.1,
            args = {
                showHeader = { type = "header", name = "When the Window Opens", order = 1 },
                autoShowBG = {
                    type = "toggle", name = "Show in Battlegrounds", order = 2,
                    desc = "Opens the main window automatically when you enter a battleground.",
                    get = function() return addonNamespace.IncDB.autoShowBG end,
                    set = function(_, v) addonNamespace.IncDB.autoShowBG = v end,
                },
                rememberClosed = {
                    type = "toggle", name = "Remember If I Closed It", order = 4, width = "full",
                    desc = "If you close the main window, it stays closed in later matches until you open it again (minimap button, keybind or /inc).",
                    get = function() return addonNamespace.IncDB.rememberClosed end,
                    set = function(_, v) addonNamespace.IncDB.rememberClosed = v end,
                },

                layoutHeader = { type = "header", name = "Layout and Buttons", order = 10 },
                compactMode = {
                    type = "toggle", name = "Compact Mode", order = 11, width = "full",
                    desc = "Turns the main window into a slim two row bar with smaller buttons. The score, logo and Share button are hidden, and the location line moves to the bottom. Button text is capped at size 11 so it fits. Can't change during combat; it switches as soon as combat ends.",
                    get = function() return addonNamespace.IncDB.compactMode end,
                    set = function(_, v)
                        addonNamespace.IncDB.compactMode = v
                        ApplyAllAppearance()
                        if InCombatLockdown() then
                            print(CHAT_TAG .. T("Compact Mode will switch when combat ends."))
                        end
                    end,
                },
                buttonsOnly = {
                    type = "toggle", name = "Buttons Only", order = 11.5, width = "full",
                    desc = "Removes the window's background, border, logo, score and location line, so only the buttons show. The empty space between buttons lets clicks through. Hover the buttons and a move handle appears on their left and a close X on their right; locking the window hides the move handle. Open it again with the minimap button, a keybind or /inc. Can't change during combat; it switches as soon as combat ends.",
                    get = function() return addonNamespace.IncDB.buttonsOnly end,
                    set = function(_, v)
                        addonNamespace.IncDB.buttonsOnly = v
                        ApplyAllAppearance()
                        if InCombatLockdown() then
                            print(CHAT_TAG .. T("Buttons Only will switch when combat ends."))
                        end
                    end,
                },
                adaptButtons = {
                    type = "toggle", name = "Adapt Buttons to the Map", order = 12, width = "full",
                    desc = "Dims buttons that don't apply where you are, like EFC and FC in battlegrounds without flags. Dimmed buttons and their keybinds send nothing.",
                    get = function() return addonNamespace.IncDB.adaptButtons end,
                    set = function(_, v)
                        addonNamespace.IncDB.adaptButtons = v
                        if not RebuildMacros() then
                            print(CHAT_TAG .. T("Buttons will update when combat ends."))
                        end
                    end,
                },
                showButtonTooltips = {
                    type = "toggle", name = "Button Tooltips", order = 13, width = "full",
                    desc = "Tooltips when you hover anything on the main window and the Tactical Grid: what a call button will send and where, its keybind, and what the other buttons do. Untick to turn them all off.",
                    get = function() return addonNamespace.IncDB.showButtonTooltips ~= false end,
                    set = function(_, v) addonNamespace.IncDB.showButtonTooltips = v end,
                },
                keybindNote = {
                    type = "description", order = 14, fontSize = "medium",
                    name = "\nKeybinds: every call button can be bound in the game's Key Bindings screen, under AddOns, Incoming-BG. Keybinds work in combat and with the window closed.\n",
                },

                updatesHeader = { type = "header", name = "Updates", order = 20 },
                setupHeader = { type = "header", name = "Setup", order = 17 },
                runSetup = {
                    type = "execute", name = "Run Setup", order = 18,
                    desc = "The quick setup new players see: how you call, the Enemy Team panel and healer marks. Type /inc setup to do the same.",
                    func = function() if addonNamespace.Setup then addonNamespace.Setup.Show() end end,
                },
                showWhatsNew = {
                    type = "toggle", name = "Show What's New After Updates", order = 21, width = "full",
                    desc = "On the first login after an update, a window lists the new features. It shows once per update. Type /incnew to see it again any time.",
                    get = function() return addonNamespace.DB.global.showWhatsNew ~= false end,
                    set = function(_, v) addonNamespace.DB.global.showWhatsNew = v end,
                },
                whatsNewNow = {
                    type = "execute", name = "Show What's New", order = 22,
                    func = function() addonNamespace.WhatsNew.Show() end,
                },
            },
        },
        alertSettings = {
            type = "group", name = "Alerts", order = 2.2,
            args = {
                info = {
                    type = "description", order = 0, fontSize = "medium",
                    name = "Every alert here is local. Only you see and hear it, and nothing is sent to your team.\n",
                },
                queueHeader = { type = "header", name = "Queue and Start", order = 1 },
                queuePopAlert = {
                    type = "toggle", name = "Queue Pop Sound", order = 2, width = "full",
                    desc = "Plays a loud sound when a battleground queue pops. It uses the Master channel, so you hear it even with game sounds turned down. If you haven't answered after 20 seconds, it plays once more.",
                    get = function() return addonNamespace.IncDB.queuePopAlert ~= false end,
                    set = function(_, v) addonNamespace.IncDB.queuePopAlert = v end,
                },
                queuePopFlash = {
                    type = "toggle", name = "Flash the WoW Icon on the Taskbar", order = 3, width = "full",
                    desc = "Flashes WoW's icon on your taskbar when the queue pops, so you notice even when the game is in the background. Windows only lets a program flash its own icon, not the whole taskbar.",
                    disabled = function() return addonNamespace.IncDB.queuePopAlert == false end,
                    get = function() return addonNamespace.IncDB.queuePopFlash ~= false end,
                    set = function(_, v) addonNamespace.IncDB.queuePopFlash = v end,
                },
                gatesWarning = {
                    type = "toggle", name = "Gates Opening Warning", order = 4, width = "full",
                    desc = "A warning and sound 10 seconds before the gates open in a battleground, and again when they open.",
                    get = function() return addonNamespace.IncDB.gatesWarning ~= false end,
                    set = function(_, v) addonNamespace.IncDB.gatesWarning = v end,
                },

                basesHeader = { type = "header", name = "During the Match", order = 10 },
                baseAlerts = {
                    type = "toggle", name = "Base Under Attack Alerts", order = 11, width = "full",
                    desc = "Shows a warning in the middle of your screen when the enemy starts taking a base.",
                    get = function() return addonNamespace.IncDB.baseAlerts end,
                    set = function(_, v) addonNamespace.IncDB.baseAlerts = v end,
                },
                baseAlertsOnlyOurs = {
                    type = "toggle", name = "Only Bases We Hold", order = 12,
                    desc = "Only warn when a base your team holds is attacked. Turn off to also hear about neutral bases the enemy goes for.",
                    disabled = function() return not addonNamespace.IncDB.baseAlerts end,
                    get = function() return addonNamespace.IncDB.baseAlertsOnlyOurs end,
                    set = function(_, v) addonNamespace.IncDB.baseAlertsOnlyOurs = v end,
                },
                baseAlertSound = {
                    type = "toggle", name = "Play a Sound", order = 13,
                    disabled = function() return not addonNamespace.IncDB.baseAlerts end,
                    get = function() return addonNamespace.IncDB.baseAlertSound end,
                    set = function(_, v) addonNamespace.IncDB.baseAlertSound = v end,
                },
                callNearAlert = {
                    type = "toggle", name = "Alert When a Call Is Near Me", order = 14, width = "full",
                    desc = "Plays a sound and shows a short warning when a teammate calls the base you're standing at, or the one you left in the last 30 seconds. Works for calls made with Incoming-BG and calls typed in chat like 3 lh.",
                    get = function() return addonNamespace.IncDB.callNearAlert end,
                    set = function(_, v) addonNamespace.IncDB.callNearAlert = v end,
                },

                displayHeader = { type = "header", name = "Alert Display", order = 20 },
                alertSounds = {
                    type = "toggle", name = "Alert Sounds", order = 21, width = "full",
                    desc = "Turn off to silence every Incoming-BG alert sound at once: gates, base attacks and calls near you. The warnings still show.",
                    get = function() return addonNamespace.IncDB.alertSounds ~= false end,
                    set = function(_, v) addonNamespace.IncDB.alertSounds = v end,
                },
                alertScale = {
                    type = "range", name = "Alert Size", order = 22, isPercent = true,
                    min = 0.5, max = 2, step = 0.05,
                    desc = "How big the warnings in the middle of your screen are.",
                    get = function() return addonNamespace.IncDB.alertScale or 1 end,
                    set = function(_, v)
                        addonNamespace.IncDB.alertScale = v
                        if S.ApplyAlertLayout then S.ApplyAlertLayout() end
                    end,
                },
                alertMove = {
                    type = "execute", order = 23,
                    name = function() return (S.AlertsMoving and S.AlertsMoving()) and "Done Moving" or "Move Alerts" end,
                    desc = "Shows where the warnings appear as a box you can drag. Right click the box or press this again when you're done.",
                    func = function() if S.AlertMove then S.AlertMove(not S.AlertsMoving()) end end,
                },
                alertTest = {
                    type = "execute", name = "Test Alert", order = 24,
                    desc = "Shows a sample warning with its sound.",
                    func = function() if S.AlertTest then S.AlertTest() end end,
                },
                alertReset = {
                    type = "execute", name = "Reset Alerts", order = 25,
                    desc = "Puts the warnings back in their first spot and size.",
                    func = function() if S.AlertReset then S.AlertReset() end end,
                },
            },
        },
        battlegroundSettings = {
            type = "group", name = "Battleground", order = 2.3,
            args = {
                flagsHeader = { type = "header", name = "Flags", order = 1 },
                showCarrierInfo = {
                    type = "toggle", name = "Flag Carrier Name and Spec", order = 2, width = "full",
                    desc = "Shows who is carrying each flag, in class color, on the map and on the main window. Enemy carriers also show their spec, taken from the scoreboard. In Eye of the Storm it also tells whether your team or the enemy has the flag.",
                    get = function() return addonNamespace.IncDB.showCarrierInfo ~= false end,
                    set = function(_, v) addonNamespace.IncDB.showCarrierInfo = v end,
                },
                carrierHealth = {
                    type = "toggle", name = "Flag Carrier Health", order = 2.5, width = "full",
                    desc = "Shows the flag carrier's health as a bar behind the carrier line on the main window: red for the enemy carrier, green for yours. It fades when the game can't see the carrier and goes away after a while.",
                    disabled = function() return addonNamespace.IncDB.showCarrierInfo == false end,
                    get = function() return addonNamespace.IncDB.carrierHealth ~= false end,
                    set = function(_, v) addonNamespace.IncDB.carrierHealth = v end,
                },
                showFlagTimers = {
                    type = "toggle", name = "Flag Timers", order = 3, width = "full",
                    desc = "Shows how long each carrier has held the flag. After a capture, a faded flag on its spawn counts down until it comes back. The countdown is learned the first time a flag respawns on each map, so the very first capture shows \"Respawning\" instead.",
                    get = function() return addonNamespace.IncDB.showFlagTimers ~= false end,
                    set = function(_, v) addonNamespace.IncDB.showFlagTimers = v end,
                },

                readoutHeader = { type = "header", name = "Readouts", order = 10 },
                showRezTimer = {
                    type = "toggle", name = "Spirit Healer Rez Timer", order = 11, width = "full",
                    desc = "While you're dead and waiting at a spirit healer, shows the countdown to the next rez wave on the main window and the map.",
                    get = function() return addonNamespace.IncDB.showRezTimer end,
                    set = function(_, v) addonNamespace.IncDB.showRezTimer = v end,
                },
                showBasesToWin = {
                    type = "toggle", name = "Bases Needed to Win", order = 12, width = "full",
                    desc = "In base battlegrounds, shows about how many bases your team needs to hold to win from the current score. It assumes every base earns the same, so treat it as an estimate.",
                    get = function() return addonNamespace.IncDB.showBasesToWin end,
                    set = function(_, v) addonNamespace.IncDB.showBasesToWin = v end,
                },

                autoHeader = { type = "header", name = "Automatic", order = 20 },
                autoMarkHealers = {
                    type = "toggle", name = "Mark Healers Automatically", order = 21, width = "full",
                    desc = "Turns on Mark Healers every time you enter a battleground.",
                    get = function() return addonNamespace.IncDB.autoMarkHealers end,
                    set = function(_, v) addonNamespace.IncDB.autoMarkHealers = v end,
                },
                autoRelease = {
                    type = "toggle", name = "Auto Release in Battlegrounds", order = 22, width = "full",
                    desc = "Releases your spirit automatically when you die in a battleground, so you never miss a rez wave. It waits if you have a way to rez yourself (soulstone, Reincarnation and similar) so you can choose, and it never runs outside battlegrounds.",
                    get = function() return addonNamespace.IncDB.autoRelease end,
                    set = function(_, v) addonNamespace.IncDB.autoRelease = v end,
                },
            },
        },
        enemySettings = {
            type = "group", name = "Enemy Team", order = 2.35,
            args = {
                info = {
                    type = "description", order = 0, fontSize = "medium",
                    name = "A compact list of the enemy team in battlegrounds: names in class color with their spec, healers on top, and a flag on whoever is carrying your flag. Click a name to target that enemy. A live health bar shows while the game can see that enemy (your target, focus, mouseover, a nearby nameplate, a flag carrier or a teammate's target), and the last known health stays up dimmed for 30 seconds after. The server doesn't send health for enemies far from you, so no addon can show live health for the whole team at once.\n\nRoles and specs are only readable before the gates open, so the list fills in during the prep time. Each enemy's role is remembered, so players you meet again are sorted right even if they join late. Type /incenemy to turn it on or off, or /incenemy test to see it now.\n",
                },
                enemyPanel = {
                    type = "toggle", name = "Show the Enemy Team Panel", order = 1, width = "full",
                    get = function() return addonNamespace.IncDB.enemyPanel end,
                    set = function(_, v)
                        if InCombatLockdown() then
                            print(CHAT_TAG .. T("The Enemy Team panel can't be turned on or off during combat."))
                            return
                        end
                        addonNamespace.IncDB.enemyPanel = v
                        if addonNamespace.EnemyPanel then addonNamespace.EnemyPanel.Apply() end
                    end,
                },
                enemyPanelTest = {
                    type = "execute", order = 1.5,
                    name = function()
                        return (addonNamespace.EnemyPanel and addonNamespace.EnemyPanel.IsTesting()) and "End Test" or "Test Panel"
                    end,
                    desc = "Shows the panel with a pretend enemy team so you can see what it looks like and drag it where you want it. Works anywhere outside a battleground, even with the panel turned off. Type /incenemy test to do the same.",
                    func = function()
                        if addonNamespace.EnemyPanel then addonNamespace.EnemyPanel.Test() end
                        AceConfigRegistry:NotifyChange(APP_NAME)
                    end,
                },
                enemyPanelHealth = {
                    type = "toggle", name = "Health Bars", order = 2,
                    desc = "Shows a health bar behind an enemy's name while the game can see them.",
                    disabled = function() return not addonNamespace.IncDB.enemyPanel and not (addonNamespace.EnemyPanel and addonNamespace.EnemyPanel.IsTesting()) end,
                    get = function() return addonNamespace.IncDB.enemyPanelHealth ~= false end,
                    set = function(_, v) addonNamespace.IncDB.enemyPanelHealth = v end,
                },
                enemyPanelKeepHealth = {
                    type = "toggle", name = "Keep Last Known Health", order = 2.1,
                    desc = "When an enemy goes out of view, their last health stays on the bar, dimmed, for 30 seconds. Hover a name to see how old it is.",
                    disabled = function() return not addonNamespace.IncDB.enemyPanel and not (addonNamespace.EnemyPanel and addonNamespace.EnemyPanel.IsTesting()) end,
                    get = function() return addonNamespace.IncDB.enemyPanelKeepHealth ~= false end,
                    set = function(_, v) addonNamespace.IncDB.enemyPanelKeepHealth = v end,
                },
                enemyPanelAllyTargets = {
                    type = "toggle", name = "Use Teammates' Targets", order = 2.2,
                    desc = "Enemies your teammates are targeting count as seen, even far from you. If the game doesn't share their health, the bar shows the last known health instead.",
                    disabled = function() return not addonNamespace.IncDB.enemyPanel and not (addonNamespace.EnemyPanel and addonNamespace.EnemyPanel.IsTesting()) end,
                    get = function() return addonNamespace.IncDB.enemyPanelAllyTargets ~= false end,
                    set = function(_, v) addonNamespace.IncDB.enemyPanelAllyTargets = v end,
                },
                enemyPanelHealthColor = {
                    type = "select", name = "Health Bar Color", order = 2.3,
                    desc = "Class Color colors each bar by the enemy's class. Health Color goes from green at full health to yellow at half and red when they're low.",
                    values = { class = "Class Color", health = "Health Color" },
                    sorting = { "class", "health" },
                    disabled = function() return not addonNamespace.IncDB.enemyPanel and not (addonNamespace.EnemyPanel and addonNamespace.EnemyPanel.IsTesting()) end,
                    get = function() return addonNamespace.IncDB.enemyPanelHealthColor or "class" end,
                    set = function(_, v)
                        addonNamespace.IncDB.enemyPanelHealthColor = v
                        if addonNamespace.EnemyPanel then addonNamespace.EnemyPanel.Refresh() end
                    end,
                },
                enemyPlateMarks = {
                    type = "toggle", name = "Mark Enemy Healer Nameplates", order = 2.45, width = "full",
                    desc = "Puts a healer icon over enemy healers' nameplates in battlegrounds: red for known healers, gold for likely ones. Uses the healers the panel already knows, so it works even with the panel turned off. Enemy nameplates must be turned on.",
                    get = function() return addonNamespace.IncDB.enemyPlateMarks ~= false end,
                    set = function(_, v)
                        addonNamespace.IncDB.enemyPlateMarks = v
                        if addonNamespace.EnemyPanel then addonNamespace.EnemyPanel.RefreshPlateMarks() end
                    end,
                },
                enemyPanelGuessHealers = {
                    type = "toggle", name = "Spot Likely Healers", order = 2.4, width = "full",
                    desc = "Specs are hidden during a match, so the panel watches the scoreboard instead. Anyone healing far more than they damage gets a gold healer icon and moves up with the healers once combat ends. Needs the game to share scoreboard healing during the match.",
                    disabled = function() return not addonNamespace.IncDB.enemyPanel and not (addonNamespace.EnemyPanel and addonNamespace.EnemyPanel.IsTesting()) end,
                    get = function() return addonNamespace.IncDB.enemyPanelGuessHealers ~= false end,
                    set = function(_, v)
                        addonNamespace.IncDB.enemyPanelGuessHealers = v
                        if addonNamespace.EnemyPanel then
                            addonNamespace.EnemyPanel.GuessHealers()
                            addonNamespace.EnemyPanel.Apply()
                        end
                    end,
                },
                enemyPanelSpec = {
                    type = "toggle", name = "Show Specs", order = 3,
                    disabled = function() return not addonNamespace.IncDB.enemyPanel and not (addonNamespace.EnemyPanel and addonNamespace.EnemyPanel.IsTesting()) end,
                    get = function() return addonNamespace.IncDB.enemyPanelSpec ~= false end,
                    set = function(_, v) addonNamespace.IncDB.enemyPanelSpec = v end,
                },
                enemyPanelPremade = {
                    type = "toggle", name = "Premade Warning", order = 3.5,
                    desc = "Shows Premade? on the panel when five or more enemies come from the same realm, so they may be queued together. Hover the panel to see the realm. Retail only, since WoW Forever realms don't mix.",
                    hidden = function() return addonNamespace.S.IS_FOREVER end,
                    disabled = function() return not addonNamespace.IncDB.enemyPanel and not (addonNamespace.EnemyPanel and addonNamespace.EnemyPanel.IsTesting()) end,
                    get = function() return addonNamespace.IncDB.enemyPanelPremade ~= false end,
                    set = function(_, v) addonNamespace.IncDB.enemyPanelPremade = v end,
                },
                enemyPanelLocked = {
                    type = "toggle", name = "Lock Position", order = 4,
                    disabled = function() return not addonNamespace.IncDB.enemyPanel and not (addonNamespace.EnemyPanel and addonNamespace.EnemyPanel.IsTesting()) end,
                    get = function() return addonNamespace.IncDB.enemyPanelLocked end,
                    set = function(_, v) addonNamespace.IncDB.enemyPanelLocked = v end,
                },
                callsHeader = { type = "header", name = "Calling Enemies", order = 4.5 },
                callsInfo = {
                    type = "description", order = 4.6, fontSize = "medium",
                    name = "Shift click a name to call them out as a healer, and Ctrl click to call them as a kill target. Alt click marks or unmarks a healer quietly, with no chat message. Both go to instance chat and work in combat. %s in a message becomes the enemy's name.\n\nThe panel can't tell healers apart during a match, because specs are secret. You can see the spec on screen, so a Shift click tells the panel that player is a healer.",
                },
                enemyHealerMsg = {
                    type = "input", name = "Shift Click Message", order = 4.7, width = "full",
                    get = function() return addonNamespace.IncDB.enemyHealerMsg end,
                    set = function(_, v)
                        addonNamespace.IncDB.enemyHealerMsg = v
                        if addonNamespace.EnemyPanel then addonNamespace.EnemyPanel.Apply() end
                    end,
                },
                enemyKillMsg = {
                    type = "input", name = "Ctrl Click Message", order = 4.8, width = "full",
                    get = function() return addonNamespace.IncDB.enemyKillMsg end,
                    set = function(_, v)
                        addonNamespace.IncDB.enemyKillMsg = v
                        if addonNamespace.EnemyPanel then addonNamespace.EnemyPanel.Apply() end
                    end,
                },
                enemyPanelTagHealer = {
                    type = "toggle", name = "Shift Click Tags Them as a Healer", order = 4.9, width = "full",
                    desc = "After you call someone out as a healer, they get the healer icon and are remembered as a healer for future matches. They move to the top of the list once combat ends.",
                    get = function() return addonNamespace.IncDB.enemyPanelTagHealer ~= false end,
                    set = function(_, v) addonNamespace.IncDB.enemyPanelTagHealer = v end,
                },
                enemyPanelRows = {
                    type = "range", name = "Most Players Shown", order = 5,
                    desc = "In epic battlegrounds the list stops at this many players, with healers kept on top.",
                    min = 5, max = 40, step = 1,
                    disabled = function() return not addonNamespace.IncDB.enemyPanel and not (addonNamespace.EnemyPanel and addonNamespace.EnemyPanel.IsTesting()) end,
                    get = function() return addonNamespace.IncDB.enemyPanelRows or 15 end,
                    set = function(_, v)
                        addonNamespace.IncDB.enemyPanelRows = v
                        if addonNamespace.EnemyPanel then addonNamespace.EnemyPanel.Apply() end
                    end,
                },
                enemyPanelScale = {
                    type = "range", name = "Scale", order = 6,
                    min = 0.6, max = 1.6, step = 0.05, isPercent = true,
                    disabled = function() return not addonNamespace.IncDB.enemyPanel and not (addonNamespace.EnemyPanel and addonNamespace.EnemyPanel.IsTesting()) end,
                    get = function() return addonNamespace.IncDB.enemyPanelScale or 1 end,
                    set = function(_, v)
                        addonNamespace.IncDB.enemyPanelScale = v
                        if addonNamespace.EnemyPanel then addonNamespace.EnemyPanel.Apply() end
                    end,
                },
            },
        },
        summarySettings = {
            type = "group", name = "PvP Stats", order = 2.4,
            args = {
                statsInfo = {
                    type = "description", order = 0.1, fontSize = "medium",
                    name = "Your battleground stats in one window: an Overview with your win rate, recent form and win rate on every map, This Match with the full scoreboard for every player (live while you play), your Match History and your Records.\n\nOpen it with the PvP Stats button on the main window, the minimap button, /incstats or its own keybind under Key Bindings, AddOns, Incoming-BG.\n",
                },
                openStats = {
                    type = "execute", order = 0.2,
                    name = function() return Stats.frame:IsShown() and "Close PvP Stats" or "Open PvP Stats" end,
                    desc = "Opens or closes the PvP Stats window.",
                    func = function() IncomingBG_ToggleStats() end,
                },
                statsHeader = { type = "header", name = "PvP Stats Window", order = 0.3 },
                statsStartPage = {
                    type = "select", name = "Open To", order = 0.4,
                    desc = "The page the window opens on. Inside a battleground it always opens on the live match.",
                    values = { overview = "Overview", match = "This Match" },
                    sorting = { "overview", "match" },
                    get = function() return addonNamespace.IncDB.statsStartPage or "overview" end,
                    set = function(_, v) addonNamespace.IncDB.statsStartPage = v end,
                },
                statsLiveRefresh = {
                    type = "range", name = "Live Scoreboard Refresh", order = 0.5,
                    desc = "How often This Match updates during a battleground, in seconds.",
                    min = 2, max = 10, step = 1,
                    get = function() return addonNamespace.IncDB.statsLiveRefresh or 3 end,
                    set = function(_, v) addonNamespace.IncDB.statsLiveRefresh = v end,
                },
                statsKeepMatches = {
                    type = "range", name = "Full Scoreboards to Keep", order = 0.6,
                    desc = "How many matches keep their full scoreboard, per character. More uses more space in your saved settings. Your match history list keeps its last 200 either way.",
                    min = 10, max = 100, step = 5,
                    get = function() return addonNamespace.IncDB.statsKeepMatches or 50 end,
                    set = function(_, v)
                        addonNamespace.IncDB.statsKeepMatches = v
                        if Stats.TrimMatches then Stats.TrimMatches() end
                    end,
                },
                resetHeader = { type = "header", name = "Reset Match History", order = 0.65 },
                resetChar = {
                    type = "select", name = "Clear History For", order = 0.7,
                    desc = "Only picks whose match history the Reset History button clears. To look at another character's stats, click their name in the PvP Stats window's sidebar.",
                    values = function()
                        local out = {}
                        for key in pairs(addonNamespace.DB and addonNamespace.DB.global.characters or {}) do
                            out[key] = key:match("^[^%-]+") or key
                        end
                        return out
                    end,
                    -- Saved like every other setting on this page
                    get = function()
                        local pick = addonNamespace.IncDB.statsResetPick
                        local chars = addonNamespace.DB and addonNamespace.DB.global.characters or {}
                        if pick and rawget(chars, pick) then return pick end
                        return S.GetCharacterKey()
                    end,
                    set = function(_, v) addonNamespace.IncDB.statsResetPick = v end,
                },
                resetHistory = {
                    type = "execute", name = "Reset History", order = 0.8,
                    desc = "Clears the match history and saved scoreboards for the character picked. Their other stats and your other characters aren't touched. You'll be asked to confirm.",
                    func = function()
                        local pick = addonNamespace.IncDB.statsResetPick
                        local chars = addonNamespace.DB and addonNamespace.DB.global.characters or {}
                        Stats.ResetHistory((pick and rawget(chars, pick)) and pick or S.GetCharacterKey())
                    end,
                },
                summaryHeader = { type = "header", name = "Match Summary", order = 0.9 },
                matchSummary = {
                    type = "toggle", name = "Show Match Summary", order = 1, width = "full",
                    desc = "After you leave a match and the loading screen finishes, a summary pops up with your result, match length, honor earned, your record on that map, your streak and your session record. Your own scoreboard numbers are included when the game allows it. Type /incsummary to see the last one again.",
                    get = function() return addonNamespace.IncDB.matchSummary end,
                    set = function(_, v) addonNamespace.IncDB.matchSummary = v end,
                },
                summaryBG = {
                    type = "toggle", name = "After Battlegrounds", order = 2,
                    disabled = function() return not addonNamespace.IncDB.matchSummary end,
                    get = function() return addonNamespace.IncDB.summaryBG end,
                    set = function(_, v) addonNamespace.IncDB.summaryBG = v end,
                },
                summaryAutoClose = {
                    type = "select", name = "Auto Close", order = 4,
                    desc = "How long the summary stays up. Hovering over it pauses the countdown.",
                    values = { [15] = "15 seconds", [30] = "30 seconds", [60] = "60 seconds", [0] = "Never" },
                    sorting = { 15, 30, 60, 0 },
                    disabled = function() return not addonNamespace.IncDB.matchSummary end,
                    get = function() return addonNamespace.IncDB.summaryAutoClose end,
                    set = function(_, v) addonNamespace.IncDB.summaryAutoClose = v end,
                },
                summaryTest = {
                    type = "execute", name = "Show Last Summary", order = 5,
                    desc = "Shows the summary from your last match again.",
                    func = function() Stats.ShowLastSummary() end,
                },
            },
        },
        mapSettings = {
            type = "group", name = "Battleground Map", order = 3,
            args = {
                mapInfo = {
                    type = "description", order = 0, fontSize = "medium",
                    name = "A small window with the real battleground map. Your team shows as dots in class color, you in gold with an arrow, healers with a green ring. Hover a dot to see who it is, hover a base to see its name and capture timer. Each base shows its name. Bases held by the Alliance get a blue ring, Horde bases a red ring, and the ring pulses while a base is being taken.\n\nFlags show where they are. Once a flag leaves its base it is labeled FC in green (your carrier) or EFC in red (the enemy carrier).\n\nTeam calls light up the base on the map: calls made with Incoming-BG by you or teammates, and calls typed in battleground chat like 3 lh, inc bs or mt clear. Use the buttons under the map to mark enemies. Turn on Mark and click the map to drop a red X, teammates with Incoming-BG see it too. Turn on Remove and click an X to take it off, or press Clear All. Markers fade after 15 seconds and show a countdown. Removing your own marker removes it for your team too.\n\nType /incmap to open or close it anywhere, or press Preview Map to see a pretend match.",
                },
                mapEnabled = {
                    type = "toggle", name = "Show Map in Battlegrounds", order = 1, width = "full",
                    get = function() return addonNamespace.IncDB.bgMap.enabled end,
                    set = function(_, v) addonNamespace.IncDB.bgMap.enabled = v BGMap.Update() end,
                },
                mapLocked = {
                    type = "toggle", name = "Lock Map Window", order = 2,
                    get = function() return addonNamespace.IncDB.bgMap.locked end,
                    set = function(_, v) addonNamespace.IncDB.bgMap.locked = v end,
                },
                mapBases = {
                    type = "toggle", name = "Show Bases", order = 3,
                    desc = "Shows base icons in their current colors, with a countdown under any base being captured.",
                    get = function() return addonNamespace.IncDB.bgMap.showBases end,
                    set = function(_, v) addonNamespace.IncDB.bgMap.showBases = v BGMap.Update() end,
                },
                mapWinTimer = {
                    type = "toggle", name = "Show Win Timer", order = 3.4,
                    desc = "Shows the win prediction (for example Horde wins in ~4:32) above the map, the same one the main window shows.",
                    get = function() return addonNamespace.IncDB.bgMap.showWinTimer end,
                    set = function(_, v) addonNamespace.IncDB.bgMap.showWinTimer = v BGMap.Update() end,
                },
                mapBaseNames = {
                    type = "toggle", name = "Show Base Names", order = 3.5,
                    desc = "Writes each base's name under its icon on the map.",
                    get = function() return addonNamespace.IncDB.bgMap.showBaseNames end,
                    set = function(_, v) addonNamespace.IncDB.bgMap.showBaseNames = v BGMap.Update() end,
                },
                mapHealers = {
                    type = "toggle", name = "Ring Healers", order = 4,
                    desc = "Puts a green ring around friendly healers on the map.",
                    get = function() return addonNamespace.IncDB.bgMap.showHealers end,
                    set = function(_, v) addonNamespace.IncDB.bgMap.showHealers = v end,
                },
                mapObjectives = {
                    type = "toggle", name = "Show Carts and Objectives", order = 4.06,
                    desc = "Shows moving objectives on the map, like the mine carts in Silvershard Mines and Deephaul Ravine and the siege vehicles in Isle of Conquest, using the game's own icons. Who controls them shows in the icon, and with a blue or red ring when the game says which team.",
                    get = function() return addonNamespace.IncDB.bgMap.showObjectives end,
                    set = function(_, v) addonNamespace.IncDB.bgMap.showObjectives = v end,
                },
                mapFlags = {
                    type = "toggle", name = "Show Flags", order = 4.05,
                    desc = "Shows the battleground flags on the map. A flag that leaves its base is being carried (or was dropped): green FC is your team carrying the enemy flag, red EFC is the enemy carrying yours. A single objective like the Eye of the Storm flag or the Deephaul Ravine crystal shows OURS in green or ENEMY in red for whoever has it, or TAKEN in gold when the game does not say which team.",
                    get = function() return addonNamespace.IncDB.bgMap.showFlags end,
                    set = function(_, v) addonNamespace.IncDB.bgMap.showFlags = v end,
                },
                mapCalls = {
                    type = "toggle", name = "Show Team Calls", order = 4.1,
                    desc = "Lights up bases on the map when your team calls them, and shows enemy markers.",
                    get = function() return addonNamespace.IncDB.bgMap.showCalls end,
                    set = function(_, v)
                        addonNamespace.IncDB.bgMap.showCalls = v
                        if not v then BGMap.ClearCalls() end
                    end,
                },
                mapClickMarks = {
                    type = "toggle", name = "Show Marker Buttons", order = 4.2,
                    desc = "Shows the Mark, Remove and Clear All buttons under the map for marking where enemies are. Teammates with Incoming-BG see your markers on their map.",
                    get = function() return addonNamespace.IncDB.bgMap.clickMarks end,
                    set = function(_, v) addonNamespace.IncDB.bgMap.clickMarks = v BGMap.Update() end,
                },
                mapWidth = {
                    type = "range", name = "Map Size", order = 5, min = 200, max = 600, step = 10,
                    get = function() return addonNamespace.IncDB.bgMap.width end,
                    set = function(_, v) addonNamespace.IncDB.bgMap.width = v BGMap.Resize() end,
                },
                mapAlpha = {
                    type = "range", name = "Map Opacity", order = 6, min = 0.3, max = 1, step = 0.05, isPercent = true,
                    get = function() return addonNamespace.IncDB.bgMap.alpha end,
                    set = function(_, v) addonNamespace.IncDB.bgMap.alpha = v BGMap.ApplyLook() end,
                },
                mapPreviewScene = {
                    type = "select", name = "Preview Battleground", order = 6.4,
                    desc = "Arathi Basin shows bases changing hands with capture countdowns and calls lighting up bases. Warsong Gulch shows flag carriers with held timers, a capture with the respawn countdown, and a dropped flag. Silvershard Mines shows carts rolling along their tracks.",
                    values = function()
                        local v = {}
                        for _, sc in ipairs(BGMap.PreviewScenes()) do v[sc.key] = sc.name end
                        return v
                    end,
                    sorting = function()
                        local order = {}
                        for _, sc in ipairs(BGMap.PreviewScenes()) do order[#order + 1] = sc.key end
                        return order
                    end,
                    get = function()
                        -- A choice saved on the other game falls back to Arathi Basin
                        local want = addonNamespace.IncDB.bgMap.previewScene
                        for _, sc in ipairs(BGMap.PreviewScenes()) do if sc.key == want then return want end end
                        return "ab"
                    end,
                    set = function(_, v)
                        addonNamespace.IncDB.bgMap.previewScene = v
                        -- Switch straight away when a preview is already open
                        if BGMap.IsPreview() and BGMap.PreviewScene() ~= v then BGMap.Preview(true, v) end
                    end,
                },
                mapPreview = {
                    type = "execute", order = 6.5,
                    name = function() return BGMap.IsPreview() and "End Preview" or "Preview Map" end,
                    desc = "Opens the map on the chosen battleground with a pretend match: your team moving around with healer rings, an enemy marker, the win prediction, and the bases, flags or carts of that map. Nothing is sent. You can also type /incmap preview, /incmap preview flags or /incmap preview carts.",
                    func = function() BGMap.Preview() end,
                },
                mapReset = {
                    type = "execute", name = "Reset Map Position", order = 7,
                    func = function() BGMap.ResetPosition() end,
                },
            },
        },
        fontSettings = {
            type = "group", name = "Font Settings", order = 4,
            args = {
                font = {
                    type = "select", name = "Font", order = 1,
                    dialogControl = "LSM30_Font",
                    values = function() return LSM:HashTable("font") end,
                    get = function() return addonNamespace.IncDB.font end,
                    set = function(_, v)
                        addonNamespace.IncDB.font = v
                        ApplyFontSettings()
                    end,
                },
                fontSize = {
                    type = "range", name = "Font Size", order = 2, min = 8, max = 24, step = 1,
                    get = function() return addonNamespace.IncDB.fontSize end,
                    set = function(_, v)
                        addonNamespace.IncDB.fontSize = v
                        ApplyFontSettings()
                    end,
                },
            },
        },
        helpSettings = {
            type = "group", name = "Help", order = 98,
            args = {
                reportInfo = {
                    type = "description", order = 1, fontSize = "medium",
                    name = "Something not working right? Press Get Problem Report. A window opens with everything needed to look into it: your versions, where you are, your main settings, what the Enemy Team panel, healer marks, bases and flags see right now, and the log from your last battleground.\n\nClick in the box, press Ctrl+A then Ctrl+C, and paste it into a comment on the Incoming-BG CurseForge page with a line about what went wrong.\n\nBest time to get it: right when the problem happens, or right after the match before you queue again. The battleground log starts fresh every match.\n",
                },
                getReport = {
                    type = "execute", name = "Get Problem Report", order = 2,
                    desc = "Opens the report in a box you can copy. Type /inc report to do the same.",
                    func = function() if addonNamespace.Report then addonNamespace.Report.Show() end end,
                },
                enemyLog = {
                    type = "execute", name = "Last Battleground Log", order = 3,
                    desc = "Only the Enemy Team log from your last battleground. It's already part of the problem report. Type /incenemy log to do the same.",
                    func = function()
                        if addonNamespace.EnemyPanel and addonNamespace.EnemyPanel.ShowLog then addonNamespace.EnemyPanel.ShowLog() end
                    end,
                },
                updatesHeader = { type = "header", name = "Updates", order = 5 },
                updateNotice = {
                    type = "toggle", name = "Tell Me When an Update Is Out", order = 6, width = "full",
                    desc = "Other players running a newer Incoming-BG let your copy know, in battlegrounds, groups and your guild. You then get one popup for that version, never in combat or during a match.",
                    get = function() return addonNamespace.IncDB.updateNotice ~= false end,
                    set = function(_, v) addonNamespace.IncDB.updateNotice = v end,
                },
                gamepadCompat = {
                    type = "toggle", name = "Gamepad Compatibility", order = 7, width = "full",
                    desc = "Only does something while the game's gamepad interface is on. Turns off the tooltip that interface shows by itself for each new buff or debuff, because with add-ons it can cause a stream of errors. Your buffs still show as usual, and the game's own setting comes back when you leave the gamepad interface, log out or turn this off.",
                    get = function() return addonNamespace.IncDB.gamepadCompat ~= false end,
                    set = function(_, v)
                        addonNamespace.IncDB.gamepadCompat = v
                        addonNamespace.Gamepad.Apply()   -- waits for the end of combat if needed
                    end,
                },
                commands = {
                    type = "description", order = 10, fontSize = "medium",
                    name = "\n|cffffd100Chat commands|r\n/inc   show or hide the main window\n/inc config   open these settings\n/inc report   the problem report\n/inc setup   run the quick setup again\n/incmap   show or hide the battleground map\n/incenemy   show or hide the Enemy Team panel\n/incenemy test   a test enemy team\n/incstats   open or close PvP Stats\n/incnew   What's New\n",
                },
            },
        },
        resetSettings = {
            type = "group", name = "Reset", order = 100,
            args = {
                resetToDefaults = {
                    type = "execute", name = "Reset to Defaults",
                    desc = "Reset all Incoming-BG settings to their default values. Your saved PvP stats are kept.",
                    confirm = function() return "Are you sure you want to reset Incoming-BG settings to defaults? This cannot be undone." end,
                    func = ResetProfile,
                },
            },
        },
    },
}

-- The grid's message groups go at the bottom of the Tactical Grid page
for k, v in pairs(gridMessageArgs) do options.args.gridSettings.args[k] = v end

-- Every name, description, header and menu choice shown in the settings goes
-- through the translations. Font and texture names, and the chat messages,
-- stay as they are.
do
    local T = addonNamespace.T
    local function Wrap(f)
        return function(...)
            local r = f(...)
            if type(r) == "string" then return T(r) end
            return r
        end
    end
    local function TranslateValues(opt)
        if opt.dialogControl then return end
        local v = opt.values
        -- The chat message lists stay in English, like the messages themselves
        if type(v) == "table" then
            for _, list in pairs(buttonMessages) do
                if list == v then return end
            end
        end
        if type(v) == "table" then
            local out = {}
            for k, label in pairs(v) do out[k] = type(label) == "string" and T(label) or label end
            opt.values = out
        elseif type(v) == "function" then
            opt.values = function(...)
                local r = v(...)
                if type(r) ~= "table" then return r end
                local out = {}
                for k, label in pairs(r) do out[k] = type(label) == "string" and T(label) or label end
                return out
            end
        end
    end
    local function Walk(opt)
        if type(opt) ~= "table" then return end
        for _, field in ipairs({ "name", "desc", "confirmText" }) do
            local x = opt[field]
            if type(x) == "string" then opt[field] = T(x)
            elseif type(x) == "function" then opt[field] = Wrap(x) end
        end
        if type(opt.confirm) == "string" then opt.confirm = T(opt.confirm) end
        if opt.type == "select" or opt.type == "multiselect" then TranslateValues(opt) end
        if type(opt.args) == "table" then
            for _, child in pairs(opt.args) do Walk(child) end
        end
    end
    Walk(options)
end

AceConfig:RegisterOptionsTable(APP_NAME, options)

-- Lifecycle

local function OnProfileChanged()
    addonNamespace.SyncProfile()
    ApplyAllAppearance()
    ApplyMinimapVisibility()
    RebuildMacros()
    BGMap.Init()
    BGMap.Update()
    NotifyOptions()
end

-- Shared with the files that load after this one
addonNamespace.S.ApplyMinimapVisibility = ApplyMinimapVisibility
addonNamespace.S.OnProfileChanged = OnProfileChanged
addonNamespace.S.OpenSettings = OpenSettings
addonNamespace.S.ToggleMainWindow = ToggleMainWindow
addonNamespace.S.ldbObject = ldbObject
addonNamespace.S.options = options
