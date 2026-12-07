-- The Crafting page: the guild's professions.
--
-- Three columns. On the left every profession someone has; pick one and the middle
-- column ranks its members by skill, highest first, while the right one lists the
-- recipes the guild knows in it and who can make each. With "All professions" picked
-- the middle column shows who is highest in each. The search box finds a recipe by its
-- name, or everything a guildmate knows by theirs. Everything comes from Crafts.lua.
local ADDON, ns = ...

local CraftUI = {}
ns.CraftUI = CraftUI

local Skin = ns.Skin

local PROF_W = 176      -- the professions column
local RANK_W = 318      -- the crafters column
local GAP = 10
local TOP = 30          -- room above the columns for the search box
local TITLE_H = 26      -- a column's heading
local ROW_H = 24
local NAMES_SHOWN = 2   -- crafters named on a recipe's row before "+3"
local MENU_MAX = 20     -- crafters offered in a recipe's whisper menu
local TIP_MAX = 12      -- lines in a tooltip's list

local GREEN, GREY = "|cff40e659", "|cff8c8c8c"

local view
local profList, rankList, recipeList
local selected      -- a profession's key, or nil for all
local focus         -- the key of a member whose line is marked: the one the page was opened for
local search = ""

local function Needle()
    return search ~= "" and search:lower() or nil
end

local function Coloured(member)
    return "|c" .. ns.ClassHex(member.class) .. member.name .. "|r"
end

local function SkillText(entry)
    if entry.max > 0 then return entry.skill .. " / " .. entry.max end
    if entry.skill > 0 then return tostring(entry.skill) end
    return "?"
end

local function Select(key)
    if key == selected then return end
    selected, focus = key, nil
    rankList.offset, recipeList.offset = 0, 0
    CraftUI.Refresh()
end

---------------------------------------------------------------------------
-- The professions column
---------------------------------------------------------------------------

local function NewProfRow(parent)
    local row = CreateFrame("Button", nil, parent)
    Skin.RowHighlight(row)
    local on = row:CreateTexture(nil, "BORDER")
    on:SetAllPoints()
    on:SetColorTexture(1, 0.82, 0, 0.14)
    row.on = on
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("LEFT", row, "LEFT", 6, 0)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.icon = icon
    local count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    count:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    count:SetJustifyH("RIGHT")
    count:SetTextColor(0.7, 0.7, 0.7)
    row.count = count
    local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    name:SetPoint("LEFT", row, "LEFT", 30, 0)
    name:SetPoint("RIGHT", count, "LEFT", -4, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    row.name = name

    row:SetScript("OnClick", function(self)
        Skin.Sound()
        Select(self.item and self.item.prof and self.item.prof.key or nil)
    end)
    row:SetScript("OnEnter", function(self)
        local prof = self.item and self.item.prof
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if not prof then
            GameTooltip:SetText("All professions", 1, 1, 1)
            GameTooltip:AddLine("Who is highest in each, and every recipe the guild knows.", 1, 0.82, 0, true)
        else
            GameTooltip:SetText(prof.name, 1, 1, 1)
            GameTooltip:AddLine(#prof.entries .. (#prof.entries == 1 and " member" or " members")
                .. (prof.recipeCount > 0 and (", " .. prof.recipeCount .. (prof.recipeCount == 1 and " recipe known" or " recipes known")) or ""), 1, 0.82, 0)
            for i = 1, math.min(3, #prof.entries) do
                local entry = prof.entries[i]
                GameTooltip:AddDoubleLine(i .. ". " .. Coloured(entry.member), SkillText(entry), 1, 1, 1, 1, 1, 1)
            end
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

local function FillProfRow(row, item)
    row.item = item
    local prof = item.prof
    row.on:SetShown((prof and prof.key or nil) == selected)
    if prof then
        row.icon:SetTexture(prof.icon)
        row.icon:Show()
        row.name:SetText(prof.name)
        row.count:SetText(#prof.entries)
    else
        row.icon:Hide()
        row.name:SetText("All professions")
        row.count:SetText("")
    end
end

---------------------------------------------------------------------------
-- The crafters column
---------------------------------------------------------------------------

-- A row is one member of the picked profession, or (with all professions shown) one
-- profession and whoever is highest in it.
local function RankEnter(row)
    local item = row.item
    if not item then return end
    local entry, member = item.entry, item.entry.member
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(Coloured(member))
    GameTooltip:AddDoubleLine(item.prof.name, SkillText(entry), 1, 0.82, 0, 1, 1, 1)
    local where = ns.ProfileUI.SeenText(member)
    if member.zone then where = where .. (member.online and " in " or ", in ") .. member.zone end
    GameTooltip:AddLine(where, 0.8, 0.8, 0.8)
    if entry.recipes then
        GameTooltip:AddLine(entry.recipes .. (entry.recipes == 1 and " recipe known" or " recipes known"), 0.8, 0.8, 0.8)
    end
    GameTooltip:AddLine(" ")
    if item.overview then
        GameTooltip:AddLine("Click for everyone with " .. item.prof.name, 0.5, 0.5, 0.5)
    else
        GameTooltip:AddLine("Click for their profile, right-click for more", 0.5, 0.5, 0.5)
        if entry.recipes then GameTooltip:AddLine("Shift-click to list what they can make", 0.5, 0.5, 0.5) end
    end
    GameTooltip:Show()
end

local function RankClick(row, button)
    local item = row.item
    if not item then return end
    Skin.Sound()
    if item.overview then
        Select(item.prof.key)
    elseif button == "RightButton" then
        ns.MemberMenu.Show(row, item.entry.name)
    elseif IsShiftKeyDown and IsShiftKeyDown() then
        view.search:SetText(item.entry.name) -- the search box lists what a named member knows
    else
        ns.ProfileUI.Show(item.entry.name)
    end
end

local function NewRankRow(parent, index)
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

    local place = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    place:SetPoint("LEFT", row, "LEFT", 4, 0)
    place:SetWidth(22)
    place:SetJustifyH("RIGHT")
    place:SetTextColor(0.7, 0.7, 0.7)
    row.place = place
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("LEFT", row, "LEFT", 6, 0)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.icon = icon
    local dot = row:CreateTexture(nil, "ARTWORK")
    dot:SetSize(6, 6)
    dot:SetPoint("LEFT", row, "LEFT", 32, 0)
    row.dot = dot

    local value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    value:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    value:SetWidth(62)
    value:SetJustifyH("RIGHT")
    row.value = value
    local bar = Skin.Bar(row, 8)
    bar:SetWidth(64)
    bar:SetPoint("RIGHT", value, "LEFT", -6, 0)
    row.bar = bar
    local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    name:SetPoint("LEFT", row, "LEFT", 44, 0)
    name:SetPoint("RIGHT", bar, "LEFT", -6, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    row.name = name

    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", RankClick)
    row:SetScript("OnEnter", RankEnter)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

local function FillRankRow(row, item)
    row.item = item
    local entry, member = item.entry, item.entry.member
    row.me:SetShown(member.isMe == true or (not item.overview and member.key == focus))
    row.place:SetShown(not item.overview)
    row.icon:SetShown(item.overview == true)
    -- The overview's line carries two names, so it gives up the bar for the room.
    row.bar:SetShown(not item.overview)
    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", row, "LEFT", 44, 0)
    row.name:SetPoint("RIGHT", item.overview and row.value or row.bar, "LEFT", -6, 0)
    if item.overview then
        row.icon:SetTexture(item.prof.icon)
        row.name:SetText("|cffffd100" .. item.prof.name .. "|r  " .. Coloured(member))
    else
        row.place:SetText(item.place)
        row.name:SetText(Coloured(member))
    end
    row.name:SetAlpha(member.online and 1 or 0.65)
    if member.online then
        row.dot:SetColorTexture(0.25, 0.90, 0.35, 1)
    else
        row.dot:SetColorTexture(0.32, 0.32, 0.32, 1)
    end
    row.bar:Fill(entry.skill, entry.max > 0 and entry.max or math.max(entry.skill, 1))
    row.bar:SetAlpha(member.online and 1 or 0.6)
    row.value:SetText((member.online and "|cffffffff" or GREY) .. SkillText(entry) .. "|r")
end

---------------------------------------------------------------------------
-- The recipes column
---------------------------------------------------------------------------

local function CrafterLine(entry)
    local member = entry.member
    return Coloured(member), (member.online and GREEN or GREY) .. SkillText(entry) .. (member.online and "" or "  offline") .. "|r"
end

local function RecipeEnter(row)
    local recipe = row.item
    if not recipe then return end
    GameTooltip:SetOwner(row, "ANCHOR_LEFT")
    GameTooltip:SetText(recipe.name, 1, 1, 1)
    GameTooltip:AddLine(recipe.prof.name, 1, 0.82, 0)
    for i = 1, math.min(TIP_MAX, #recipe.crafters) do
        local left, right = CrafterLine(recipe.crafters[i])
        GameTooltip:AddDoubleLine(left, right, 1, 1, 1, 1, 1, 1)
    end
    if #recipe.crafters > TIP_MAX then
        GameTooltip:AddLine("and " .. (#recipe.crafters - TIP_MAX) .. " more", 0.6, 0.6, 0.6)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click to whisper someone who can make it", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

-- A menu of the recipe's crafters; picking one opens a whisper to them.
local function RecipeClick(row)
    local recipe = row.item
    if not recipe then return end
    Skin.Sound()
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        -- No menus on this client: whisper the first crafter who is on.
        for _, entry in ipairs(recipe.crafters) do
            if entry.member.online and not entry.member.isMe then return ns.MemberMenu.Whisper(entry.name) end
        end
        return
    end
    local ok, err = pcall(MenuUtil.CreateContextMenu, row, function(_, root)
        root:CreateTitle(recipe.name)
        for i = 1, math.min(MENU_MAX, #recipe.crafters) do
            local entry = recipe.crafters[i]
            local member = entry.member
            local label = "Whisper " .. entry.name .. "  (" .. SkillText(entry) .. ")"
            if member.isMe then label = "You  (" .. SkillText(entry) .. ")" end
            if not member.online then label = entry.name .. "  (" .. SkillText(entry) .. ", offline)" end
            local button = root:CreateButton(label, function() ns.MemberMenu.Whisper(entry.name) end)
            if (member.isMe or not member.online) and button and button.SetEnabled then button:SetEnabled(false) end
        end
    end)
    if not ok then geterrorhandler()(err) end
end

local function NewRecipeRow(parent, index)
    local row = CreateFrame("Button", nil, parent)
    if index % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.03)
    end
    Skin.RowHighlight(row)
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", row, "LEFT", 4, 0)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.icon = icon
    local who = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    who:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    who:SetWidth(120)
    who:SetJustifyH("RIGHT")
    who:SetWordWrap(false)
    row.who = who
    local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    name:SetPoint("LEFT", row, "LEFT", 26, 0)
    name:SetPoint("RIGHT", who, "LEFT", -6, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    row.name = name

    row:SetScript("OnClick", RecipeClick)
    row:SetScript("OnEnter", RecipeEnter)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

-- "Annie, Bo +3": crafters who are on in green, the rest grey, the first few by name.
local function WhoText(recipe)
    local parts = {}
    for i = 1, math.min(NAMES_SHOWN, #recipe.crafters) do
        local member = recipe.crafters[i].member
        parts[i] = (member.online and GREEN or GREY) .. (member.name:match("^(%S+)") or member.name) .. "|r"
    end
    local text = table.concat(parts, GREY .. ", |r")
    if #recipe.crafters > NAMES_SHOWN then text = text .. GREY .. " +" .. (#recipe.crafters - NAMES_SHOWN) .. "|r" end
    return text
end

local function FillRecipeRow(row, recipe)
    row.item = recipe
    row.icon:SetTexture(recipe.prof.icon)
    row.name:SetText(recipe.name)
    row.who:SetText(WhoText(recipe))
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

function CraftUI.Refresh()
    if not view or not view:IsVisible() then return end
    local Crafts = ns.Crafts
    if selected and not Crafts.Profession(selected) then selected = nil end

    local profs = Crafts.Professions()
    local profItems = { {} } -- the first row is "All professions"
    for _, prof in ipairs(profs) do profItems[#profItems + 1] = { prof = prof } end
    profList:SetItems(profItems)

    -- The middle column: one profession's members by skill, or the highest of each.
    local rankItems = {}
    local prof = Crafts.Profession(selected)
    if prof then
        local place, lastSkill = 0, nil
        for i, entry in ipairs(prof.entries) do
            -- Members level on skill share a place.
            if entry.skill ~= lastSkill then place, lastSkill = i, entry.skill end
            rankItems[i] = { prof = prof, entry = entry, place = place }
        end
        view.rankTitle:SetText(prof.name .. "  |cffb0b0b0" .. #prof.entries .. (#prof.entries == 1 and " member, highest first" or " members, highest first") .. "|r")
    else
        for _, p in ipairs(profs) do
            if p.entries[1] then rankItems[#rankItems + 1] = { prof = p, entry = p.entries[1], overview = true } end
        end
        view.rankTitle:SetText("Highest in each profession")
    end
    rankList:SetEmptyText(ns.GuildName() and "Nobody's professions are known yet." or "You're not in a guild.")
    rankList:SetItems(rankItems)

    local needle = Needle()
    local recipes = Crafts.Recipes(selected, needle)
    local total = prof and prof.recipeCount or select(3, Crafts.Counts())
    if needle then
        view.recipeTitle:SetText("Recipes  |cffb0b0b0" .. #recipes .. " of " .. total .. "|r")
    else
        view.recipeTitle:SetText("Recipes  |cffb0b0b0" .. total .. "|r")
    end
    if total == 0 then
        recipeList:SetEmptyText(prof and ("No " .. prof.name .. " recipes are known.")
            or "No recipes are known yet. They come from the Guild Tales Companion app, shared by an officer who runs it.")
    else
        recipeList:SetEmptyText("No recipe or member matches.")
    end
    recipeList:SetItems(recipes)

    local profCount, crafters, recipeCount = Crafts.Counts()
    view.count:SetText(profCount .. (profCount == 1 and " profession, " or " professions, ") .. crafters
        .. (crafters == 1 and " member, " or " members, ") .. recipeCount .. (recipeCount == 1 and " recipe" or " recipes"))
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------

-- A card with a heading and a list under it. Returns the card, its heading and its list.
local function Column(parent, newRow, fillRow)
    local card = Skin.Card(parent)
    local title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -9)
    title:SetPoint("RIGHT", card, "RIGHT", -10, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    local rule = Skin.Divider(card)
    rule:SetPoint("TOPLEFT", card, "TOPLEFT", 5, -TITLE_H)
    rule:SetPoint("TOPRIGHT", card, "TOPRIGHT", -5, -TITLE_H)
    local list = Skin.List(card, ROW_H, newRow, fillRow)
    list:SetPoint("TOPLEFT", card, "TOPLEFT", 5, -(TITLE_H + 3))
    list:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -5, 5)
    return card, title, list
end

-- `parent` is the window's content area; the page fills it.
function CraftUI.Build(parent)
    view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints(parent)
    view:Hide()

    local box = Skin.Search(view, 220, function(text)
        text = text:match("^%s*(.-)%s*$") or ""
        if text == search then return end
        search = text
        if recipeList then recipeList.offset = 0 end
        CraftUI.Refresh()
    end, "Search recipes or a member")
    box:SetPoint("TOPLEFT", view, "TOPLEFT", 6, -2)
    view.search = box

    local count = view:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    count:SetPoint("TOPRIGHT", view, "TOPRIGHT", -4, -6)
    count:SetJustifyH("RIGHT")
    count:SetTextColor(0.8, 0.8, 0.8)
    view.count = count

    local profCard, profTitle
    profCard, profTitle, profList = Column(view, NewProfRow, FillProfRow)
    profCard:SetPoint("TOPLEFT", view, "TOPLEFT", 0, -TOP)
    profCard:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", 0, 0)
    profCard:SetWidth(PROF_W)
    profTitle:SetText("Professions")

    local rankCard
    rankCard, view.rankTitle, rankList = Column(view, NewRankRow, FillRankRow)
    rankCard:SetPoint("TOPLEFT", profCard, "TOPRIGHT", GAP, 0)
    rankCard:SetPoint("BOTTOMLEFT", profCard, "BOTTOMRIGHT", GAP, 0)
    rankCard:SetWidth(RANK_W)

    local recipeCard
    recipeCard, view.recipeTitle, recipeList = Column(view, NewRecipeRow, FillRecipeRow)
    recipeCard:SetPoint("TOPLEFT", rankCard, "TOPRIGHT", GAP, 0)
    recipeCard:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)

    view:SetScript("OnShow", function()
        ns.Members.Refresh() -- ask the game for a fresh roster; the answer redraws the page
        CraftUI.Refresh()
    end)
    return view
end

-- Opens the page on one profession ("fishing"), or on all of them.
function CraftUI.Pick(name)
    local key = type(name) == "string" and name ~= "" and name:lower() or nil
    if key and not ns.Crafts.Profession(key) then
        -- The start of a name will do: "leather" for Leatherworking.
        local found
        for _, prof in ipairs(ns.Crafts.Professions()) do
            if prof.key:sub(1, #key) == key then found = found or prof.key end
        end
        key = found
    end
    selected, focus = key, nil
    if rankList then rankList.offset, recipeList.offset = 0, 0 end
    CraftUI.Refresh()
    return key
end

-- Opens the window on one profession's ranking, from a profession shown elsewhere (the
-- roster, a profile). With `memberName`, their line is marked and scrolled into view.
function CraftUI.Open(profName, memberName)
    ns.UI.Front()
    ns.UI.SetView("crafting")
    local key = CraftUI.Pick(profName)
    local member = key and memberName and ns.Members.Get(memberName)
    if not member then return key end
    local _, _, index = ns.Crafts.Place(key, member.key)
    if index then
        focus = member.key
        rankList.offset = math.max(0, index - 5) -- a few of the members above them stay in sight
        CraftUI.Refresh()
    end
    return key
end

-- Where a member stands in a profession, in words, or nil when the directory doesn't
-- list them under it.
function CraftUI.PlaceText(profName, member)
    local place, total = ns.Crafts.Place(profName:lower(), member.key)
    if not place then return nil end
    if total == 1 then return "The only one in the guild with it" end
    if place == 1 then return "Highest of " .. total .. " in the guild" end
    return "Place " .. place .. " of " .. total .. " in the guild"
end

-- The tooltip for a profession shown on a member's row or profile, which a click
-- follows to the ranking: the skill, where that puts them, and what the click does.
function CraftUI.ProfTip(owner, member, prof, anchor)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    GameTooltip:SetText(prof.name, 1, 1, 1)
    GameTooltip:AddDoubleLine("|c" .. ns.ClassHex(member.class) .. member.name .. "|r", (prof.skill or 0) .. " / " .. (prof.max or 0), 1, 1, 1, 1, 0.82, 0)
    local place = CraftUI.PlaceText(prof.name, member)
    if place then GameTooltip:AddLine(place, 0.8, 0.8, 0.8) end
    GameTooltip:AddLine("Click for the guild's " .. prof.name .. " ranking", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

ns.Members.OnChange(function() CraftUI.Refresh() end)
