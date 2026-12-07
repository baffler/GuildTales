-- /ft icons: a browser for every icon the game offers macros, for picking icons while
-- developing. Search by file number, by icon name, or by a spell or item the game
-- knows; hover an icon for its details; click one to get it in a box you can copy.
--
-- Modern clients list icons by file number only, without names. A number works
-- anywhere a texture goes (texture:SetTexture(135932)), so that's what to copy.
local ADDON, ns = ...

local Icons = {}
ns.Icons = Icons

local Skin = ns.Skin

local COLS, ROWS = 12, 8
local CELL = 40    -- grid spacing
local SIZE = 36    -- icon size inside a cell
local PAD = 12
local BAR_W = 12
local SEARCH_H = 24
local FOOTER_H = 44

local window
local all = {}     -- every icon: { id = file number or nil, name = "Spell_Holy_X" or nil, tex =, from = }
local seen = {}    -- [file number] or [lowercased name] = entry
local shown = {}   -- the entries matching the search
local cells = {}
local offset = 0   -- rows scrolled
local selected
local updating = false
local searchToken

---------------------------------------------------------------------------
-- The icon list
---------------------------------------------------------------------------

local function NameOf(path)
    local name = path:match("([^\\/]+)$")
    if name then name = name:gsub("%.%a+$", "") end
    return name
end

-- Adds an icon (a file number or a texture path) once; returns its entry.
local function Add(value, name)
    if value == nil or ns.IsSecret(value) then return nil end
    if type(value) == "number" then
        if value <= 0 then return nil end
        local entry = seen[value]
        if entry then
            if name and not entry.name then entry.name = name end
            return entry
        end
        entry = { id = value, tex = value, name = name }
        seen[value] = entry
        all[#all + 1] = entry
        return entry
    elseif type(value) == "string" and value ~= "" then
        local short = NameOf(value)
        if not short or short == "" then return nil end
        local key = short:lower()
        if seen[key] then return seen[key] end
        local entry = { name = short, tex = value:find("[\\/]") and value or ("Interface\\Icons\\" .. value) }
        seen[key] = entry
        all[#all + 1] = entry
        return entry
    end
    return nil
end

local function Collect()
    -- Retail-style clients fill a table; the macro window uses these same lists.
    for _, fname in ipairs({ "GetLooseMacroIcons", "GetLooseMacroItemIcons", "GetMacroIcons", "GetMacroItemIcons" }) do
        local fn = _G[fname]
        if type(fn) == "function" then
            local list = {}
            if pcall(fn, list) then
                for i = 1, #list do Add(list[i]) end
            end
        end
    end
    -- Older clients hand them out one at a time.
    if #all == 0 and GetNumMacroIcons and GetMacroIconInfo then
        local ok, count = pcall(GetNumMacroIcons)
        if ok and type(count) == "number" and not ns.IsSecret(count) then
            for i = 1, count do
                local okIcon, value = pcall(GetMacroIconInfo, i)
                if okIcon then Add(value) end
            end
        end
    end
end

-- Exact matches the plain list can't find: an icon name, a spell, an item.
local function Lookups(query)
    local found = {}
    local function Found(entry, from)
        if not entry then return end
        if from then entry.from = from end
        found[#found + 1] = entry
    end

    if GetFileIDFromPath then
        local name = query:gsub("^[Ii]nterface[\\/][Ii]cons[\\/]", "")
        if name:match("^[%w_%-]+$") then
            local ok, id = pcall(GetFileIDFromPath, "Interface\\Icons\\" .. name)
            if ok and type(id) == "number" and not ns.IsSecret(id) and id > 0 then Found(Add(id, name)) end
        end
    end

    local spellName, spellIcon
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, query)
        if ok and type(info) == "table" then spellName, spellIcon = info.name, info.iconID end
    elseif GetSpellInfo then
        local ok, name, _, icon = pcall(GetSpellInfo, query)
        if ok then spellName, spellIcon = name, icon end
    end
    if spellIcon and not ns.IsSecret(spellIcon) and not ns.IsSecret(spellName) then
        Found(Add(spellIcon), "spell: " .. tostring(spellName))
    end

    if C_Item and C_Item.GetItemInfoInstant then
        local ok, itemID, _, _, _, icon = pcall(C_Item.GetItemInfoInstant, query)
        if ok and icon and not ns.IsSecret(icon) and not ns.IsSecret(itemID) then
            Found(Add(icon), "item: " .. query .. " (" .. tostring(itemID) .. ")")
        end
    end
    return found
end

---------------------------------------------------------------------------
-- Showing it
---------------------------------------------------------------------------

local function Label(entry)
    return entry.name or ("Icon " .. tostring(entry.id))
end

function Icons.Refresh()
    if not window or not window:IsShown() then return end
    local rows = math.ceil(#shown / COLS)
    local maxOffset = math.max(0, rows - ROWS)
    if offset > maxOffset then offset = maxOffset end
    if offset < 0 then offset = 0 end

    for i, cell in ipairs(cells) do
        local entry = shown[offset * COLS + i]
        cell.entry = entry
        if entry then
            cell.icon:SetTexture(entry.tex)
            cell.pick:SetShown(entry == selected)
            cell:Show()
        else
            cell:Hide()
        end
    end

    updating = true
    window.slider:SetMinMaxValues(0, maxOffset)
    window.slider:SetValue(offset)
    updating = false
    window.slider:SetShown(maxOffset > 0)

    if #all == 0 then
        window.count:SetText("no icon list from this client: search an exact name or a spell")
    elseif #shown == #all then
        window.count:SetText(#all .. " icons")
    else
        window.count:SetText(#shown .. " of " .. #all .. " icons")
    end
    window.empty:SetShown(#shown == 0)
end

local function Filter()
    wipe(shown)
    local query = (window.search:GetText() or ""):match("^%s*(.-)%s*$")
    if query == "" then
        for i = 1, #all do shown[i] = all[i] end
    else
        local digits = query:match("^%d+$")
        local lower = query:lower()
        local listed = {}
        if not digits then
            for _, entry in ipairs(Lookups(query)) do
                if not listed[entry] then
                    listed[entry] = true
                    shown[#shown + 1] = entry
                end
            end
        end
        for _, entry in ipairs(all) do
            if not listed[entry] then
                local hit
                if digits then
                    hit = entry.id and tostring(entry.id):find(query, 1, true)
                else
                    hit = (entry.name and entry.name:lower():find(lower, 1, true))
                        or (entry.from and entry.from:lower():find(lower, 1, true))
                end
                if hit then shown[#shown + 1] = entry end
            end
        end
    end
    offset = 0
    Icons.Refresh()
end

local function Select(entry)
    selected = entry
    window.preview:SetTexture(entry.tex)
    local text = Label(entry)
    if entry.id and entry.name then text = text .. "  -  " .. entry.id end
    if entry.from then text = text .. "\n|cff4fc3f7" .. entry.from .. "|r" end
    window.label:SetText(text)
    local value = entry.id and tostring(entry.id) or entry.name
    window.copy.value = value
    window.copy:SetText(value)
    window.copy:SetFocus()
    window.copy:HighlightText()
    Icons.Refresh()
end

---------------------------------------------------------------------------
-- Building the window
---------------------------------------------------------------------------

local function CellEnter(cell)
    local entry = cell.entry
    if not entry then return end
    GameTooltip:SetOwner(cell, "ANCHOR_RIGHT")
    GameTooltip:SetText(Label(entry), 1, 1, 1)
    if entry.id then GameTooltip:AddLine("File number: " .. entry.id, 1, 0.82, 0) end
    if entry.name then GameTooltip:AddLine("Interface\\Icons\\" .. entry.name, 0.8, 0.8, 0.8) end
    if entry.from then GameTooltip:AddLine(entry.from, 0.31, 0.76, 0.97) end
    if not entry.name then
        GameTooltip:AddLine("The game doesn't give addons icon names; the file number works the same in code.", 0.5, 0.5, 0.5, true)
    end
    GameTooltip:AddLine("Click to select and copy", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local function NewCell(parent, index)
    local col = (index - 1) % COLS
    local row = math.floor((index - 1) / COLS)
    local cell = CreateFrame("Button", nil, parent)
    cell:SetSize(SIZE, SIZE)
    cell:SetPoint("TOPLEFT", parent, "TOPLEFT", col * CELL + (CELL - SIZE) / 2, -row * CELL - (CELL - SIZE) / 2)

    local pick = cell:CreateTexture(nil, "BACKGROUND")
    pick:SetPoint("TOPLEFT", -2, 2)
    pick:SetPoint("BOTTOMRIGHT", 2, -2)
    pick:SetColorTexture(Skin.BORDER[1], Skin.BORDER[2], Skin.BORDER[3], 1)
    pick:Hide()
    cell.pick = pick

    local icon = cell:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    cell.icon = icon

    local hover = cell:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.18)

    cell:SetScript("OnEnter", CellEnter)
    cell:SetScript("OnLeave", function() GameTooltip:Hide() end)
    cell:SetScript("OnClick", function(self)
        if self.entry then Select(self.entry) end
    end)
    return cell
end

local function NewBox(parent)
    local box = Skin.NewPanel("EditBox", nil, parent)
    Skin.Tint(box, Skin.CHIP, Skin.CHIP_BORDER)
    box:SetHeight(SEARCH_H)
    box:SetAutoFocus(false)
    box:SetFontObject(ChatFontNormal or GameFontHighlight)
    box:SetTextInsets(8, 8, 0, 0)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return box
end

local function Scroll(delta)
    offset = offset - delta * 2
    Icons.Refresh()
end

local function Build()
    local gridW, gridH = COLS * CELL, ROWS * CELL
    window = Skin.NewPanel("Frame", "FishTalesIconsFrame", UIParent)
    window:SetSize(PAD + gridW + 6 + BAR_W + PAD, PAD + 22 + 8 + SEARCH_H + 8 + gridH + 8 + FOOTER_H + PAD)
    Skin.Tint(window, Skin.BG, Skin.BORDER)
    window:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    window:SetFrameStrata("DIALOG")
    window:SetClampedToScreen(true)
    window:SetScale(ns.settings.scale or 1)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    window:SetScript("OnShow", Icons.Refresh)
    tinsert(UISpecialFrames, "FishTalesIconsFrame")

    local title = window:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", PAD, -PAD)
    title:SetText("Fish Tales icons")

    local count = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    count:SetPoint("LEFT", title, "RIGHT", 12, -1)
    window.count = count

    local okClose, close = pcall(CreateFrame, "Button", nil, window, "UIPanelCloseButton")
    if okClose and close then
        close:SetPoint("TOPRIGHT", window, "TOPRIGHT", -2, -2)
        close:SetScript("OnClick", function() window:Hide() end)
    end

    -- Search
    local search = NewBox(window)
    search:SetPoint("TOPLEFT", window, "TOPLEFT", PAD, -(PAD + 22 + 8))
    search:SetPoint("TOPRIGHT", window, "TOPRIGHT", -PAD, -(PAD + 22 + 8))
    local hint = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("LEFT", search, "LEFT", 9, 0)
    hint:SetText("Search: a file number, an icon name, or a spell or item name")
    search:SetScript("OnTextChanged", function(self)
        hint:SetShown((self:GetText() or "") == "")
        local token = {}
        searchToken = token
        ns.After(0.25, function()
            if searchToken == token then Filter() end
        end)
    end)
    window.search = search

    -- Grid
    local grid = CreateFrame("Frame", nil, window)
    grid:SetSize(gridW, gridH)
    grid:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -8)
    grid:EnableMouseWheel(true)
    grid:SetScript("OnMouseWheel", function(_, delta) Scroll(delta) end)
    for i = 1, COLS * ROWS do cells[i] = NewCell(grid, i) end

    local empty = grid:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("CENTER")
    empty:SetText("No icons match.")
    window.empty = empty

    -- Scroll bar: drag the thumb for long jumps, the wheel for small ones.
    local slider = CreateFrame("Slider", nil, window)
    slider:SetOrientation("VERTICAL")
    slider:SetWidth(BAR_W)
    slider:SetPoint("TOPLEFT", grid, "TOPRIGHT", 6, 0)
    slider:SetPoint("BOTTOMLEFT", grid, "BOTTOMRIGHT", 6, 0)
    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(1, 1, 1, 0.06)
    local thumb = slider:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(Skin.BORDER[1], Skin.BORDER[2], Skin.BORDER[3], 0.9)
    thumb:SetSize(BAR_W, 28)
    slider:SetThumbTexture(thumb)
    slider:SetValueStep(1)
    if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
    slider:EnableMouseWheel(true)
    slider:SetScript("OnMouseWheel", function(_, delta) Scroll(delta) end)
    slider:SetScript("OnValueChanged", function(_, value)
        if updating then return end
        offset = math.floor(value + 0.5)
        Icons.Refresh()
    end)
    window.slider = slider

    -- Footer: the picked icon, and its number in a box to copy from.
    local preview = window:CreateTexture(nil, "ARTWORK")
    preview:SetSize(FOOTER_H - 4, FOOTER_H - 4)
    preview:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", PAD, PAD + 2)
    preview:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    preview:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    window.preview = preview

    local copy = NewBox(window)
    copy:SetWidth(150)
    copy:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -PAD, PAD + 10)
    copy:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    copy:SetScript("OnTextChanged", function(self, userInput)
        -- Read-only: typing puts the value back.
        if userInput and self.value then
            self:SetText(self.value)
            self:HighlightText()
        end
    end)
    window.copy = copy

    local copyHint = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    copyHint:SetPoint("BOTTOMRIGHT", copy, "TOPRIGHT", 0, 3)
    copyHint:SetText("Ctrl+C to copy")

    local label = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", preview, "RIGHT", 10, 0)
    label:SetPoint("RIGHT", copy, "LEFT", -10, 0)
    label:SetJustifyH("LEFT")
    label:SetText("Click an icon to pick it.")
    window.label = label

    window:Hide()
end

function Icons.Toggle()
    if not window then
        Collect()
        Build()
        Filter()
    end
    if window:IsShown() then
        window:Hide()
    else
        window:Show()
    end
end
