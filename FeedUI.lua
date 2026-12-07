-- The Daily Catch page: a search box and filters, a strip of numbers about the guild's
-- week, and the tales themselves, newest first under a heading for each day. The tale
-- rows are shared with the Fish Tales tab on the Guild & Communities window.
local ADDON, ns = ...

local FeedUI = {}
ns.FeedUI = FeedUI

local Skin = ns.Skin

local ROW_H = 44
local DAY_H = 30    -- a day's heading in the list
local STRIP_H = 58  -- the strip of numbers

local KINDS = {
    { label = "All" },
    { label = "Loot", key = "loot" },
    { label = "Levels", key = "level" },
    { label = "Professions", key = "prof" },
    { label = "Legacy", key = "legacy" },
}
local LOOT = {
    { label = "Rare and better", key = 3 },
    { label = "Epic and better", key = 4 },
}

-- What the search box looks through.
local SEARCHED = { "who", "name", "prof" }

local view, list
local items = {}   -- what the list shows: { header =, count = } or { tale =, stripe =, clock = }
local filterKind = nil
local search = ""
local ticker

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local function RowEnter(row)
    local tale = row.tale
    if not tale then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    local shown = false
    if tale.kind == "loot" and tale.item then
        shown = pcall(GameTooltip.SetHyperlink, GameTooltip, tale.item)
    end
    if not shown then
        GameTooltip:SetText(tale.who, 1, 1, 1)
        GameTooltip:AddLine(ns.Feed.Describe(tale), 1, 0.82, 0, true)
    end
    GameTooltip:AddLine(date("%A %H:%M", tale.t or 0), 0.6, 0.6, 0.6)
    if type(tale.cheers) == "table" and #tale.cheers > 0 then
        GameTooltip:AddLine("Nice catch from " .. table.concat(tale.cheers, ", "), 0.31, 0.76, 0.97, true)
    end
    if tale.test then GameTooltip:AddLine("A test tale: it goes away at your next reload.", 0.5, 0.5, 0.5, true) end
    GameTooltip:AddLine(ns.Mod.IsOfficer() and not tale.sample and not tale.test and "Right-click to remove for everyone" or "Right-click to remove", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local function RowLeave()
    GameTooltip:Hide()
end

-- Right-click a tale to take it out of your feed, for good. Officers take it out of
-- everyone's feed instead.
local function AskRemove(tale)
    local officer = ns.Mod.IsOfficer() and not tale.sample and not tale.test
    if not (StaticPopupDialogs and StaticPopup_Show) then
        if officer then ns.Mod.RemoveTale(tale) else ns.Feed.Remove(tale.id) end
        return
    end
    if officer then
        if not StaticPopupDialogs.FISHTALES_MOD_REMOVE_TALE then
            StaticPopupDialogs.FISHTALES_MOD_REMOVE_TALE = {
                text = "Remove this tale for the whole guild?\n\n%s\n\nEveryone's Fish Tales drops it and won't take it back. The moderation log (/ft mod log) records that you did it.",
                button1 = "Remove for everyone",
                button2 = CANCEL or "Cancel",
                OnAccept = function(_, t) ns.Mod.RemoveTale(t) end,
                timeout = 0,
                whileDead = true,
                hideOnEscape = true,
            }
        end
        StaticPopup_Show("FISHTALES_MOD_REMOVE_TALE", ns.Feed.Line(tale), nil, tale)
        return
    end
    if not StaticPopupDialogs.FISHTALES_REMOVE_TALE then
        StaticPopupDialogs.FISHTALES_REMOVE_TALE = {
            text = "Remove this tale from your Daily Catch?\n\n%s\n\nIt won't come back when you sync. Guildmates keep their own copy.",
            button1 = YES or "Yes",
            button2 = NO or "No",
            OnAccept = function(_, id) ns.Feed.Remove(id) end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
        }
    end
    StaticPopup_Show("FISHTALES_REMOVE_TALE", ns.Feed.Line(tale), nil, tale.id)
end

-- Shift-click a loot tale to put the item link in an open chat box.
local function RowClick(row, button)
    local tale = row.tale
    if not tale then return end
    if button == "RightButton" then
        if tale.id then AskRemove(tale) end
        return
    end
    if not (tale.kind == "loot" and IsShiftKeyDown and IsShiftKeyDown()) then return end
    local link = ns.Feed.ItemLink(tale)
    if ChatFrameUtil and ChatFrameUtil.InsertLink then
        pcall(ChatFrameUtil.InsertLink, link)
    elseif ChatEdit_InsertLink then
        pcall(ChatEdit_InsertLink, link)
    end
end

-- A row for one tale. Whoever makes it sets its height and anchors it.
local function NewRow(parent, index)
    local row = CreateFrame("Button", nil, parent)

    if index % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.03)
    end
    Skin.RowHighlight(row)

    local icon = Skin.Icon(row, 34)
    icon:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.icon = icon

    -- "Nice catch!" on other people's tales.
    local cheer = Skin.NewChip(row, "Nice catch!", function()
        if row.tale then ns.Comms.Cheer(row.tale) end
    end)
    cheer:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.cheer = cheer

    local line = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    line:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
    line:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    line:SetJustifyH("LEFT")
    line:SetWordWrap(false)
    row.line = line

    local when = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    when:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 10, 3)
    when:SetJustifyH("LEFT")
    row.when = when

    row:SetScript("OnEnter", RowEnter)
    row:SetScript("OnLeave", RowLeave)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", RowClick)
    return row
end

-- `clock` shows the time of day ("21:14") instead of how long ago, for tales listed
-- under a day's heading.
local function FillRow(row, tale, clock)
    row.tale = tale
    row.icon:SetIcon(ns.Feed.Icon(tale))
    -- Loot gets its quality colour around the icon, as in your bags.
    local quality = tale.kind == "loot" and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[tale.q or 1]
    if quality then
        row.icon:SetEdge(quality.r, quality.g, quality.b)
    else
        row.icon:SetEdge()
    end
    row.line:SetText(ns.Feed.Line(tale))

    local when = clock and date("%H:%M", tale.t or 0) or ns.Feed.Ago(tale.t)
    if tale.own then when = when .. "  -  you" end
    if tale.test then when = when .. "  -  test" end
    local cheers = type(tale.cheers) == "table" and #tale.cheers or 0
    if cheers > 0 then
        when = when .. "  -  " .. cheers .. (cheers == 1 and " nice catch" or " nice catches")
    end
    row.when:SetText(when)

    if tale.own then
        row.cheer:Hide()
        row.line:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    else
        local done = ns.Feed.HasCheered(tale, ns.player.name)
        row.cheer:SetLabel(done and "Cheered" or "Nice catch!")
        row.cheer:SetMuted(done)
        row.cheer:Show()
        row.line:SetPoint("RIGHT", row.cheer, "LEFT", -8, 0)
    end
    row:Show()
end

FeedUI.ROW_H = ROW_H
FeedUI.NewRow = NewRow
FeedUI.FillRow = FillRow

---------------------------------------------------------------------------
-- The list: tales under a heading for each day
---------------------------------------------------------------------------

local function DayKey(t)
    return date("%Y%m%d", t or 0)
end

local function DayName(key, t, today, yesterday)
    if key == today then return "Today" end
    if key == yesterday then return "Yesterday" end
    return date("%A, %d %B", t or 0)
end

local function Matches(tale, needle)
    if not needle then return true end
    for i = 1, #SEARCHED do
        local value = tale[SEARCHED[i]]
        if type(value) == "string" and value:lower():find(needle, 1, true) then return true end
    end
    if tale.kind == "level" and ("level " .. tostring(tale.level)):find(needle, 1, true) then return true end
    return false
end

-- Fills `items` from the feed; returns how many tales are in it.
local function Gather()
    wipe(items)
    local needle = search ~= "" and search:lower() or nil
    local today, yesterday = DayKey(time()), DayKey(time() - 86400)
    local feed = ns.db.feed
    local lastDay, heading
    local tales = 0
    for i = 1, #feed do
        local tale = feed[i]
        if ns.Feed.Visible(tale, filterKind) and Matches(tale, needle) then
            local day = DayKey(tale.t)
            if day ~= lastDay then
                lastDay = day
                heading = { header = DayName(day, tale.t, today, yesterday), count = 0 }
                items[#items + 1] = heading
            end
            heading.count = heading.count + 1
            items[#items + 1] = { tale = tale, stripe = heading.count % 2 == 0, clock = day ~= today }
            tales = tales + 1
        end
    end
    return tales
end

local function ItemHeight(item)
    return item.header and DAY_H or ROW_H
end

-- One slot in the list: it can show a day's heading or a tale.
local function NewSlot(parent)
    local slot = CreateFrame("Frame", nil, parent)

    local stripe = slot:CreateTexture(nil, "BACKGROUND")
    stripe:SetAllPoints()
    stripe:SetColorTexture(1, 1, 1, 0.03)
    slot.stripe = stripe

    local taleRow = NewRow(slot, 1)
    taleRow:SetAllPoints(slot)
    slot.taleRow = taleRow

    local day = slot:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    day:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 6, 8)
    slot.day = day
    local dayCount = slot:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dayCount:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -8, 8)
    slot.dayCount = dayCount
    local rule = Skin.Divider(slot)
    rule:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 2, 3)
    rule:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -2, 3)
    slot.rule = rule
    return slot
end

local function FillSlot(slot, item)
    local heading = item.header ~= nil
    slot.day:SetShown(heading)
    slot.dayCount:SetShown(heading)
    slot.rule:SetShown(heading)
    if heading then
        slot.stripe:Hide()
        slot.taleRow.tale = nil
        slot.taleRow:Hide()
        slot.day:SetText(item.header)
        slot.dayCount:SetText(item.count == 1 and "1 tale" or (item.count .. " tales"))
    else
        slot.stripe:SetShown(item.stripe)
        FillRow(slot.taleRow, item.tale, item.clock)
    end
end

---------------------------------------------------------------------------
-- The strip of numbers
---------------------------------------------------------------------------

local function NewStat(parent, label)
    local stat = CreateFrame("Frame", nil, parent)
    local value = stat:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    if GameFontHighlightHuge then value:SetFontObject(GameFontHighlightHuge) end
    value:SetPoint("TOP", stat, "TOP", 0, -10)
    value:SetWordWrap(false)
    stat.value = value
    local text = stat:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    text:SetPoint("BOTTOM", stat, "BOTTOM", 0, 10)
    text:SetText(label)
    return stat
end

local function FillStats()
    local today = DayKey(time())
    local week = ns.Stats.Week()
    local talesToday, cheers = 0, 0
    local feed = ns.db.feed
    for i = 1, #feed do
        local tale = feed[i]
        if ns.Feed.Visible(tale, nil) then
            if DayKey(tale.t) == today then talesToday = talesToday + 1 end
            if type(tale.cheers) == "table" and ns.Stats.Week(tale.t) == week then
                cheers = cheers + #tale.cheers
            end
        end
    end
    local stats = view.stats
    stats[1].value:SetText(talesToday)
    stats[2].value:SetText(ns.GuildName() and (#ns.Comms.Peers() + 1) or 0)
    stats[3].value:SetText(cheers)

    -- The Master Angler board, this week.
    local top = ns.Stats.Board(ns.Stats.BOARDS[1], true)[1]
    if top then
        stats[4].value:SetText("|c" .. ns.ClassHex(top.class) .. top.name .. "|r")
    else
        stats[4].value:SetText("|cff808080Nobody yet|r")
    end
    stats[4].top = top
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

function FeedUI.Refresh()
    if not view or not view:IsVisible() then return end

    local tales = Gather()
    if tales == 0 and (search ~= "" or filterKind) then
        list:SetEmptyText("No tales match.")
    else
        list:SetEmptyText("No tales yet. Cast a line!\n\nWhen you or a guildmate running Fish Tales lands rare loot, levels up, hits a profession milestone or earns a Legacy point, the story shows up here.")
    end
    list:SetItems(items)
    FillStats()

    view.kinds:Select(filterKind)
    view.loot:Select((ns.settings.minLoot or 3) >= 4 and 4 or 3)
    view.count:SetText(tales == 1 and "1 tale" or (tales .. " tales"))
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------

-- Fills `parent`, the window's content area.
function FeedUI.Build(parent)
    view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints(parent)
    view:Hide()

    local tabs = Skin.PageTabs(view)
    tabs:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
    tabs:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
    tabs:SetTabs({ { key = "feed", label = "Feed" } })

    -- At the right end of the tab strip, clear of the stone's corner ornaments.
    local count = view:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    count:SetPoint("RIGHT", tabs, "RIGHT", -2, 0)
    view.count = count

    -- The strip of numbers, in four equal columns.
    local strip = Skin.Card(view)
    strip:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 0, -8)
    strip:SetPoint("TOPRIGHT", tabs, "BOTTOMRIGHT", 0, -8)
    strip:SetHeight(STRIP_H)
    view.stats = {
        NewStat(strip, "tales today"),
        NewStat(strip, "crew online"),
        NewStat(strip, "nice catches this week"),
        NewStat(strip, "top angler this week"),
    }
    for i = 2, #view.stats do
        local split = strip:CreateTexture(nil, "ARTWORK")
        split:SetWidth(1)
        split:SetPoint("TOPLEFT", view.stats[i], "TOPLEFT", 0, -10)
        split:SetPoint("BOTTOMLEFT", view.stats[i], "BOTTOMLEFT", 0, 10)
        split:SetColorTexture(1, 1, 1, 0.10)
    end
    local function PlaceStats(_, width)
        if type(width) ~= "number" or width <= 0 then return end
        local column = width / #view.stats
        for i, stat in ipairs(view.stats) do
            stat:ClearAllPoints()
            stat:SetPoint("TOPLEFT", strip, "TOPLEFT", (i - 1) * column, 0)
            stat:SetSize(column, STRIP_H)
            stat.value:SetWidth(column - 16)
        end
    end
    PlaceStats(strip, 868)
    strip:SetScript("OnSizeChanged", PlaceStats)
    view.stats[4]:EnableMouse(true)
    view.stats[4]:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Master Angler", 1, 0.82, 0)
        if self.top then
            GameTooltip:AddLine(self.top.name .. " has caught " .. self.top.value .. " fish this week.", 1, 1, 1, true)
        else
            GameTooltip:AddLine("Nobody has caught a fish yet this week.", 1, 1, 1, true)
        end
        GameTooltip:AddLine("The Trophies tab has every board.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    view.stats[4]:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Search and filters.
    local box = Skin.Search(view, 170, function(text)
        text = text:match("^%s*(.-)%s*$") or ""
        if text == search then return end
        search = text
        list.offset = 0
        FeedUI.Refresh()
    end, "Search tales")
    box:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", 6, -10)

    local kinds = Skin.Segmented(view, KINDS, function(kind)
        filterKind = kind
        list.offset = 0
        FeedUI.Refresh()
    end)
    kinds:SetPoint("LEFT", box, "RIGHT", 12, 0)
    view.kinds = kinds

    local loot = Skin.Segmented(view, LOOT, function(quality)
        ns.settings.minLoot = quality
        list.offset = 0
        FeedUI.Refresh()
    end)
    loot:SetPoint("TOPRIGHT", strip, "BOTTOMRIGHT", 0, -8)
    view.loot = loot
    local lootLabel = view:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    lootLabel:SetPoint("RIGHT", loot, "LEFT", -8, 0)
    lootLabel:SetText("Loot shown")

    local card = Skin.Card(view)
    card:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", 0, -40)
    card:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)

    list = Skin.List(card, ROW_H, NewSlot, FillSlot, ItemHeight)
    list:SetPoint("TOPLEFT", card, "TOPLEFT", 5, -5)
    list:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -5, 5)
    list.isHeading = function(item) return item.header ~= nil end

    view:SetScript("OnShow", function()
        list.offset = 0
        ns.Minimap.ClearUnread()
        FeedUI.Refresh()
        -- Keeps the "5m ago" labels honest while the page sits open.
        if not ticker and C_Timer and C_Timer.NewTicker then
            ticker = C_Timer.NewTicker(30, FeedUI.Refresh)
        end
    end)
    view:SetScript("OnHide", function()
        if ticker then
            ticker:Cancel()
            ticker = nil
        end
    end)
    return view
end

ns.Feed.OnChange(function() FeedUI.Refresh() end)
ns.Stats.OnChange(function() FeedUI.Refresh() end)
ns.Crew.OnChange(function() FeedUI.Refresh() end)
