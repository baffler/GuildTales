-- The Settings page (the cog in the window's header). Its tabs are General, Alerts and
-- Guild (what the guild set for everyone, shown but not changed here);
-- each is a column of cards, a card being a group of settings with the control on the
-- right of its row.
local ADDON, ns = ...

local SettingsUI = {}
ns.SettingsUI = SettingsUI

local Skin = ns.Skin

local COLUMN_W = 600
local ROW_H = 40
local HEAD_H = 34 -- a card's heading
local SCALE_MIN, SCALE_MAX, SCALE_STEP = 0.8, 2.0, 0.05

local LOOT = {
    { key = 3, label = "Rare and better" },
    { key = 4, label = "Epic and better" },
}

local TIME_FORMATS = {
    { key = 12, label = "12-hour (3:45 PM)" },
    { key = 24, label = "24-hour (15:45)" },
}

local PAGES = {
    { key = "general", label = "General" },
    { key = "alerts", label = "Alerts" },
    { key = "guild", label = "Guild" },
}

local LEVELS = {
    { key = 1, label = "Every level" },
    { key = 5, label = "Every 5" },
    { key = 10, label = "Every 10" },
    { key = 0, label = "Off" },
}

local NEAR = {
    { key = 3, label = "3 levels" },
    { key = 5, label = "5 levels" },
    { key = 10, label = "10 levels" },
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

-- Sets a size setting from anywhere (the /gt scale command uses this).
function SettingsUI.SetScale(key, value)
    ns.settings[key] = Clamp(value)
    Apply()
end

---------------------------------------------------------------------------
-- Pieces
---------------------------------------------------------------------------

-- One of the page's sub-pages (the tabs along its top): a frame the groups sit in.
local function NewPage(key)
    local page = CreateFrame("Frame", nil, view)
    page:SetPoint("TOPLEFT", view.tabs, "BOTTOMLEFT", 0, -8)
    page:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
    page:Hide()
    view.pages[key] = page
    return page
end

-- A card with a gold heading and room for `rows` settings, on `page`, placed under
-- `above` (another card, or nil for the first).
local function NewGroup(page, above, heading, rows)
    local card = Skin.Card(page)
    if above then
        card:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -10)
    else
        card:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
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

-- One of the guild's names, read from the guild info (Members.lua's `getter`), on the
-- right of its row: gold when the guild chose it, grey with "(default)" when it didn't.
local function AddGuildName(card, title, hint, getter)
    local row = NewRow(card, title, hint)
    local value = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    value:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    value:SetJustifyH("RIGHT")
    refreshers[#refreshers + 1] = function()
        local name, chosen = ns.Members[getter]()
        value:SetText(chosen and name or ("|cffa0a0a0" .. name .. "  (default)|r"))
    end
end

-- The key that opens the window: the same binding as the game's Key Bindings has under
-- AddOns. Click, then press a key (with Shift, Ctrl or Alt if wanted); Escape cancels.
-- Right-click clears it. Nothing is set until someone picks a key.
local MODIFIERS = {
    LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
    LMETA = true, RMETA = true, UNKNOWN = true,
}

local function KeyText(key)
    if not key then return nil end
    return (GetBindingText and GetBindingText(key)) or key
end

-- The key set now, or nil.
function SettingsUI.BoundKey()
    return GetBindingKey and GetBindingKey(ns.BINDING) or nil
end

-- Binds `key` (nil clears) to open the window, in place of any key it had, and keeps it
-- for every character the way the game's Key Bindings would. Returns false in combat,
-- when the game won't change keys, and what the key did before, if anything.
function SettingsUI.SetKey(key)
    if InCombatLockdown and InCombatLockdown() then
        ns.Print("keys can't be changed in combat. Try again after the fight.")
        return false
    end
    local old = { GetBindingKey(ns.BINDING) }
    for _, k in ipairs(old) do SetBinding(k, nil) end
    local was
    if key then
        was = GetBindingAction(key)
        if was == "" or was == ns.BINDING then was = nil end
        SetBinding(key, ns.BINDING)
    end
    SaveBindings(GetCurrentBindingSet and GetCurrentBindingSet() or 1)
    return true, was
end

local function AddKey(card, title, hint)
    local row = NewRow(card, title, hint)
    local listening = false
    local button
    local function Show()
        local label = listening and "Press a key..." or (KeyText(SettingsUI.BoundKey()) or "Not set")
        if button.SetLabel then button:SetLabel(label) else button:SetText(label) end
        button:SetWidth(190)
    end
    local function Stop()
        listening = false
        button:EnableKeyboard(false)
        Show()
    end
    button = Skin.Button(row, "Not set", 190, 22, function(_, mouse)
        Skin.Sound()
        if mouse == "RightButton" then
            Stop()
            if SettingsUI.BoundKey() and SettingsUI.SetKey(nil) then ns.Print("the key to open Guild Tales is cleared.") end
            Show()
            return
        end
        if listening then Stop() return end
        if InCombatLockdown and InCombatLockdown() then
            ns.Print("keys can't be changed in combat. Try again after the fight.")
            return
        end
        listening = true
        button:EnableKeyboard(true)
        -- The key pressed is for this button, not for the game.
        if button.SetPropagateKeyboardInput then pcall(button.SetPropagateKeyboardInput, button, false) end
        Show()
    end)
    button:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    if button.RegisterForClicks then button:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    button:EnableKeyboard(false)
    button:SetScript("OnKeyDown", function(_, key)
        if not listening or MODIFIERS[key] then return end
        if key == "ESCAPE" then Stop() return end
        local combo = (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
            .. (IsShiftKeyDown() and "SHIFT-" or "") .. key
        Stop()
        local ok, was = SettingsUI.SetKey(combo)
        if ok then
            local text = KeyText(combo)
            if was then
                local name = _G["BINDING_NAME_" .. was] or was
                ns.Print(text .. " opens Guild Tales now. It no longer does: " .. name .. ".")
            else
                ns.Print(text .. " opens Guild Tales now.")
            end
        end
        Show()
    end)
    button:SetScript("OnHide", function() if listening then Stop() end end)
    -- A fight starting while it waits for a key gives the keyboard back to the game.
    ns.On("PLAYER_REGEN_DISABLED", function() if listening then Stop() end end)
    Skin.Tip(button, title, function()
        if listening then return "Press the key, with Shift, Ctrl or Alt if you like. Escape cancels." end
        return "Click, then press the key to use. Right-click to clear it.\n\nThe same key is in the game's own Key Bindings, under AddOns."
    end, "ANCHOR_TOP")
    refreshers[#refreshers + 1] = Show
    return button
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------

-- `parent` is the window's content area; the page fills it.
function SettingsUI.Build(parent)
    view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints(parent)
    view:Hide()

    view.pages = {}
    local function ShowPage(key)
        for name, page in pairs(view.pages) do page:SetShown(name == key) end
        view.tabs:Select(key)
    end
    local tabs = Skin.PageTabs(view, function(key)
        ShowPage(key)
        SettingsUI.Refresh()
    end)
    tabs:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
    tabs:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
    tabs:SetTabs(PAGES)
    view.tabs = tabs

    local version = view:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    version:SetPoint("RIGHT", tabs, "RIGHT", -2, 0)
    version:SetText("Guild Tales " .. ns.VERSION .. "  -  /gt help lists every command")

    -- General: how the window looks and what its pages show.
    local general = NewPage("general")
    local sizes = NewGroup(general, nil, "Size", 2)
    AddSize(sizes, "Window", "Scales the whole Guild Tales window", "scale")
    AddSize(sizes, "Toasts", "Scales the popups for guildmates' tales", "toastScale")

    local button = NewGroup(general, sizes, "Opening and tooltips", 3)
    AddToggle(button, "Minimap button", "Without it, open the window with /gt", "minimap")
    AddKey(button, "Keybind to open", "Opens and closes the window")
    AddToggle(button, "Item tooltips", "Say which guildmates can make an item, or already know a recipe", "craftTips")

    -- Alerts: what interrupts you, and how.
    local alertsPage = NewPage("alerts")
    local alerts = NewGroup(alertsPage, nil, "Tales", 3)
    AddToggle(alerts, "Toasts", "Pop up guildmates' tales near the top of the screen", "toasts")
    AddToggle(alerts, "Chat alerts", "Print guildmates' tales in the chat window", "chat")
    local levelRow = NewRow(alerts, "Level-up alerts", "Which level-ups pop up; the feed lists them all")
    local levels = Skin.Segmented(levelRow, LEVELS, function(step)
        ns.settings.levelAlerts = step
        Apply()
    end)
    levels:SetPoint("RIGHT", levelRow, "RIGHT", 0, 0)
    refreshers[#refreshers + 1] = function()
        local step = ns.settings.levelAlerts
        levels:Select((step == 0 or step == 5 or step == 10) and step or 1)
    end

    local login = NewGroup(alertsPage, alerts, "At login", 1)
    AddToggle(login, "While you were away", "Sum up who levelled, joined, left or changed rank since you last played", "awaySummary")

    -- One card for both, so the page fits the window.
    local feed = NewGroup(general, button, "Feed and roster", 4)
    local row = NewRow(feed, "Loot in the feed", "The lowest item quality the feed shows")
    local loot = Skin.Segmented(row, LOOT, function(quality)
        ns.settings.minLoot = quality
        Apply()
    end)
    loot:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    refreshers[#refreshers + 1] = function()
        loot:Select((ns.settings.minLoot or 3) >= 4 and 4 or 3)
    end

    local timeRow = NewRow(feed, "Feed time format", "Feed times always use your local time zone")
    local clock = Skin.Segmented(timeRow, TIME_FORMATS, function(hours)
        ns.settings.feedTimeFormat = hours
        Apply()
    end)
    clock:SetPoint("RIGHT", timeRow, "RIGHT", 0, 0)
    refreshers[#refreshers + 1] = function()
        clock:Select(ns.settings.feedTimeFormat == 24 and 24 or 12)
    end

    local roster = feed
    local nearRow = NewRow(roster, "Near my level", "How far either side of your level the roster's filter reaches")
    local near = Skin.Segmented(nearRow, NEAR, function(levels)
        ns.settings.nearLevels = levels
        Apply()
        ns.RosterUI.Refresh()
    end)
    near:SetPoint("RIGHT", nearRow, "RIGHT", 0, 0)
    refreshers[#refreshers + 1] = function()
        near:Select(ns.settings.nearLevels or 5)
    end

    -- Your main in this guild: each click picks the next of your characters, then
    -- "Not set" again. The choice goes out with your crew card (Crew.lua).
    local mainRow = NewRow(roster, "My main", "Lists your characters in this guild together, under the one you pick")
    local main = Skin.Button(mainRow, "Not set", 190, 22, function()
        Skin.Sound()
        local chars, current = ns.Crew.MyCharacters(), ns.Crew.MyMain()
        local nextName = chars[1] and chars[1].name or nil
        for i, c in ipairs(chars) do
            if c.name == current then nextName = chars[i + 1] and chars[i + 1].name or nil end
        end
        ns.Crew.SetMain(nextName)
        SettingsUI.Refresh()
        ns.RosterUI.Refresh()
    end)
    main:SetPoint("RIGHT", mainRow, "RIGHT", 0, 0)
    Skin.Tip(main, "My main", function()
        local names = {}
        for _, c in ipairs(ns.Crew.MyCharacters()) do names[#names + 1] = c.name end
        return "Click to pick the next of your characters. Picking one tells guildmates with Guild Tales which characters in this guild are yours.\n\n"
            .. (#names > 0 and ("Yours so far: " .. table.concat(names, ", ") .. ".") or "None of your characters is in a guild yet.")
            .. " A character joins the list the first time it logs in with this version, and guildmates see it grouped once the main has logged in after that."
    end, "ANCHOR_TOP")
    refreshers[#refreshers + 1] = function()
        local label = ns.Crew.MyMain() or (ns.GuildName() and "Not set" or "Not in a guild")
        if main.SetLabel then main:SetLabel(label) else main:SetText(label) end
        main:SetWidth(190)
    end

    -- Guild: what the guild has set for everyone, through lines in the guild info.
    -- Shown here, not set here: only ranks that may edit the guild info can change it.
    local guildPage = NewPage("guild")
    local names = NewGroup(guildPage, nil, "Names", 2)
    AddGuildName(names, "Feed", "The page of tales. Set with a line in the guild info:  GT feed: Your Name", "FeedName")
    AddGuildName(names, "Cheer", "The button on a guildmate's tale. Guild info line:  GT cheer: Your Cheer!", "CheerText")

    ShowPage("general")
    view:SetScript("OnShow", SettingsUI.Refresh)
    return view
end
-- The guild info may have renamed the feed or its cheer: the Guild tab follows.
ns.Members.OnChange(function() SettingsUI.Refresh() end)
-- A key set in the game's Key Bindings shows here too.
ns.On("UPDATE_BINDINGS", function() SettingsUI.Refresh() end)
