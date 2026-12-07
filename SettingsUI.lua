-- The Settings page (the cog in the window's header): a column of cards, each a
-- group of settings with the control on the right of its row.
local ADDON, ns = ...

local SettingsUI = {}
ns.SettingsUI = SettingsUI

local Skin = ns.Skin

local COLUMN_W = 600
local ROW_H = 42
local HEAD_H = 34 -- a card's heading
local SCALE_MIN, SCALE_MAX, SCALE_STEP = 0.8, 2.0, 0.05

local LOOT = {
    { key = 3, label = "Rare and better" },
    { key = 4, label = "Epic and better" },
}

local view
local refreshers = {}

function SettingsUI.Refresh()
    if not view or not view:IsVisible() then return end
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

local function Percent(value)
    return math.floor((value or 1) * 100 + 0.5)
end

-- Sets a size setting from anywhere (the /ft scale command uses this).
function SettingsUI.SetScale(key, value)
    ns.settings[key] = Clamp(value)
    Apply()
end

---------------------------------------------------------------------------
-- Pieces
---------------------------------------------------------------------------

-- A card with a gold heading and room for `rows` settings, placed under `above`
-- (another card, or nil for the first).
local function NewGroup(above, heading, rows)
    local card = Skin.Card(view)
    if above then
        card:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -10)
    else
        card:SetPoint("TOPLEFT", view.tabs, "BOTTOMLEFT", 0, -8)
    end
    card:SetSize(COLUMN_W, HEAD_H + rows * ROW_H + 6)
    local title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -12)
    title:SetText(heading)
    card.rows = 0
    return card
end

-- The next row in a card: the setting's name with a line of explanation under it.
-- The caller puts the control at the row's right.
local function NewRow(card, title, hint)
    local row = CreateFrame("Frame", nil, card)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -(HEAD_H + card.rows * ROW_H))
    row:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -(HEAD_H + card.rows * ROW_H))
    card.rows = card.rows + 1
    if card.rows > 1 then
        local rule = row:CreateTexture(nil, "ARTWORK")
        rule:SetHeight(1)
        rule:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
        rule:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)
        rule:SetColorTexture(1, 1, 1, 0.06)
    end
    local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    name:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -7)
    name:SetText(title)
    local sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sub:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
    sub:SetText(hint)
    return row
end

-- A size setting: a slider from 80% to 200% with the figure beside it. The size
-- changes when the thumb is let go, so the window doesn't move under the mouse.
local function AddSize(card, title, hint, key)
    local row = NewRow(card, title, hint)
    local value = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    value:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    value:SetWidth(44)
    value:SetJustifyH("RIGHT")

    local slider = Skin.Slider(row, 210, Percent(SCALE_MIN), Percent(SCALE_MAX), Percent(SCALE_STEP), function(percent, dragging)
        value:SetText(percent .. "%")
        if dragging or percent == Percent(ns.settings[key]) then return end
        SettingsUI.SetScale(key, percent / 100)
    end)
    if slider then
        slider:SetPoint("RIGHT", value, "LEFT", -8, 0)
    else
        -- No slider on this client: [-] 115% [+]
        local plus = Skin.NewChip(row, "+", function() SettingsUI.SetScale(key, (ns.settings[key] or 1) + SCALE_STEP) end)
        plus:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        plus:SetWidth(28)
        value:ClearAllPoints()
        value:SetPoint("RIGHT", plus, "LEFT", -8, 0)
        value:SetJustifyH("CENTER")
        local minus = Skin.NewChip(row, "-", function() SettingsUI.SetScale(key, (ns.settings[key] or 1) - SCALE_STEP) end)
        minus:SetPoint("RIGHT", value, "LEFT", -8, 0)
        minus:SetWidth(28)
    end
    refreshers[#refreshers + 1] = function()
        local percent = Percent(ns.settings[key])
        value:SetText(percent .. "%")
        if slider then slider:Put(percent) end
    end
end

-- An on/off setting: a checkbox.
local function AddToggle(card, title, hint, key)
    local row = NewRow(card, title, hint)
    local box = Skin.Check(row, function(checked)
        ns.settings[key] = checked
        Apply()
    end)
    box:SetPoint("RIGHT", row, "RIGHT", 2, 0)
    refreshers[#refreshers + 1] = function()
        box:SetChecked(ns.settings[key] and true or false)
    end
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------

-- `parent` is the window's content area; the page fills it.
function SettingsUI.Build(parent)
    view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints(parent)
    view:Hide()

    local tabs = Skin.PageTabs(view)
    tabs:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
    tabs:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
    tabs:SetTabs({ { key = "general", label = "General" } })
    view.tabs = tabs

    local version = view:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    version:SetPoint("RIGHT", tabs, "RIGHT", -2, 0)
    version:SetText("Fish Tales " .. ns.VERSION .. "  -  /ft help lists every command")

    local sizes = NewGroup(nil, "Size", 2)
    AddSize(sizes, "Window", "Scales the whole Fish Tales window", "scale")
    AddSize(sizes, "Toasts", "Scales the popups for guildmates' tales", "toastScale")

    local alerts = NewGroup(sizes, "Alerts", 3)
    AddToggle(alerts, "Toasts", "Pop up guildmates' tales near the top of the screen", "toasts")
    AddToggle(alerts, "Chat alerts", "Print guildmates' tales in the chat window", "chat")
    AddToggle(alerts, "Minimap button", "Without it, open the window with /ft", "minimap")

    local feed = NewGroup(alerts, "Daily Catch", 1)
    local row = NewRow(feed, "Loot in the feed", "The lowest item quality the Daily Catch shows")
    local loot = Skin.Segmented(row, LOOT, function(quality)
        ns.settings.minLoot = quality
        Apply()
    end)
    loot:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    refreshers[#refreshers + 1] = function()
        loot:Select((ns.settings.minLoot or 3) >= 4 and 4 or 3)
    end

    view:SetScript("OnShow", SettingsUI.Refresh)
    return view
end
