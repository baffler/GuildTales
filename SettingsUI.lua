-- The Settings tab.
local ADDON, ns = ...

local SettingsUI = {}
ns.SettingsUI = SettingsUI

local Skin = ns.Skin

local ROW_H = 34
local SCALE_MIN, SCALE_MAX, SCALE_STEP = 0.8, 2.0, 0.05

local view
local refreshers = {}

function SettingsUI.Refresh()
    if not view or not view:IsShown() then return end
    for i = 1, #refreshers do refreshers[i]() end
end

-- Called after any setting changes, so every part of the addon follows it.
local function Apply()
    ns.UI.ApplyScale()
    ns.Toast.ApplyScale()
    ns.Minimap.Update()
    ns.UI.Refresh()
    SettingsUI.Refresh()
end

local function Clamp(value)
    value = math.floor(value / SCALE_STEP + 0.5) * SCALE_STEP
    if value < SCALE_MIN then value = SCALE_MIN end
    if value > SCALE_MAX then value = SCALE_MAX end
    return value
end

-- Sets a size setting from anywhere (the /ft scale command uses this).
function SettingsUI.SetScale(key, value)
    ns.settings[key] = Clamp(value)
    Apply()
end

local function NewRow(index, title, hint)
    local row = CreateFrame("Frame", nil, view)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", view, "TOPLEFT", 0, -(index - 1) * (ROW_H + 6))
    row:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, -(index - 1) * (ROW_H + 6))
    local name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    name:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -2)
    name:SetText(title)
    local sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sub:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
    sub:SetText(hint)
    return row
end

-- A size setting: [-] 115% [+]
local function AddStepper(index, title, hint, key)
    local row = NewRow(index, title, hint)
    local plus = Skin.NewChip(row, "+", function() SettingsUI.SetScale(key, (ns.settings[key] or 1) + SCALE_STEP) end)
    plus:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    plus:SetWidth(28)
    local value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    value:SetPoint("RIGHT", plus, "LEFT", -8, 0)
    value:SetWidth(48)
    value:SetJustifyH("CENTER")
    local minus = Skin.NewChip(row, "-", function() SettingsUI.SetScale(key, (ns.settings[key] or 1) - SCALE_STEP) end)
    minus:SetPoint("RIGHT", value, "LEFT", -8, 0)
    minus:SetWidth(28)
    refreshers[#refreshers + 1] = function()
        value:SetText(math.floor((ns.settings[key] or 1) * 100 + 0.5) .. "%")
    end
end

-- An on/off (or two-way) setting shown as one chip.
local function AddToggle(index, title, hint, label, flip)
    local row = NewRow(index, title, hint)
    local chip = Skin.NewChip(row, label(), function()
        flip()
        Apply()
    end)
    chip:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    refreshers[#refreshers + 1] = function()
        chip:SetLabel(label())
    end
end

local function OnOff(key)
    return function() return ns.settings[key] and "On" or "Off" end, function() ns.settings[key] = not ns.settings[key] end
end

-- `parent` is the main window; the view fills it below `top`.
function SettingsUI.Build(parent, top, pad)
    view = CreateFrame("Frame", nil, parent)
    view:SetPoint("TOPLEFT", parent, "TOPLEFT", pad, top)
    view:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", pad, pad)
    view:SetWidth(520) -- a readable column, until this page is rebuilt for the wide window
    view:Hide()

    AddStepper(1, "Window size", "Scales this whole window", "scale")
    AddStepper(2, "Toast size", "Scales the popups for guildmates' tales", "toastScale")
    AddToggle(3, "Toasts", "Pop up guildmates' tales near the top of the screen", OnOff("toasts"))
    AddToggle(4, "Chat alerts", "Print guildmates' tales in the chat window", OnOff("chat"))
    AddToggle(5, "Minimap button", "Without it, open the window with /ft", OnOff("minimap"))
    AddToggle(6, "Loot in the feed", "The lowest item quality the Daily Catch shows",
        function() return (ns.settings.minLoot or 3) >= 4 and "Epic and better" or "Rare and better" end,
        function() ns.settings.minLoot = (ns.settings.minLoot or 3) >= 4 and 3 or 4 end)

    local version = view:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    version:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", 4, 0)
    version:SetText("Fish Tales " .. ns.VERSION)

    view:SetScript("OnShow", SettingsUI.Refresh)
    return view
end
