-- Shared look. Guild Tales' windows are put together from the game's own pieces (the
-- portrait frame, panel tabs, search box, red buttons), so they match whatever client
-- is running. A client that lacks a template gets a plain stand-in instead.
--
-- The first half is the widget kit every window is built from. The second half is the
-- plain look the kit falls back on: flat panels and text chips, which also make the
-- cards and the "Nice catch!" button.
local ADDON, ns = ...

local Skin = {}
ns.Skin = Skin

Skin.GOLD = { 1, 0.82, 0 }
Skin.WHITE = { 1, 1, 1 }
Skin.SOFT = { 0.8, 0.8, 0.8 }
Skin.DIM = { 0.6, 0.6, 0.6 }

-- Cards: the dark panels that lists and details sit in.
Skin.CARD_BG = { 0.03, 0.03, 0.05, 0.82 }
Skin.CARD_EDGE = { 0.62, 0.52, 0.36, 1 }

-- The earlier look's colours.
Skin.BG = { 0.04, 0.08, 0.11, 0.96 }
Skin.BORDER = { 0.72, 0.58, 0.34, 1 }
Skin.CHIP = { 0.10, 0.10, 0.12, 1 }
Skin.CHIP_BORDER = { 0.45, 0.40, 0.30, 1 }
Skin.CHIP_ON = { 0.26, 0.21, 0.08, 1 }

local WHITE = "Interface\\Buttons\\WHITE8x8"
local ROW_GLOW = "Interface\\QuestFrame\\UI-QuestTitleHighlight"
local BAR_W = 10 -- a list's scroll bar

local BACKDROP = {
    bgFile = WHITE,
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local known = {}
local function HasTemplate(template)
    if known[template] == nil then
        local getInfo = C_XMLUtil and C_XMLUtil.GetTemplateInfo
        if getInfo then
            local ok, info = pcall(getInfo, template)
            known[template] = (ok and info ~= nil) and true or false
        else
            known[template] = true -- can't ask: Make finds out by trying
        end
    end
    return known[template]
end

-- A frame from one of the game's templates, or nil on a client that lacks it.
function Skin.Make(kind, name, parent, template)
    if not HasTemplate(template) then return nil end
    local ok, frame = pcall(CreateFrame, kind, name, parent, template)
    return ok and frame or nil
end

-- A font string's width, with a guess for the moment before the game has measured it.
local function TextWidth(fontString, label)
    local width = fontString:GetStringWidth()
    if type(width) ~= "number" or width < 4 then width = #(label or "") * 6.5 end
    return width
end

function Skin.Sound(kind)
    if not (PlaySound and SOUNDKIT) then return end
    local id = kind == "tab" and SOUNDKIT.IG_CHARACTER_INFO_TAB or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON
    if id then pcall(PlaySound, id) end
end

-- A tooltip for any frame: a title, and optionally a line under it. `body` may be a
-- function, for text that changes.
function Skin.Tip(frame, title, body, anchor)
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, anchor or "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 1, 1)
        local text = type(body) == "function" and body() or body
        if text then GameTooltip:AddLine(text, 1, 0.82, 0, true) end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-- The soft gold glow the game puts under a hovered row.
function Skin.RowHighlight(row)
    local glow = row:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    glow:SetTexture(ROW_GLOW)
    glow:SetBlendMode("ADD")
    glow:SetAlpha(0.45)
    return glow
end

-- A thin gold rule. Anchor both ends; it is one pixel tall.
function Skin.Divider(parent)
    local rule = parent:CreateTexture(nil, "ARTWORK")
    rule:SetHeight(1)
    rule:SetColorTexture(1, 0.82, 0, 0.30)
    return rule
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

-- The guild's emblem in a window's round portrait, drawn by the game from the guild's
-- tabard as on the roster's guild card. The window's own icon stays underneath and
-- shows whenever there is no emblem: not in a guild, or a client that can't draw one.
local crests = {}
-- The emblem's size against the portrait's, centred: its picture is mostly margin. This
-- is a little larger than the guild window's own portrait (56 by 64 on a 62 portrait,
-- /gt probe tabard), which was tried and liked less. The game narrows the width to the
-- emblem's shape.
Skin.PORTRAIT_EMBLEM = 1.1

local function DrawCrest(crest)
    local drawn = false
    if SetLargeGuildTabardTextures and IsInGuild and IsInGuild() then
        crest.emblem:SetTexture(nil) -- so an emblem from before can't pass for a new one
        local ok = pcall(SetLargeGuildTabardTextures, "player", crest.emblem, crest.back, crest.rim)
        drawn = ok and crest.emblem:GetTexture() ~= nil
    end
    crest.back:SetShown(drawn)
    crest.emblem:SetShown(drawn)
    crest.portrait:SetShown(not drawn)
    crest.drawn = drawn
end

local function GuildPortrait(window)
    local portrait = (window.GetPortrait and window:GetPortrait())
        or (window.PortraitContainer and window.PortraitContainer.portrait) or window.portrait
    if not (portrait and portrait.GetParent) then return end
    local holder = portrait:GetParent() or window
    local layer, sublevel = "ARTWORK", 0
    if portrait.GetDrawLayer then layer, sublevel = portrait:GetDrawLayer() end
    sublevel = sublevel or 0
    local size = portrait:GetWidth()
    if type(size) ~= "number" or size < 20 or size > 120 then size = 60 end

    local crest = { portrait = portrait }
    -- The tabard's colour as a disk, the emblem on it, both just above the portrait. The
    -- disk is a little smaller than the portrait's texture, so its edge sits under the
    -- window's gold rim instead of past it.
    local inset = math.floor(size * 0.05 + 0.5)
    local function Inside(region)
        region:SetPoint("TOPLEFT", portrait, "TOPLEFT", inset, -inset)
        region:SetPoint("BOTTOMRIGHT", portrait, "BOTTOMRIGHT", -inset, inset)
    end
    crest.back = holder:CreateTexture(nil, layer, nil, math.min(sublevel + 1, 7))
    Inside(crest.back)
    crest.back:SetTexture("Interface\\Buttons\\WHITE8x8")
    -- The emblem's picture has a wide empty margin, so it is drawn larger than the disk
    -- (as the guild window does) and cut to the same circle. Without a mask it is kept
    -- inside the disk instead.
    crest.emblem = holder:CreateTexture(nil, layer, nil, math.min(sublevel + 2, 7))
    crest.emblem:SetPoint("CENTER", portrait, "CENTER", 0, 0)
    crest.rim = holder:CreateTexture(nil, layer) -- the game wants one; the window's rim shows instead
    crest.rim:Hide()
    if holder.CreateMaskTexture and crest.back.AddMaskTexture then
        local mask = holder:CreateMaskTexture()
        Inside(mask)
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        crest.back:AddMaskTexture(mask)
        crest.emblem:AddMaskTexture(mask)
        crest.emblem:SetSize(size * Skin.PORTRAIT_EMBLEM, size * Skin.PORTRAIT_EMBLEM)
    else
        crest.emblem:SetSize(size * 0.8, size * 0.8)
    end
    crests[#crests + 1] = crest
    window.crest = crest
    window:HookScript("OnShow", function() DrawCrest(crest) end)
    DrawCrest(crest)
end

-- Joining or leaving a guild, or the guild's details arriving after login.
function Skin.RedrawCrests()
    for _, crest in ipairs(crests) do DrawCrest(crest) end
end
ns.On("PLAYER_GUILD_UPDATE", Skin.RedrawCrests)

-- The game's portrait frame: metal rim, round portrait, title bar, close button.
-- Drag it by the title bar; window.onMoved() runs after each move. The portrait shows
-- the guild's emblem, or `icon` without one.
function Skin.Window(name, title, width, height, icon)
    local window = Skin.Make("Frame", name, UIParent, "PortraitFrameTemplate")
    if window then
        if window.SetTitle then window:SetTitle(title) end
        if window.SetPortraitToAsset then window:SetPortraitToAsset(icon) end
        GuildPortrait(window)
        window.close = window.CloseButton
    else
        window = Skin.NewPanel("Frame", name, UIParent)
        Skin.Tint(window, Skin.BG, Skin.BORDER)
        local text = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        text:SetPoint("TOP", window, "TOP", 0, -7)
        text:SetText(title)
        window.close = Skin.Make("Button", nil, window, "UIPanelCloseButton")
        if window.close then window.close:SetPoint("TOPRIGHT", window, "TOPRIGHT", -2, -2) end
    end
    window:SetSize(width, height)
    window:SetFrameStrata("MEDIUM")
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:SetMovable(true)
    if window.close then
        window.close:SetScript("OnClick", function() window:Hide() end)
    end

    local grip = CreateFrame("Frame", nil, window)
    grip:SetPoint("TOPLEFT", window, "TOPLEFT", 56, 0)
    grip:SetPoint("TOPRIGHT", window, "TOPRIGHT", -28, 0)
    grip:SetHeight(22)
    grip:EnableMouse(true)
    grip:RegisterForDrag("LeftButton")
    grip:SetScript("OnDragStart", function() window:StartMoving() end)
    grip:SetScript("OnDragStop", function()
        window:StopMovingOrSizing()
        if window.onMoved then window.onMoved(window) end
    end)

    if name then tinsert(UISpecialFrames, name) end -- Escape closes it
    window:Hide()
    return window
end

-- The dark stone that the collections journal sits on, for a window's content area.
function Skin.Ground(parent)
    local ground = Skin.Make("Frame", nil, parent, "CollectionsBackgroundTemplate")
    if ground then
        -- The two top corner ornaments would sit under a page's tabs.
        for _, key in ipairs({ "BGCornerTopLeft", "BGCornerTopRight" }) do
            if type(ground[key]) == "table" and ground[key].Hide then ground[key]:Hide() end
        end
    else
        ground = Skin.NewPanel("Frame", nil, parent)
        Skin.Tint(ground, { 0.07, 0.06, 0.05, 1 }, { 0.48, 0.39, 0.32, 1 })
    end
    ground:SetFrameLevel(parent:GetFrameLevel())
    return ground
end

-- A dark panel with a thin bronze rim. `kind` is the frame type ("Frame" if left out).
function Skin.Card(parent, kind)
    local card = Skin.NewPanel(kind or "Frame", nil, parent)
    Skin.Tint(card, Skin.CARD_BG, Skin.CARD_EDGE)
    return card
end

---------------------------------------------------------------------------
-- Tabs
---------------------------------------------------------------------------

-- The tabs hanging under a window, one per page. `tabs` is a list of { key =, label = }.
-- bar:Select(key) lights one; a key that isn't a tab leaves none lit.
function Skin.BottomTabs(window, tabs, onPick)
    local bar = { buttons = {} }
    local name = window:GetName()
    local previous
    for i, tab in ipairs(tabs) do
        local function Pick()
            Skin.Sound("tab")
            onPick(tab.key)
        end
        local button = Skin.Make("Button", name and (name .. "Tab" .. i) or nil, window, "PanelTabButtonTemplate")
        if button then
            button.native = true
            button:SetID(i)
            button:SetText(tab.label)
            if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, button, 0) end
            button:SetScript("OnClick", Pick)
        else
            button = Skin.NewChip(window, tab.label, Pick)
        end
        if previous then
            button:SetPoint("TOPLEFT", previous, "TOPRIGHT", 3, 0)
        else
            button:SetPoint("TOPLEFT", window, "BOTTOMLEFT", 12, 2)
        end
        button.key = tab.key
        bar.buttons[i] = button
        previous = button
    end

    -- Renames a tab (the feed's, which each guild names itself).
    function bar:SetLabel(key, label)
        for _, button in ipairs(self.buttons) do
            if button.key == key then
                if button.native then
                    button:SetText(label)
                    if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, button, 0) end
                else
                    button:SetLabel(label)
                end
            end
        end
    end

    function bar:Select(key)
        for _, button in ipairs(self.buttons) do
            local on = button.key == key
            if not button.native then
                button:SetOn(on)
            elseif on then
                if PanelTemplates_SelectTab then pcall(PanelTemplates_SelectTab, button) end
            else
                if PanelTemplates_DeselectTab then pcall(PanelTemplates_DeselectTab, button) end
            end
        end
    end
    return bar
end

local function NewPageTab(strip)
    local tab = CreateFrame("Button", nil, strip)
    local wash = tab:CreateTexture(nil, "BACKGROUND")
    wash:SetAllPoints()
    wash:SetColorTexture(1, 0.82, 0, 0.07)
    tab.wash = wash
    local line = tab:CreateTexture(nil, "ARTWORK")
    line:SetHeight(2)
    line:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 0)
    line:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
    line:SetColorTexture(1, 0.82, 0, 1)
    tab.line = line
    local text = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    text:SetPoint("CENTER", tab, "CENTER", 0, 1)
    tab.text = text
    tab:SetScript("OnEnter", function(self)
        if not self.on then self.text:SetTextColor(1, 1, 1) end
    end)
    tab:SetScript("OnLeave", function(self)
        if not self.on then self.text:SetTextColor(0.8, 0.8, 0.8) end
    end)
    tab:SetScript("OnClick", function(self)
        if self.on then return end
        Skin.Sound("tab")
        strip:Select(self.key)
        strip.onPick(self.key)
    end)
    return tab
end

-- The text tabs along the top of a page, for its sub-pages: the chosen one is gold
-- with a gold line under it. strip:SetTabs({ { key =, label = }, ... }) then
-- strip:Select(key). The strip is 26 tall; anchor its left and right.
function Skin.PageTabs(parent, onPick)
    local strip = CreateFrame("Frame", nil, parent)
    strip:SetHeight(26)
    strip.onPick = onPick or function() end
    strip.tabs = {}
    local rule = Skin.Divider(strip)
    rule:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", 0, 0)
    rule:SetPoint("BOTTOMRIGHT", strip, "BOTTOMRIGHT", 0, 0)

    function strip:Select(key)
        self.picked = key
        for _, tab in ipairs(self.tabs) do
            local on = tab.key == key
            tab.on = on
            tab.wash:SetShown(on)
            tab.line:SetShown(on)
            if on then
                tab.text:SetTextColor(1, 0.82, 0)
            else
                tab.text:SetTextColor(0.8, 0.8, 0.8)
            end
        end
    end

    function strip:SetTabs(list, picked)
        local previous
        for i, entry in ipairs(list) do
            local tab = self.tabs[i]
            if not tab then
                tab = NewPageTab(self)
                self.tabs[i] = tab
            end
            tab.key = entry.key
            tab.text:SetText(entry.label)
            tab:SetSize(TextWidth(tab.text, entry.label) + 22, 24)
            tab:ClearAllPoints()
            if previous then
                tab:SetPoint("BOTTOMLEFT", previous, "BOTTOMRIGHT", 4, 0)
            else
                tab:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", 0, 0)
            end
            tab:Show()
            previous = tab
        end
        for i = #list + 1, #self.tabs do
            self.tabs[i].key = nil
            self.tabs[i]:Hide()
        end
        self:Select(picked or (list[1] and list[1].key))
    end
    return strip
end

---------------------------------------------------------------------------
-- Controls
---------------------------------------------------------------------------

-- A row of joined choices where one is picked, for filters. `options` is a list of
-- { key =, label = }; a key may be nil (for "All"). control:Select(key) lights one.
-- onPick(key) runs on a click; the caller then calls Select.
function Skin.Segmented(parent, options, onPick)
    local control = Skin.Card(parent)
    control:SetHeight(24)
    control.cells = {}
    local x = 4
    for i, option in ipairs(options) do
        local cell = CreateFrame("Button", nil, control)
        local text = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("CENTER", cell, "CENTER", 0, 0)
        text:SetText(option.label)
        cell.text = text
        local width = TextWidth(text, option.label) + 18
        cell:SetSize(width, 16)
        cell:SetPoint("LEFT", control, "LEFT", x, 0)
        local wash = cell:CreateTexture(nil, "BACKGROUND")
        wash:SetAllPoints()
        wash:SetColorTexture(1, 0.82, 0, 0.20)
        cell.wash = wash
        local hover = cell:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.08)
        if i > 1 then
            local split = control:CreateTexture(nil, "ARTWORK")
            split:SetSize(1, 14)
            split:SetPoint("LEFT", control, "LEFT", x, 0)
            split:SetColorTexture(1, 1, 1, 0.12)
        end
        cell.key = option.key
        cell:SetScript("OnClick", function()
            Skin.Sound()
            onPick(option.key)
        end)
        control.cells[i] = cell
        x = x + width
    end
    control:SetWidth(x + 4)

    function control:Select(key)
        for _, cell in ipairs(self.cells) do
            local on = cell.key == key
            cell.wash:SetShown(on)
            if on then
                cell.text:SetTextColor(1, 0.82, 0)
            else
                cell.text:SetTextColor(1, 1, 1)
            end
        end
    end
    return control
end

-- The game's red button. Leave `width` out to fit the text.
function Skin.Button(parent, text, width, height, onClick)
    local button = Skin.Make("Button", nil, parent, "UIPanelButtonTemplate")
    if not button then
        button = Skin.NewChip(parent, text, onClick)
        if width then button:SetWidth(width) end
        return button
    end
    button:SetText(text)
    local label = button:GetFontString()
    button:SetSize(width or ((label and TextWidth(label, text) or 60) + 28), height or 22)
    button:SetScript("OnClick", onClick)
    return button
end

-- A small square button showing one texture (the settings cog, for example).
function Skin.IconButton(parent, size, texture, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size, size)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture(texture)
    button.icon = icon
    local glow = button:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    glow:SetTexture(texture)
    glow:SetBlendMode("ADD")
    glow:SetAlpha(0.6)
    button:SetScript("OnClick", onClick)
    return button
end

-- The game's search box. onChange(text) runs as the text changes.
function Skin.Search(parent, width, onChange, hint)
    local box = Skin.Make("EditBox", nil, parent, "SearchBoxTemplate")
        or Skin.Make("EditBox", nil, parent, "InputBoxTemplate")
        or CreateFrame("EditBox", nil, parent)
    box:SetSize(width, 20)
    box:SetAutoFocus(false)
    if not box:GetFontObject() then box:SetFontObject("GameFontHighlightSmall") end
    if hint and type(box.Instructions) == "table" then box.Instructions:SetText(hint) end
    box:HookScript("OnTextChanged", function(self) onChange(self:GetText() or "") end)
    box:HookScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:HookScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return box
end

-- A card of big numbers in equal columns, each with a small caption under it.
-- strip.stats[i].value and strip.stats[i].caption are the font strings to set.
function Skin.StatStrip(parent, captions)
    local strip = Skin.Card(parent)
    local height = 58
    strip:SetHeight(height)
    strip.stats = {}
    for i, caption in ipairs(captions) do
        local stat = CreateFrame("Frame", nil, strip)
        local value = stat:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        if GameFontHighlightHuge then value:SetFontObject(GameFontHighlightHuge) end
        value:SetPoint("TOP", stat, "TOP", 0, -10)
        value:SetWordWrap(false)
        stat.value = value
        local text = stat:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        text:SetPoint("BOTTOM", stat, "BOTTOM", 0, 10)
        text:SetText(caption)
        stat.caption = text
        if i > 1 then
            local split = strip:CreateTexture(nil, "ARTWORK")
            split:SetWidth(1)
            split:SetPoint("TOPLEFT", stat, "TOPLEFT", 0, -10)
            split:SetPoint("BOTTOMLEFT", stat, "BOTTOMLEFT", 0, 10)
            split:SetColorTexture(1, 1, 1, 0.10)
        end
        strip.stats[i] = stat
    end
    local function Place(_, width)
        if type(width) ~= "number" or width <= 0 then return end
        local column = width / #strip.stats
        for i, stat in ipairs(strip.stats) do
            stat:ClearAllPoints()
            stat:SetPoint("TOPLEFT", strip, "TOPLEFT", (i - 1) * column, 0)
            stat:SetSize(column, height)
            stat.value:SetWidth(column - 16)
        end
    end
    Place(strip, 600)
    strip:SetScript("OnSizeChanged", Place)
    return strip
end

-- A checkbox. onChange(checked) runs on a click; box:SetChecked(bool) sets it.
function Skin.Check(parent, onChange)
    local box = Skin.Make("CheckButton", nil, parent, "MinimalCheckboxTemplate")
        or Skin.Make("CheckButton", nil, parent, "UICheckButtonTemplate")
    if box then
        box:SetScript("OnClick", function(self)
            Skin.Sound()
            onChange(self:GetChecked() and true or false)
        end)
        return box
    end
    -- No checkbox art on this client: an On / Off chip instead.
    local on = false
    box = Skin.NewChip(parent, "Off", function() onChange(not on) end)
    function box:SetChecked(checked)
        on = checked and true or false
        self:SetLabel(on and "On" or "Off")
        self:SetOn(on)
    end
    return box
end

-- The game's slider with an arrow at each end, or nil on a client without it.
-- onChange(value, dragging) runs as it moves, and once more with dragging false when
-- the thumb is let go; slider:Put(value) sets it without calling onChange.
function Skin.Slider(parent, width, low, high, step, onChange)
    local mixin = MinimalSliderWithSteppersMixin
    if not (type(mixin) == "table" and type(mixin.Event) == "table" and mixin.Event.OnValueChanged) then return nil end
    local slider = Skin.Make("Frame", nil, parent, "MinimalSliderWithSteppersTemplate")
    if not slider then return nil end
    if not (slider.Init and slider.RegisterCallback) then
        slider:Hide()
        return nil
    end
    slider:SetSize(width, 20)
    local inner = type(slider.Slider) == "table" and slider.Slider or nil
    local putting = false
    local function Snap(value)
        value = low + math.floor(((value or low) - low) / step + 0.5) * step
        return math.max(low, math.min(high, value))
    end
    slider:Init(low, low, high, math.floor((high - low) / step + 0.5))
    slider:RegisterCallback(mixin.Event.OnValueChanged, function(_, value)
        if putting then return end
        local dragging = inner ~= nil and inner.IsDraggingThumb ~= nil and inner:IsDraggingThumb() and true or false
        onChange(Snap(value), dragging)
    end, slider)
    if inner and inner.HookScript then
        inner:HookScript("OnMouseUp", function(self) onChange(Snap(self:GetValue()), false) end)
    end
    function slider:Put(value)
        putting = true
        if inner then inner:SetValue(value) elseif self.SetValue then self:SetValue(value) end
        putting = false
    end
    return slider
end

-- A progress bar. bar:Fill(value, max) sets how full it is.
function Skin.Bar(parent, height)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetHeight(height or 8)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(0.90, 0.70, 0.15)
    bar:SetMinMaxValues(0, 1)
    local back = bar:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0, 0, 0, 0.55)
    function bar:Fill(value, max)
        if type(max) ~= "number" or max <= 0 then max = 1 end
        if type(value) ~= "number" then value = 0 end
        self:SetMinMaxValues(0, max)
        self:SetValue(math.min(value, max))
    end
    return bar
end

-- An icon with a one-pixel edge. holder:SetIcon(file) sets the picture and
-- holder:SetEdge(r, g, b) colours the edge (an item's quality, say; black if left out).
function Skin.Icon(parent, size)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(size, size)
    local edge = holder:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    edge:SetColorTexture(0, 0, 0, 1)
    local picture = holder:CreateTexture(nil, "ARTWORK")
    picture:SetPoint("TOPLEFT", holder, "TOPLEFT", 1, -1)
    picture:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -1, 1)
    picture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    function holder:SetIcon(file)
        picture:SetTexture(file)
    end
    function holder:SetEdge(r, g, b)
        edge:SetColorTexture(r or 0, g or 0, b or 0, 1)
    end
    return holder
end

---------------------------------------------------------------------------
-- List
---------------------------------------------------------------------------

-- A scrolling list that only builds the rows that fit on screen.
--   newRow(list, index) makes a row frame; the list sizes and places it.
--   fillRow(row, item, index) shows one item in it.
-- list:SetItems(items, toTop) hands it what to show; list:Refresh() redraws after the
-- items change in place; list:SetEmptyText(text) is shown when there is nothing.
-- The mouse wheel and the bar on the right scroll it. Rows are `rowHeight` tall unless
-- heightOf(item) is given, for lists that mix headings with rows. Set
-- list.isHeading(item) and a heading is never left as the last thing on screen with
-- its rows out of sight below.
function Skin.List(parent, rowHeight, newRow, fillRow, heightOf)
    local list = CreateFrame("Frame", nil, parent)
    list.items, list.rows, list.offset, list.wheel = {}, {}, 0, 3
    list:EnableMouseWheel(true)

    local bar = CreateFrame("Slider", nil, list)
    bar:SetWidth(BAR_W)
    bar:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, -2)
    bar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 0, 2)
    bar:SetOrientation("VERTICAL")
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    if bar.SetObeyStepOnDrag then bar:SetObeyStepOnDrag(true) end
    local track = bar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(0, 0, 0, 0.45)
    bar:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
    local thumb = bar:GetThumbTexture()
    if thumb then thumb:SetSize(16, 24) end
    bar:Hide()
    list.bar = bar

    local empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("LEFT", list, "LEFT", 40, 10)
    empty:SetPoint("RIGHT", list, "RIGHT", -40, 10)
    empty:SetJustifyH("CENTER")
    empty:Hide()

    local moving = false -- true while Refresh itself sets the bar

    local function HeightOf(item)
        return heightOf and heightOf(item) or rowHeight
    end

    -- list.offset is how many items are scrolled off the top.
    function list:Refresh()
        local height = self:GetHeight() or 0
        local items = self.items
        local count = #items

        -- The furthest it can scroll is where the last items just fill the list.
        local maxOffset, used = 0, 0
        for i = count, 1, -1 do
            used = used + HeightOf(items[i])
            if used > height then
                maxOffset = math.min(i, count - 1)
                break
            end
        end
        if self.offset > maxOffset then self.offset = maxOffset end
        if self.offset < 0 then self.offset = 0 end

        local y, shown = 0, 0
        for index = self.offset + 1, count do
            local item = items[index]
            local rowH = HeightOf(item)
            if shown > 0 and y + rowH > height then break end
            shown = shown + 1
            local row = self.rows[shown]
            if not row then
                row = newRow(self, shown)
                self.rows[shown] = row
            end
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", self, "TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", self, "TOPRIGHT", -(BAR_W + 6), -y)
            row:SetHeight(rowH)
            fillRow(row, item, index)
            row:Show()
            y = y + rowH
        end
        local last = self.offset + shown
        if shown > 1 and last < count and self.isHeading and self.isHeading(items[last]) then
            shown = shown - 1
        end
        for i = shown + 1, #self.rows do self.rows[i]:Hide() end

        moving = true
        bar:SetMinMaxValues(0, maxOffset)
        bar:SetValue(self.offset)
        moving = false
        bar:SetShown(maxOffset > 0)
        empty:SetShown(#self.items == 0)
    end

    function list:SetItems(items, toTop)
        self.items = items or {}
        if toTop then self.offset = 0 end
        self:Refresh()
    end

    function list:SetEmptyText(text)
        empty:SetText(text)
    end

    bar:SetScript("OnValueChanged", function(_, value)
        if moving then return end
        local offset = math.floor((value or 0) + 0.5)
        if offset ~= list.offset then
            list.offset = offset
            list:Refresh()
        end
    end)
    list:SetScript("OnMouseWheel", function(self, delta)
        self.offset = self.offset - delta * self.wheel
        self:Refresh()
    end)
    list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
    return list
end

---------------------------------------------------------------------------
-- The earlier flat look
---------------------------------------------------------------------------

function Skin.NewPanel(frameType, name, parent)
    local ok, panel = pcall(CreateFrame, frameType, name, parent, "BackdropTemplate")
    if not ok or not panel then panel = CreateFrame(frameType, name, parent) end
    if panel.SetBackdrop then
        panel:SetBackdrop(BACKDROP)
    else
        local bg = panel:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(1, 1, 1, 1)
        panel.plainBg = bg
    end
    return panel
end

function Skin.Tint(panel, bg, border)
    if panel.plainBg then
        panel.plainBg:SetVertexColor(bg[1], bg[2], bg[3], bg[4])
    else
        panel:SetBackdropColor(bg[1], bg[2], bg[3], bg[4])
        panel:SetBackdropBorderColor(border[1], border[2], border[3], border[4])
    end
end

-- A small text button. chip:SetLabel(text) resizes it; chip:SetOn(bool) lights it up;
-- chip:SetMuted(bool) greys it out for "already done".
function Skin.NewChip(parent, label, onClick)
    local chip = Skin.NewPanel("Button", nil, parent)
    chip:SetHeight(22)
    Skin.Tint(chip, Skin.CHIP, Skin.CHIP_BORDER)
    local text = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER")
    chip.text = text
    function chip:SetLabel(newLabel)
        text:SetText(newLabel)
        self:SetWidth(TextWidth(text, newLabel) + 20)
    end
    function chip:SetOn(on)
        if on then
            Skin.Tint(self, Skin.CHIP_ON, Skin.BORDER)
            text:SetTextColor(1, 0.82, 0)
        else
            Skin.Tint(self, Skin.CHIP, Skin.CHIP_BORDER)
            text:SetTextColor(1, 1, 1)
        end
    end
    function chip:SetMuted(muted)
        Skin.Tint(self, Skin.CHIP, Skin.CHIP_BORDER)
        if muted then
            text:SetTextColor(0.5, 0.5, 0.5)
        else
            text:SetTextColor(1, 1, 1)
        end
    end
    chip:SetLabel(label)
    chip:SetScript("OnClick", onClick)
    return chip
end
