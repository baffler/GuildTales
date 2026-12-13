-- The Roster page: everyone in the guild, whether or not they run Guild Tales.
--
-- A header card shows the guild's crest, how many members are on, the message of the
-- day and the guild's links. Under it are a search box and filters, then the list:
-- click a column heading to sort, click a member for their profile, right-click for
-- the menu. Every row comes from Members.lua.
local ADDON, ns = ...

local RosterUI = {}
ns.RosterUI = RosterUI

local Skin = ns.Skin

local ROW_H = 24
local HEADER_H = 84   -- the guild card
local HEAD_H = 22     -- the column headings
local CREST = 60
-- The guild banner's artwork (the Guild & Communities list's shield), drawn in the same
-- proportions as that list draws it (/gt probe tabard): the banner 52 by 51, the emblem
-- 36.7 by 42 with its middle 5.5 above the banner's, the shield narrowing to a point.
local BANNER_BACK = "communities-guildbanner-background"
local BANNER_BORDER = "communities-guildbanner-border"
local BANNER_WIDTH = 52 / 51     -- the banner's width against its height
local BANNER_EMBLEM_W = 36.7 / 51 -- the emblem's width and height against the banner's height
local BANNER_EMBLEM_H = 42 / 51
local BANNER_LIFT = 5.5 / 51
local function AtlasInfo(name)
    if not (C_Texture and C_Texture.GetAtlasInfo) then return nil end
    local ok, info = pcall(C_Texture.GetAtlasInfo, name)
    return ok and type(info) == "table" and info or nil
end
local MAX_CLASSES = 10
local MAX_LINKS = 4
local PROF_ICONS = 5
local NAME_X = 22     -- where the first column starts, after the online dot
local GAP = 6
local ALT_INDENT = 12 -- how far an alt's name is set in under its main

-- The columns, left to right. `sort` is false for a column that can't be sorted on.
local COLUMNS = {
    { key = "name", label = "Name", width = 180 },
    { key = "level", label = "Lvl", width = 40 },
    { key = "rank", label = "Rank", width = 110 },
    { key = "zone", label = "Zone", width = 150 },
    { key = "profs", label = "Professions", width = 100, sort = false },
    { key = "last", label = "Last seen", width = 86 },
    { key = "addon", label = "Guild Tales", width = 70 },
}
do
    local x = NAME_X
    for _, column in ipairs(COLUMNS) do
        column.x = x
        x = x + column.width + GAP
    end
end

local ADDON_FILTERS = {
    { label = "All" },
    { label = "With Guild Tales", key = "with" },
    { label = "Without", key = "without" },
}

local CLASS_ICONS = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
local SORT_ARROW = "Interface\\Buttons\\UI-SortArrow"
local DOT = { [0] = { 0.25, 0.90, 0.35 }, [1] = { 1, 0.82, 0 }, [2] = { 0.90, 0.25, 0.25 } }

local view, list
local shown = {}        -- the members in the list, after the filters
local under = {}        -- [member] = true for an alt listed right under its main
local hasOnlineAlt = {} -- [main name] = true when a visible alt is online in the default sort
local search = ""
local classFilter      -- a class token, or nil for every class
local onlineOnly = false
local nearOnly = false
local addonFilter      -- nil, "with" or "without"
local sortKey, sortReversed = "online", false
local classButtons = {}
local linkButtons = {}
local headings = {}

---------------------------------------------------------------------------
-- Sorting and filtering
---------------------------------------------------------------------------

local function ByName(a, b) return a.key < b.key end

-- Each column's natural order; clicking its heading again reverses it.
local ORDER = {
    -- The group takes its main's place. Sort it with online members if anyone is on.
    online = function(a, b)
        local x = a.online or hasOnlineAlt[a.name] == true
        local y = b.online or hasOnlineAlt[b.name] == true
        if x ~= y then return x end
        return ByName(a, b)
    end,
    name = ByName,
    level = function(a, b)
        local x, y = a.level or 0, b.level or 0
        if x ~= y then return x > y end
        return ByName(a, b)
    end,
    rank = function(a, b)
        local x, y = a.rank or 99, b.rank or 99
        if x ~= y then return x < y end
        return ByName(a, b)
    end,
    zone = function(a, b)
        local x, y = a.zone or "~", b.zone or "~"
        if x ~= y then return x < y end
        return ByName(a, b)
    end,
    last = function(a, b)
        if a.online ~= b.online then return a.online end
        local x, y = a.last or 0, b.last or 0
        if x ~= y then return x > y end
        return ByName(a, b)
    end,
    addon = function(a, b)
        local x = (a.addonOnline and 2) or (a.hasAddon and 1) or 0
        local y = (b.addonOnline and 2) or (b.hasAddon and 1) or 0
        if x ~= y then return x > y end
        return ByName(a, b)
    end,
}

local function MyLevel()
    local level = UnitLevel and UnitLevel("player")
    if ns.IsSecret(level) or type(level) ~= "number" then return nil end
    return level
end

local function Matches(member, needle)
    if not needle then return true end
    local function Has(text)
        return type(text) == "string" and text:lower():find(needle, 1, true) ~= nil
    end
    if Has(member.name) or Has(member.rankName) or Has(member.zone) or Has(member.note) then return true end
    if Has(member.main) then return true end -- searching for a main finds its alts
    if Has(ns.ProfileUI.ClassName(member.class)) then return true end
    for _, prof in ipairs(member.card and member.card.profs or {}) do
        if Has(prof.name) then return true end
    end
    return false
end

-- Fills `shown` from the members; returns how many members there are in all.
local function Gather()
    wipe(shown)
    wipe(hasOnlineAlt)
    local all = ns.Members.List()
    local needle = search ~= "" and search:lower() or nil
    local mine, range = MyLevel(), ns.settings.nearLevels or 5
    local sortGroupsByOnline = ns.settings.groupAlts and sortKey == "online" and not nearOnly
    for _, member in ipairs(all) do
        local keep = Matches(member, needle)
        if keep and classFilter and member.class ~= classFilter then keep = false end
        if keep and onlineOnly and not member.online then keep = false end
        if keep and addonFilter == "with" and not member.hasAddon then keep = false end
        if keep and addonFilter == "without" and member.hasAddon then keep = false end
        if keep and nearOnly then
            keep = mine ~= nil and member.level ~= nil and math.abs(member.level - mine) <= range and not member.isMe
        end
        if keep then
            shown[#shown + 1] = member
            if sortGroupsByOnline and member.main and member.online then hasOnlineAlt[member.main] = true end
        end
    end

    local order = ORDER[sortKey] or ORDER.online
    if nearOnly and sortKey == "online" and mine then
        -- Nearest to your level first, unless a column was picked.
        order = function(a, b)
            local x, y = math.abs((a.level or 0) - mine), math.abs((b.level or 0) - mine)
            if x ~= y then return x < y end
            return ORDER.online(a, b)
        end
    end
    if sortReversed then
        table.sort(shown, function(a, b) return order(b, a) end)
    else
        table.sort(shown, order)
    end

    -- Group alts: an alt moves to right under its main when the main is in the list
    -- too. One whose main was filtered out stays where the sort put it.
    wipe(under)
    if ns.settings.groupAlts then
        local listed, alts = {}, {}
        for _, member in ipairs(shown) do listed[member.name] = true end
        for _, member in ipairs(shown) do
            if member.main and listed[member.main] then
                alts[member.main] = alts[member.main] or {}
                table.insert(alts[member.main], member)
                under[member] = true
            end
        end
        if next(alts) then
            local sorted = {}
            for _, member in ipairs(shown) do
                if not under[member] then
                    sorted[#sorted + 1] = member
                    for _, alt in ipairs(alts[member.name] or {}) do sorted[#sorted + 1] = alt end
                end
            end
            wipe(shown)
            for i, member in ipairs(sorted) do shown[i] = member end
        end
    end
    return #all
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local function RowEnter(row)
    local member = row.member
    if not member then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText("|c" .. ns.ClassHex(member.class) .. member.name .. "|r")
    local what = {}
    if member.level then what[#what + 1] = "Level " .. member.level end
    what[#what + 1] = ns.ProfileUI.ClassName(member.class)
    if member.spec then what[#what + 1] = "(" .. member.spec .. ")" end
    if #what > 0 then GameTooltip:AddLine(table.concat(what, " "), 1, 1, 1) end
    if member.rankName then GameTooltip:AddLine(member.rankName, 1, 0.82, 0) end
    local family = ns.ProfileUI.FamilyText(member)
    if family then GameTooltip:AddLine(family, 0.31, 0.76, 0.97, true) end
    local where = ns.ProfileUI.SeenText(member)
    if member.zone then where = where .. (member.online and " in " or ", in ") .. member.zone end
    GameTooltip:AddLine(where, 0.8, 0.8, 0.8)
    if member.note then GameTooltip:AddLine("\"" .. member.note:gsub("|", "||") .. "\"", 0.7, 0.7, 0.7, true) end
    if member.officerNote then GameTooltip:AddLine("Officer note: " .. member.officerNote:gsub("|", "||"), 0.7, 0.7, 0.7, true) end

    local card = member.card
    if card and type(card.profs) == "table" and #card.profs > 0 then
        GameTooltip:AddLine(" ")
        for _, prof in ipairs(card.profs) do
            GameTooltip:AddDoubleLine(prof.name, (prof.skill or 0) .. " / " .. (prof.max or 0), 1, 1, 1, 1, 0.82, 0)
        end
    end
    GameTooltip:AddLine(" ")
    if member.isMe then
        GameTooltip:AddLine("This is you", 0.5, 0.5, 0.5)
    elseif member.addonOnline then
        GameTooltip:AddLine("Running Guild Tales " .. (member.version or ""), 0.31, 0.76, 0.97)
    elseif member.hasAddon then
        local line = "Has Guild Tales " .. (member.version or "")
        if card and member.cardFrom == "card" and card.seen then
            line = line .. ", card from " .. ns.Feed.Ago(card.seen) .. (card.from and (", passed on by " .. card.from:gsub("|", "")) or "")
        end
        GameTooltip:AddLine(line, 0.5, 0.5, 0.5)
    else
        GameTooltip:AddLine("Doesn't have Guild Tales", 0.5, 0.5, 0.5)
    end
    if card and member.cardFrom == "api" then
        GameTooltip:AddLine("Professions from Blizzard's site, as of " .. ns.Feed.Ago(card.seen)
            .. (card.from and (", shared by " .. card.from:gsub("|", "")) or ""), 0.5, 0.5, 0.5, true)
    end
    if not member.live then GameTooltip:AddLine("From your last session: the roster isn't in yet.", 0.5, 0.5, 0.5, true) end
    GameTooltip:AddLine("Click for their profile, right-click for more", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local function RowClick(row, button)
    local member = row.member
    if not member then return end
    if button == "RightButton" then
        ns.MemberMenu.Show(row, member.name)
    else
        Skin.Sound()
        ns.ProfileUI.Show(member.name)
    end
end

-- A profession's icon on a row (its parent).
local function ProfEnter(button)
    local member = button:GetParent().member
    if member and button.prof then ns.CraftUI.ProfTip(button, member, button.prof) end
end

local function ProfClick(button, mouse)
    local row = button:GetParent()
    if not row.member or not button.prof then return end
    if mouse == "RightButton" then return RowClick(row, mouse) end
    Skin.Sound()
    ns.CraftUI.Open(button.prof.name, row.member.name)
end

local function Cell(row, column, font)
    local text = row:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    text:SetPoint("LEFT", row, "LEFT", column.x, 0)
    text:SetWidth(column.width)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    return text
end

local function NewRow(parent, index)
    local row = CreateFrame("Button", nil, parent)
    if index % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.03)
    end
    Skin.RowHighlight(row)
    local me = row:CreateTexture(nil, "BORDER")
    me:SetAllPoints()
    me:SetColorTexture(1, 0.82, 0, 0.10)
    row.me = me

    local dot = row:CreateTexture(nil, "ARTWORK")
    dot:SetSize(6, 6)
    dot:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.dot = dot

    row.cells = {}
    for _, column in ipairs(COLUMNS) do
        if column.key ~= "profs" then row.cells[column.key] = Cell(row, column) end
    end
    -- A short tick in front of an alt's name, joining it to the main above.
    local branch = row:CreateTexture(nil, "ARTWORK")
    branch:SetSize(6, 1)
    branch:SetPoint("LEFT", row, "LEFT", COLUMNS[1].x + 2, 0)
    branch:SetColorTexture(1, 1, 1, 0.35)
    branch:Hide()
    row.branch = branch
    row.profs = {}
    -- Each profession's icon is a small button of its own: it says the skill, and a
    -- click opens the guild's ranking for that profession (CraftUI.lua).
    for i = 1, PROF_ICONS do
        local button = CreateFrame("Button", nil, row)
        button:SetSize(16, 16)
        button:SetPoint("LEFT", row, "LEFT", COLUMNS[5].x + (i - 1) * 19, 0)
        local icon = button:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints()
        icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        button.icon = icon
        local glow = button:CreateTexture(nil, "HIGHLIGHT")
        glow:SetAllPoints()
        glow:SetColorTexture(1, 1, 1, 0.25)
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        button:SetScript("OnClick", ProfClick)
        button:SetScript("OnEnter", ProfEnter)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row.profs[i] = button
    end

    row:SetScript("OnEnter", RowEnter)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", RowClick)
    return row
end

local function FillRow(row, member)
    row.member = member
    row.me:SetShown(member.isMe)
    local cells = row.cells
    local dim = member.online and "|cffffffff" or "|cff8c8c8c"

    if member.online then
        local color = DOT[member.status] or DOT[0]
        row.dot:SetColorTexture(color[1], color[2], color[3], 1)
    else
        row.dot:SetColorTexture(0.32, 0.32, 0.32, 1)
    end

    -- An alt listed under its main is set in a little.
    local indent = under[member] and ALT_INDENT or 0
    cells.name:SetPoint("LEFT", row, "LEFT", COLUMNS[1].x + indent, 0)
    cells.name:SetWidth(COLUMNS[1].width - indent)
    cells.name:SetText("|c" .. ns.ClassHex(member.class) .. member.name .. "|r")
    cells.name:SetAlpha(member.online and 1 or 0.65)
    row.branch:SetShown(indent > 0)
    cells.level:SetText(dim .. (member.level or "") .. "|r")
    cells.rank:SetText(dim .. (member.rankName or "") .. "|r")
    cells.zone:SetText(dim .. (member.zone or "") .. "|r")

    if member.online then
        cells.last:SetText(ns.ProfileUI.SeenText(member))
    else
        cells.last:SetText("|cff8c8c8c" .. (member.last and ns.Feed.Ago(member.last) or "") .. "|r")
    end

    -- Only the main professions: nearly everyone has the secondary skills, so their
    -- icons would be on every row. The tooltip still lists them.
    local profs = {}
    local card = member.card
    if card and type(card.profs) == "table" then
        for _, prof in ipairs(card.profs) do
            if not ns.Crafts.IsSecondary(prof) then profs[#profs + 1] = prof end
        end
    end
    for i = 1, PROF_ICONS do
        local prof = profs[i]
        local button = row.profs[i]
        button.prof = prof
        button:SetShown(prof ~= nil)
        if prof then
            button.icon:SetTexture(prof.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            button:SetAlpha(member.online and 1 or 0.6)
        end
    end

    if member.hasAddon then
        local version = member.version and member.version ~= "?" and member.version or "yes"
        cells.addon:SetText((member.addonOnline and "|cff4fc3f7" or "|cff8c8c8c") .. version .. "|r")
    else
        cells.addon:SetText("")
    end
end

---------------------------------------------------------------------------
-- The guild card
---------------------------------------------------------------------------

-- The guild's crest, drawn by the game's own function from the tabard's colours and
-- emblem. Returns false when this client can't, and the scroll icon stays instead.
local function DrawCrest()
    local crest = view.crest
    local drawn = false
    if SetLargeGuildTabardTextures then
        local ok = pcall(SetLargeGuildTabardTextures, "player", crest.emblem, crest.back, crest.rim)
        drawn = ok and crest.emblem:GetTexture() ~= nil
    end
    crest.emblem:SetShown(drawn)
    crest.back:SetShown(drawn)
    crest.rim:SetShown(drawn)
    crest.plain:SetShown(not drawn)
    return drawn
end

local function SetButtonLabel(button, label)
    if button.SetLabel then
        button:SetLabel(label) -- the plain stand-in sizes itself
        return
    end
    button:SetText(label)
    local text = button:GetFontString()
    local width = text and text:GetStringWidth() or 0
    if type(width) ~= "number" or width < 4 then width = #label * 6.5 end
    button:SetWidth(width + 28)
end

local function FillLinks()
    local links = ns.Members.LinkList()
    local count = math.min(#links, MAX_LINKS)
    local previous
    for i = 1, count do
        local button = linkButtons[i]
        button.link = links[i]
        SetButtonLabel(button, links[i].label)
        button:ClearAllPoints()
        if previous then
            button:SetPoint("RIGHT", previous, "LEFT", -6, 0)
        else
            button:SetPoint("TOPRIGHT", view.header, "TOPRIGHT", -12, -12)
        end
        button:Show()
        previous = button
    end
    for i = count + 1, MAX_LINKS do linkButtons[i]:Hide() end
    view.noLinks:SetShown(count == 0 and ns.GuildName() ~= nil)
end

local function FillHeader(total)
    local guild = ns.GuildName()
    view.guildName:SetText(guild or "No guild")
    if not guild then
        view.counts:SetText("Join a guild to see its roster")
        view.motd:SetText("")
    else
        local _, online, addon = ns.Members.Counts()
        -- While a filter hides some, how many the list still shows goes last.
        local filtered = #shown < total and ("   |cffffd100" .. #shown .. "|r shown") or ""
        view.counts:SetText("|cffffffff" .. total .. "|r " .. (total == 1 and "member" or "members")
            .. "   |cff40e659" .. online .. "|r online"
            .. "   |cff4fc3f7" .. addon .. "|r with Guild Tales" .. filtered)
        local motd = ns.Members.Motd()
        view.motd:SetText(motd ~= "" and motd or "|cff808080No message of the day|r")
    end
    DrawCrest()
    FillLinks()
end

---------------------------------------------------------------------------
-- Filters
---------------------------------------------------------------------------

-- A button per class that has members, lit when it's the one picked.
local function FillClasses()
    local present, tokens = {}, {}
    for _, member in ipairs(ns.Members.List()) do
        if member.class and not present[member.class] then
            present[member.class] = true
            tokens[#tokens + 1] = member.class
        end
    end
    table.sort(tokens)
    if classFilter and not present[classFilter] then classFilter = nil end
    local coords = CLASS_ICON_TCOORDS
    local count = type(coords) == "table" and math.min(#tokens, MAX_CLASSES) or 0
    local used = 0
    for i = 1, count do
        local token = tokens[i]
        local c = coords[token]
        if c then
            used = used + 1
            local button = classButtons[used]
            button.class = token
            button.icon:SetTexCoord(c[1], c[2], c[3], c[4])
            local on = classFilter == token
            button.edge:SetColorTexture(on and 1 or 0, on and 0.82 or 0, 0, 1)
            button.icon:SetAlpha((classFilter == nil or on) and 1 or 0.4)
            button:Show()
        end
    end
    for i = used + 1, MAX_CLASSES do classButtons[i]:Hide() end
    -- The toggles follow the last class button.
    view.online:ClearAllPoints()
    if used > 0 then
        view.online:SetPoint("LEFT", classButtons[used], "RIGHT", 12, 0)
    else
        view.online:SetPoint("LEFT", view.search, "RIGHT", 12, 0)
    end
end

local function FillHeadings()
    for _, heading in ipairs(headings) do
        local on = heading.column.key == sortKey
        heading.text:SetTextColor(on and 1 or 0.8, on and 0.82 or 0.8, on and 0 or 0.8)
        heading.arrow:SetShown(on)
        if on then
            -- The arrow points down for a column's natural order, up when reversed.
            if sortReversed then
                heading.arrow:SetTexCoord(0, 0.5625, 1, 0)
            else
                heading.arrow:SetTexCoord(0, 0.5625, 0, 1)
            end
        end
    end
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

function RosterUI.Refresh()
    if not view or not view:IsVisible() then return end
    local total = Gather()
    FillHeader(total)
    FillClasses()
    FillHeadings()
    view.online:SetOn(onlineOnly)
    view.near:SetOn(nearOnly)
    view.alts:SetOn(ns.settings.groupAlts == true)
    view.addons:Select(addonFilter)

    if not ns.GuildName() then
        list:SetEmptyText("You're not in a guild.")
    elseif total == 0 then
        list:SetEmptyText("Waiting for the game to send the guild roster...")
    else
        list:SetEmptyText("Nobody matches.")
    end
    list:SetItems(shown)
end

local function Changed()
    list.offset = 0
    RosterUI.Refresh()
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------

local function NewClassButton(parent, index)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(20, 20)
    local edge = button:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    edge:SetColorTexture(0, 0, 0, 1)
    button.edge = edge
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
    icon:SetTexture(CLASS_ICONS)
    button.icon = icon
    local glow = button:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    glow:SetColorTexture(1, 1, 1, 0.18)
    button:SetScript("OnClick", function(self)
        Skin.Sound()
        classFilter = classFilter ~= self.class and self.class or nil
        Changed()
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(ns.ProfileUI.ClassName(self.class) or "Class", 1, 1, 1)
        GameTooltip:AddLine(classFilter == self.class and "Click to show every class again" or "Click to show only this class", 1, 0.82, 0)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:Hide()
    classButtons[index] = button
    return button
end

local function NewLinkButton(parent, index)
    local button = Skin.Button(parent, "Link", nil, 22, function(self)
        if self.link then ns.MemberMenu.Copy(self.link.label, self.link.url) end
    end)
    -- Hooked, not set: the game's button has hover scripts of its own.
    button:HookScript("OnEnter", function(self)
        if not self.link then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:SetText(self.link.label, 1, 0.82, 0)
        GameTooltip:AddLine(self.link.url, 1, 1, 1, true)
        GameTooltip:AddLine(self.link.from == "motd" and "From the message of the day." or "From the guild info.", 0.6, 0.6, 0.6)
        GameTooltip:AddLine("Click to copy the address: the game can't open a browser.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    button:HookScript("OnLeave", function() GameTooltip:Hide() end)
    button:Hide()
    linkButtons[index] = button
    return button
end

local function NewHeading(parent, column)
    local heading = CreateFrame("Button", nil, parent)
    heading:SetSize(column.width, HEAD_H)
    heading:SetPoint("LEFT", parent, "LEFT", column.x, 0)
    heading.column = column
    local text = heading:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("LEFT", heading, "LEFT", 0, 0)
    text:SetText(column.label)
    heading.text = text
    local arrow = heading:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(9, 8)
    arrow:SetPoint("LEFT", text, "RIGHT", 3, -1)
    arrow:SetTexture(SORT_ARROW)
    arrow:Hide()
    heading.arrow = arrow
    if column.sort ~= false then
        heading:SetScript("OnClick", function()
            Skin.Sound()
            if sortKey == column.key then
                sortReversed = not sortReversed
            else
                sortKey, sortReversed = column.key, false
            end
            Changed()
        end)
        heading:SetScript("OnEnter", function() text:SetTextColor(1, 1, 1) end)
        heading:SetScript("OnLeave", function() FillHeadings() end)
    end
    headings[#headings + 1] = heading
    return heading
end

-- `parent` is the window's content area; the page fills it.
function RosterUI.Build(parent)
    view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints(parent)
    view:Hide()

    -- The guild card: crest, name, counts, message of the day, links. The page has no
    -- sub-pages, so no tab strip above it.
    local header = Skin.Card(view)
    header:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
    header:SetHeight(HEADER_H)
    view.header = header

    local crest = CreateFrame("Frame", nil, header)
    crest:SetSize(CREST, CREST)
    crest:SetPoint("LEFT", header, "LEFT", 12, 0)
    -- The guild's banner, as on the Guild & Communities list: a shield in the tabard's
    -- colour with its border, and the emblem on it. The game tints all three. A client
    -- without the banner's artwork gets a coloured square with a rim instead.
    local rim, back, emblem
    if AtlasInfo(BANNER_BACK) and AtlasInfo(BANNER_BORDER) then
        back = crest:CreateTexture(nil, "BACKGROUND")
        back:SetAtlas(BANNER_BACK)
        back:SetSize(math.floor(CREST * BANNER_WIDTH + 0.5), CREST)
        back:SetPoint("CENTER", crest, "CENTER", 0, 0)
        emblem = crest:CreateTexture(nil, "ARTWORK")
        emblem:SetSize(CREST * BANNER_EMBLEM_W, CREST * BANNER_EMBLEM_H)
        emblem:SetPoint("CENTER", crest, "CENTER", 0, CREST * BANNER_LIFT)
        rim = crest:CreateTexture(nil, "OVERLAY")
        rim:SetAtlas(BANNER_BORDER)
        rim:SetAllPoints(back)
        crest.banner = true
    else
        rim = crest:CreateTexture(nil, "BACKGROUND")
        rim:SetAllPoints()
        rim:SetTexture("Interface\\Buttons\\WHITE8x8")
        back = crest:CreateTexture(nil, "BORDER")
        back:SetPoint("TOPLEFT", crest, "TOPLEFT", 2, -2)
        back:SetPoint("BOTTOMRIGHT", crest, "BOTTOMRIGHT", -2, 2)
        back:SetTexture("Interface\\Buttons\\WHITE8x8")
        emblem = crest:CreateTexture(nil, "ARTWORK")
        emblem:SetPoint("TOPLEFT", crest, "TOPLEFT", 4, -4)
        emblem:SetPoint("BOTTOMRIGHT", crest, "BOTTOMRIGHT", -4, 4)
    end
    local plain = Skin.Icon(crest, CREST)
    plain:SetPoint("CENTER", crest, "CENTER", 0, 0)
    plain:SetIcon(ns.ICON)
    crest.rim, crest.back, crest.emblem, crest.plain = rim, back, emblem, plain
    view.crest = crest

    local guildName = header:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    guildName:SetPoint("TOPLEFT", crest, "TOPRIGHT", 14, -1)
    view.guildName = guildName
    local counts = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    counts:SetPoint("TOPLEFT", guildName, "BOTTOMLEFT", 0, -5)
    counts:SetTextColor(0.8, 0.8, 0.8)
    view.counts = counts
    local motd = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    motd:SetPoint("TOPLEFT", counts, "BOTTOMLEFT", 0, -6)
    motd:SetPoint("RIGHT", header, "RIGHT", -12, 0)
    motd:SetJustifyH("LEFT")
    motd:SetJustifyV("TOP")
    motd:SetHeight(24)
    if motd.SetMaxLines then motd:SetMaxLines(2) end
    motd:SetTextColor(0.9, 0.85, 0.7)
    view.motd = motd
    -- The whole message, for when two lines aren't enough.
    local motdHover = CreateFrame("Frame", nil, header)
    motdHover:SetAllPoints(motd)
    motdHover:EnableMouse(true)
    motdHover:SetScript("OnEnter", function(self)
        local text = ns.Members.Motd()
        if text == "" then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Message of the day", 1, 0.82, 0)
        GameTooltip:AddLine(text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    motdHover:SetScript("OnLeave", function() GameTooltip:Hide() end)

    for i = 1, MAX_LINKS do NewLinkButton(header, i) end
    local noLinks = CreateFrame("Frame", nil, header)
    noLinks:SetSize(70, 16)
    noLinks:SetPoint("TOPRIGHT", header, "TOPRIGHT", -12, -14)
    noLinks:EnableMouse(true)
    local noLinksText = noLinks:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    noLinksText:SetPoint("RIGHT", noLinks, "RIGHT", 0, 0)
    noLinksText:SetText("No links yet")
    noLinks:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:SetText("Guild links", 1, 0.82, 0)
        GameTooltip:AddLine("An officer can add lines like these to the guild info, and everyone with Guild Tales gets a button for each:", 1, 1, 1, true)
        GameTooltip:AddLine("GT discord: https://discord.gg/...", 0.31, 0.76, 0.97)
        GameTooltip:AddLine("GT softres: https://...", 0.31, 0.76, 0.97)
        GameTooltip:AddLine("GT addon: https://...", 0.31, 0.76, 0.97)
        GameTooltip:AddLine("A web address in the message of the day is picked up too.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    noLinks:SetScript("OnLeave", function() GameTooltip:Hide() end)
    view.noLinks = noLinks

    -- Search and filters.
    local box = Skin.Search(view, 160, function(text)
        text = text:match("^%s*(.-)%s*$") or ""
        if text == search then return end
        search = text
        Changed()
    end, "Search roster")
    box:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 6, -10)
    view.search = box

    local previous
    for i = 1, MAX_CLASSES do
        local button = NewClassButton(view, i)
        if previous then
            button:SetPoint("LEFT", previous, "RIGHT", 3, 0)
        else
            button:SetPoint("LEFT", box, "RIGHT", 12, 0)
        end
        previous = button
    end

    local online = Skin.NewChip(view, "Online", function()
        onlineOnly = not onlineOnly
        Changed()
    end)
    view.online = online
    local near = Skin.NewChip(view, "Near my level", function()
        nearOnly = not nearOnly
        Changed()
    end)
    near:SetPoint("LEFT", online, "RIGHT", 6, 0)
    Skin.Tip(near, "Near my level", function()
        return "Members within " .. (ns.settings.nearLevels or 5) .. " levels of you, nearest first. Settings changes the range."
    end, "ANCHOR_TOP")
    view.near = near
    local alts = Skin.NewChip(view, "Alts", function()
        ns.settings.groupAlts = not ns.settings.groupAlts
        Changed()
    end)
    alts:SetPoint("LEFT", near, "RIGHT", 6, 0)
    Skin.Tip(alts, "Group alts", "Lists each alt right under its main. Guild Tales knows an alt from a main picked in Settings, or from a guild note like \"alt of Name\".", "ANCHOR_TOP")
    view.alts = alts

    local addons = Skin.Segmented(view, ADDON_FILTERS, function(key)
        addonFilter = key
        Changed()
    end)
    addons:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, -8)
    view.addons = addons

    -- The list, under its column headings.
    local card = Skin.Card(view)
    card:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -40)
    card:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)

    local head = CreateFrame("Frame", nil, card)
    head:SetHeight(HEAD_H)
    head:SetPoint("TOPLEFT", card, "TOPLEFT", 5, -5)
    head:SetPoint("TOPRIGHT", card, "TOPRIGHT", -5, -5)
    for _, column in ipairs(COLUMNS) do NewHeading(head, column) end
    local rule = Skin.Divider(card)
    rule:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, 0)
    rule:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", 0, 0)

    list = Skin.List(card, ROW_H, NewRow, FillRow)
    list:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    list:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -5, 5)

    view:SetScript("OnShow", function()
        ns.Members.Refresh() -- ask the game for a fresh roster; the answer redraws the page
        RosterUI.Refresh()
    end)
    return view
end

ns.Members.OnChange(function() RosterUI.Refresh() end)
