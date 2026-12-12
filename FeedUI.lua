-- The Daily Catch page: a search box and filters, a strip of numbers about the guild's
-- week, and the tales themselves, newest first under a heading for each day. Its Feed
-- tab lists what members did; its Guild tab lists news about the guild (joins, leaves,
-- promotions, returns) in the same rows. The tale
-- rows are shared with the Guild Tales tab on the Guild & Communities window. After a
-- login where the roster had changed, a "While you were away" panel sits above the
-- list until it is closed (Lookout.lua gathers what goes in it). It sums up the guild
-- news; level-ups from that time are in the Feed tab's list, under their own heading.
local ADDON, ns = ...

local FeedUI = {}
ns.FeedUI = FeedUI

local Skin = ns.Skin

local ROW_H = 44
local DAY_H = 30    -- a day's heading in the list
local AWAY_HEAD_H = 30  -- the away panel's title row
local AWAY_LINE_H = 18  -- one kind of change in the away panel
local AWAY_LINES = 4    -- joined, left, changed rank, back: level-ups are in the list instead
local AWAY_INLINE = 6   -- names on a line before "and 4 more"; the tooltip has them all
local AWAY_TIP = 30     -- and the most a tooltip lists
local BUNDLE_TIP = 20 -- how many different items a bundle's tooltip names
local CHIP_GAP = 6 -- between the item preview and "+2 more"

local KINDS = {
    { label = "All" },
    { label = "Loot", key = "loot" },
    { label = "Levels", key = "level" },
    { label = "Professions", key = "prof" },
    { label = "Legacy", key = "legacy" },
}
-- The page's tabs: members' tales, and news about the guild itself (joins, leaves,
-- promotions, returns), which Lookout.lua works out from the roster.
local PAGES = {
    { key = "feed", label = "Feed" },
    { key = "guild", label = "Guild" },
}
local LOOT = {
    { label = "Rare and better", key = 3 },
    { label = "Epic and better", key = 4 },
}

-- What the search box looks through.
local SEARCHED = { "who", "name", "prof", "rank" }

local view, list
local items = {}   -- what the list shows: { header =, count = } or { tale =, stripe =, clock = }
local page = "feed" -- which tab is showing: "feed" or "guild"
local filterKind = nil
local search = ""
local ticker

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local AWAY_HEX = "|cff8fb8de" -- a soft blue for what happened while you were away

-- Catch-up reconstructs timestamps on this computer too. date() uses the local
-- time zone for the day and clock, regardless of the realm's clock setting.
local function LocalTime(t, dayFormat)
    t = t or 0
    local day = dayFormat and date(dayFormat, t) .. " " or ""
    if ns.settings and ns.settings.feedTimeFormat == 24 then return day .. date("%H:%M", t) end

    -- Some locales leave %p empty, so supply AM and PM explicitly.
    local parts = date("*t", t)
    local hour = parts.hour % 12
    return day .. string.format("%d:%02d %s", hour == 0 and 12 or hour, parts.min, parts.hour < 12 and "AM" or "PM")
end

-- From the end of your last session to the login where `tale` was found.
-- Use dates instead of weekdays for longer absences.
function FeedUI.AwaySpan(tale, joiner)
    local from, to = tale.away or 0, tale.t or 0
    local fmt = to - from > 6 * 86400 and "%d %B" or "%A"
    return LocalTime(from, fmt) .. (joiner or " to ") .. LocalTime(to, fmt)
end

local function BundleTitle(bundle)
    return "|c" .. ns.ClassHex(bundle.class) .. bundle.who .. "|r"
        .. (bundle.crafted and " crafted " or " landed ") .. #bundle.bundle .. " items"
end

local KEY_NAMES = { SHIFT = "Shift", CTRL = "Ctrl", ALT = "Alt" }
local function ClickKey(action, fallback)
    local binding = GetModifiedClick and GetModifiedClick(action)
    if type(binding) ~= "string" or ns.IsSecret(binding) then return fallback end
    local key = binding:upper():match("^%a+") -- just the modifier, without a mouse button
    if key == "NONE" then return nil end
    return KEY_NAMES[key] or fallback
end

local function ItemClickHint(tip, bundle)
    local chat = ClickKey("CHATLINK", "Shift")
    local dress = ClickKey("DRESSUP", "Ctrl")
    if chat then tip:AddLine(chat .. "-click to link " .. (bundle and "the newest item" or "in chat"), 0.5, 0.5, 0.5) end
    if dress then tip:AddLine(dress .. "-click to try it on", 0.5, 0.5, 0.5) end
end

-- A bundle's tooltip: everything in it.
local function BundleEnter(row, bundle)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(BundleTitle(bundle), 1, 1, 1)
    local list = ns.Feed.BundleItems(bundle)
    for i = 1, math.min(#list, BUNDLE_TIP) do
        GameTooltip:AddLine(ns.Feed.ItemLink(list[i].tale) .. (list[i].count > 1 and (" x" .. list[i].count) or ""), 1, 1, 1)
    end
    if #list > BUNDLE_TIP then GameTooltip:AddLine("and " .. (#list - BUNDLE_TIP) .. " more", 0.6, 0.6, 0.6) end
    GameTooltip:AddLine(LocalTime(bundle.t, "%A"), 0.6, 0.6, 0.6)
    if #bundle.cheers > 0 then
        GameTooltip:AddLine("\"" .. ns.Members.CheerText() .. "\" from " .. table.concat(bundle.cheers, ", "), 0.31, 0.76, 0.97, true)
    end
    local open = ns.Feed.IsOpened(bundle)
    if not open then ItemClickHint(GameTooltip, bundle) end
    GameTooltip:AddLine(open and "Click to hide items" or "Click to show all items", 1, 0.82, 0)
    GameTooltip:Show()
end

local function TaleLines(tip, tale)
    if type(tale.away) == "number" then
        -- Found at login: all that's known is that it happened between the two sessions.
        tip:AddLine("Happened while you were away, some time between " .. FeedUI.AwaySpan(tale, " and "), 0.56, 0.72, 0.87, true)
    else
        tip:AddLine(LocalTime(tale.t, "%A"), 0.6, 0.6, 0.6)
    end
    if type(tale.cheers) == "table" and #tale.cheers > 0 then
        tip:AddLine("\"" .. ns.Members.CheerText() .. "\" from " .. table.concat(tale.cheers, ", "), 0.31, 0.76, 0.97, true)
    end
    if tale.test then tip:AddLine("A test tale: it goes away at your next reload.", 0.5, 0.5, 0.5, true) end
    if tale.seen then tip:AddLine("Seen on the guild roster", 0.5, 0.5, 0.5) end
    if tale.kind == "loot" and tale.item then ItemClickHint(tip) end
    if not tale.sample and not tale.test then tip:AddLine("Click for their profile", 0.5, 0.5, 0.5) end
    tip:AddLine(ns.Mod.IsOfficer() and not tale.sample and not tale.test and "Right-click to remove for everyone" or "Right-click to remove", 0.5, 0.5, 0.5)
end

local function RowEnter(row)
    local tale = row.tale
    if not tale then return end
    if tale.bundle then return BundleEnter(row, tale) end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if tale.kind == "loot" and tale.item and ns.Tooltips.ShowItem(GameTooltip, row, tale.item, function(tip)
        if row.tale == tale then TaleLines(tip, tale) end
    end, true) then
        return
    end
    GameTooltip:SetText(tale.who, 1, 1, 1)
    GameTooltip:AddLine(ns.Feed.Describe(tale), 1, 0.82, 0, true)
    TaleLines(GameTooltip, tale)
    GameTooltip:Show()
end

local function RowLeave()
    ns.Tooltips.Release(GameTooltip)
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
        if not StaticPopupDialogs.GUILDTALES_MOD_REMOVE_TALE then
            StaticPopupDialogs.GUILDTALES_MOD_REMOVE_TALE = {
                text = "Remove this tale for the whole guild?\n\n%s\n\nEveryone's Guild Tales drops it and won't take it back. The moderation log (/gt mod log) records that you did it.",
                button1 = "Remove for everyone",
                button2 = CANCEL or "Cancel",
                OnAccept = function(_, t) ns.Mod.RemoveTale(t) end,
                timeout = 0,
                whileDead = true,
                hideOnEscape = true,
            }
        end
        StaticPopup_Show("GUILDTALES_MOD_REMOVE_TALE", ns.Feed.Line(tale), nil, tale)
        return
    end
    if not StaticPopupDialogs.GUILDTALES_REMOVE_TALE then
        StaticPopupDialogs.GUILDTALES_REMOVE_TALE = {
            text = "Remove this tale from your feed?\n\n%s\n\nIt won't come back when you sync. Guildmates keep their own copy.",
            button1 = YES or "Yes",
            button2 = NO or "No",
            OnAccept = function(_, id) ns.Feed.Remove(id) end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
        }
    end
    StaticPopup_Show("GUILDTALES_REMOVE_TALE", ns.Feed.Line(tale), nil, tale.id)
end

-- Consume the shortcut even if chat is closed or the item can't be tried on.
local function ModifiedLootClick(tale)
    if tale.kind ~= "loot" or not tale.item then return false end
    -- A folded bundle shows its newest item. Once open, only its individual rows show items.
    if tale.bundle and ns.Feed.IsOpened(tale) then return false end

    local chat, dress
    if IsModifiedClick then
        chat, dress = IsModifiedClick("CHATLINK"), IsModifiedClick("DRESSUP")
    else
        chat = IsShiftKeyDown and IsShiftKeyDown()
        dress = IsControlKeyDown and IsControlKeyDown()
    end
    if not (chat or dress) then return false end

    local link = ns.Feed.ItemLink(tale)
    if HandleModifiedItemClick and pcall(HandleModifiedItemClick, link) then return true end
    if chat then
        local insert = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
        if insert then pcall(insert, link) end
    elseif DressUpLink then
        pcall(DressUpLink, link)
    end
    return true
end

local function RowClick(row, button)
    local tale = row.tale
    if not tale then return end
    if button == "LeftButton" and ModifiedLootClick(tale) then return end
    if tale.bundle then
        Skin.Sound()
        ns.Feed.ToggleBundle(tale)
        FeedUI.Refresh()
        ns.GuildTab.Refresh()
        if row.tale and row.tale.bundle then BundleEnter(row, row.tale) end
        return
    end
    if button == "RightButton" then
        if tale.id then AskRemove(tale) end
        return
    end
    -- A plain click opens the profile of whoever the tale is about.
    if not tale.sample and not tale.test then
        Skin.Sound()
        ns.ProfileUI.Show(tale.who)
    end
end

-- The row handles clicks and hover over the chip too. Only the cheer has its own action.
local function NewBundleChip(row)
    local chip = Skin.NewChip(row, "")
    chip:EnableMouse(false)
    chip:SetHeight(20)
    chip:SetOn(true)
    chip.text:SetPoint("CENTER", chip, "CENTER", 5, 0)
    local arrow = chip:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    arrow:SetSize(8, 8)
    arrow:SetPoint("RIGHT", chip.text, "LEFT", -3, 0)
    chip.arrow = arrow
    chip:Hide()
    return chip
end

-- A row for one tale. Whoever makes it sets its height and anchors it.
local function NewRow(parent, index)
    local row = CreateFrame("Button", nil, parent)

    if index % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.03)
    end
    -- A faint blue wash and a bar down the left edge mark a change found at login.
    local tint = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    tint:SetAllPoints()
    tint:SetColorTexture(0.56, 0.72, 0.87, 0.06)
    local bar = row:CreateTexture(nil, "BORDER")
    bar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -3)
    bar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 3)
    bar:SetWidth(2)
    bar:SetColorTexture(0.56, 0.72, 0.87, 0.7)
    row.awayTint = {
        SetShown = function(_, shown) tint:SetShown(shown); bar:SetShown(shown) end,
    }
    tint:Hide(); bar:Hide()
    Skin.RowHighlight(row)

    local icon = Skin.Icon(row, 34)
    icon:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.icon = icon

    -- Connect the indented items under a bundle to its icon.
    local stem = Skin.Divider(row)
    stem:SetSize(1, ROW_H)
    stem:SetPoint("LEFT", row, "LEFT", 22, 0)
    local branch = Skin.Divider(row)
    branch:SetWidth(5)
    branch:SetPoint("LEFT", stem, "RIGHT", 0, 0)
    row.stem, row.branch = stem, branch
    row.more = NewBundleChip(row)

    -- The guild's cheer ("Grats!" unless it set its own) on other people's tales.
    local cheer = Skin.NewChip(row, (ns.Members.CheerText()), function()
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

local function FillLine(row, tale, inside)
    local line, more = row.line, row.more
    local inset = 8
    more:SetShown(tale.bundle ~= nil)
    if tale.bundle then
        local open = ns.Feed.IsOpened(tale)
        line:SetText(open and BundleTitle(tale) or ns.Feed.Line(tale.bundle[1]))
        more:SetLabel(open and "Hide items" or ("+" .. (#tale.bundle - 1) .. " more"))
        more:SetWidth(more:GetWidth() + 10) -- room for the arrow
        -- The roster's sort arrow points down. Turn it right while folded.
        if open then
            more.arrow:SetTexCoord(0, 0.5625, 0, 1)
        else
            more.arrow:SetTexCoord(0.5625, 0, 0, 0, 0.5625, 1, 0, 1)
        end
        inset = inset + more:GetWidth() + CHIP_GAP
    else
        line:SetText(inside and ns.Feed.ItemLink(tale) or ns.Feed.Line(tale))
    end

    -- Reserve space before measuring so a long name clips before either button.
    if row.cheer:IsShown() then
        line:SetPoint("RIGHT", row.cheer, "LEFT", -inset, 0)
    else
        line:SetPoint("RIGHT", row, "RIGHT", -inset, 0)
    end
    if tale.bundle then
        -- Keep the chip at the limit if the client hasn't measured the text yet.
        local width = line:GetStringWidth()
        if width and width > 0 and width < line:GetWidth() then
            more:SetPoint("TOPLEFT", line, "TOPLEFT", width + CHIP_GAP, 3)
        else
            more:SetPoint("TOPLEFT", line, "TOPRIGHT", CHIP_GAP, 3)
        end
    end
end

-- `clock` shows the time of day ("9:14 PM") instead of how long ago, for tales listed
-- under a day's heading. `inside` sets the row in a little, for a tale listed under its
-- opened bundle.
local function FillRow(row, tale, clock, inside)
    row.tale = tale
    row.icon:SetPoint("LEFT", row, "LEFT", inside and 30 or 6, 0)
    row.icon:SetIcon(ns.Feed.Icon(tale))
    -- Loot gets its quality colour around the icon, as in your bags.
    local quality = tale.kind == "loot" and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[tale.q or 1]
    if quality then
        row.icon:SetEdge(quality.r, quality.g, quality.b)
    else
        row.icon:SetEdge()
    end
    row.stem:SetShown(inside == true)
    row.branch:SetShown(inside == true)

    -- A change found at login has no time of its own: it says so, in the away colour.
    local when
    if tale.away then
        when = AWAY_HEX .. "while you were away|r"
    else
        when = clock and LocalTime(tale.t) or ns.Feed.Ago(tale.t)
    end
    row.awayTint:SetShown(tale.away ~= nil)
    if tale.own then when = when .. "  -  you" end
    if tale.test then when = when .. "  -  test" end
    local cheers = type(tale.cheers) == "table" and #tale.cheers or 0
    if cheers > 0 then
        when = when .. "  -  " .. cheers .. (cheers == 1 and " cheer" or " cheers")
    end
    row.when:SetText(when)

    if tale.own or not ns.Feed.CanCheer(tale) then
        row.cheer:Hide()
    else
        local done = ns.Feed.HasCheered(tale, ns.player.name)
        row.cheer:SetLabel(done and "Cheered" or (ns.Members.CheerText()))
        row.cheer:SetMuted(done)
        row.cheer:Show()
    end
    FillLine(row, tale, inside)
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
    local guildPage = page == "guild"
    local found = {}
    for i = 1, #feed do
        local tale = feed[i]
        local wanted
        if guildPage then
            wanted = ns.Feed.Visible(tale, "guild")
        else
            wanted = ns.Feed.Visible(tale, filterKind) and not ns.Feed.IsGuildNews(tale)
        end
        if wanted and Matches(tale, needle) then found[#found + 1] = tale end
    end

    local shown, inside = ns.Feed.Bundle(found, true)
    for _, tale in ipairs(shown) do
        -- Changes found at login get a heading of their own instead of a day's: when
        -- each happened isn't known, only the span between the two sessions.
        local day = type(tale.away) == "number" and ("away" .. tale.away .. ":" .. (tale.t or 0)) or DayKey(tale.t)
        if day ~= lastDay then
            lastDay = day
            if type(tale.away) == "number" then
                heading = { header = "While you were away  |cff808080" .. FeedUI.AwaySpan(tale) .. "|r", count = 0, rows = 0 }
            else
                heading = { header = DayName(day, tale.t, today, yesterday), count = 0, rows = 0 }
            end
            items[#items + 1] = heading
        end
        -- The count is of tales, so a bundle counts for all of its own.
        if not inside[tale] then heading.count = heading.count + (tale.bundle and #tale.bundle or 1) end
        heading.rows = heading.rows + 1
        items[#items + 1] = { tale = tale, stripe = heading.rows % 2 == 0, clock = DayKey(tale.t) ~= today, inside = inside[tale] }
    end
    return #found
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
        local noun = page == "guild" and "event" or "tale"
        slot.dayCount:SetText(item.count == 1 and ("1 " .. noun) or (item.count .. " " .. noun .. "s"))
    else
        slot.stripe:SetShown(item.stripe)
        FillRow(slot.taleRow, item.tale, item.clock, item.inside)
    end
end

---------------------------------------------------------------------------
-- The strip of numbers
---------------------------------------------------------------------------

local function FillStats()
    local today = DayKey(time())
    local week = ns.Stats.Week()
    local talesToday, cheers = 0, 0
    local feed = ns.db.feed
    for i = 1, #feed do
        local tale = feed[i]
        if ns.Feed.Visible(tale, nil) and not ns.Feed.IsGuildNews(tale) then
            if DayKey(tale.t) == today and not tale.away then talesToday = talesToday + 1 end
            if type(tale.cheers) == "table" and ns.Stats.Week(tale.t) == week then
                cheers = cheers + #tale.cheers
            end
        end
    end
    local stats = view.stats
    stats[1].value:SetText(talesToday)
    stats[2].value:SetText(ns.GuildName() and (#ns.Comms.Peers() + 1) or 0)
    stats[3].value:SetText(cheers)

    -- The Storyteller board, this week: who told the most tales.
    local top = ns.Stats.Board(ns.Stats.BoardByKey("tales"), true)[1]
    if top then
        stats[4].value:SetText("|c" .. ns.ClassHex(top.class) .. top.name .. "|r")
    else
        stats[4].value:SetText("|cff808080Nobody yet|r")
    end
    stats[4].top = top
end

---------------------------------------------------------------------------
-- While you were away
---------------------------------------------------------------------------

local function AwayLineEnter(self)
    local part = self.part
    if not part then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(part.title .. " while you were away", 1, 0.82, 0)
    for i = 1, math.min(#part.items, AWAY_TIP) do
        GameTooltip:AddLine(part.items[i], 1, 1, 1)
    end
    if #part.items > AWAY_TIP then
        GameTooltip:AddLine("and " .. (#part.items - AWAY_TIP) .. " more", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

-- Shows or hides the panel, and moves the list's top edge to match.
local function FillAway()
    local panel = view.away
    local summary = ns.Lookout.Away()
    -- Level-ups stay out: the Feed tab lists them under a heading of their own. The
    -- panel is for the changes that are otherwise a click away, on the Guild tab.
    local parts = {}
    for _, part in ipairs(summary and summary.parts or {}) do
        if not part.feed then parts[#parts + 1] = part end
    end
    if #parts == 0 then
        panel:Hide()
        view.card:SetPoint("TOPLEFT", view.strip, "BOTTOMLEFT", 0, -40)
        return
    end

    local since = ""
    if type(summary.since) == "number" then
        local old = time() - summary.since > 6 * 86400
        local when = old and date("%d %B", summary.since) or LocalTime(summary.since, "%A")
        since = "  |cff808080since " .. when .. "|r"
    end
    panel.title:SetText("While you were away" .. since)

    local shown = math.min(#parts, AWAY_LINES)
    for i = 1, AWAY_LINES do
        local line = panel.lines[i]
        local part = i <= shown and parts[i] or nil
        line.part = part
        line:SetShown(part ~= nil)
        if part then
            local names = {}
            for n = 1, math.min(#part.items, AWAY_INLINE) do names[n] = part.items[n] end
            local text = table.concat(names, ", ")
            if #part.items > AWAY_INLINE then text = text .. " and " .. (#part.items - AWAY_INLINE) .. " more" end
            line.text:SetText("|cffffd100" .. part.title .. "|r  " .. text)
        end
    end
    panel:SetHeight(AWAY_HEAD_H + shown * AWAY_LINE_H + 8)
    panel:Show()
    view.card:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", 0, -8)
end

local function BuildAway(strip)
    local panel = Skin.Card(view)
    panel:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", 0, -40)
    panel:SetPoint("TOPRIGHT", strip, "BOTTOMRIGHT", 0, -40)
    panel:SetHeight(AWAY_HEAD_H + 8)
    panel:Hide()

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -10)
    panel.title = title

    local close = Skin.NewChip(panel, "Close", function()
        Skin.Sound()
        ns.Lookout.DismissAway()
    end)
    close:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -6)
    Skin.Tip(close, "Close", "/gt away brings it back, for a day.", "ANCHOR_BOTTOMLEFT")

    panel.lines = {}
    for i = 1, AWAY_LINES do
        local line = CreateFrame("Frame", nil, panel)
        line:SetHeight(AWAY_LINE_H)
        line:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -(AWAY_HEAD_H + (i - 1) * AWAY_LINE_H))
        line:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -12, -(AWAY_HEAD_H + (i - 1) * AWAY_LINE_H))
        line:EnableMouse(true)
        local text = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("LEFT", line, "LEFT", 0, 0)
        text:SetPoint("RIGHT", line, "RIGHT", 0, 0)
        text:SetJustifyH("LEFT")
        text:SetWordWrap(false)
        line.text = text
        line:SetScript("OnEnter", AwayLineEnter)
        line:SetScript("OnLeave", function() GameTooltip:Hide() end)
        line:Hide()
        panel.lines[i] = line
    end
    return panel
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

function FeedUI.Refresh()
    if not view or not view:IsVisible() then return end

    FillAway()
    local guildPage = page == "guild"
    local tales = Gather()
    if guildPage then
        if tales == 0 and search ~= "" then
            list:SetEmptyText("Nothing matches.")
        else
            list:SetEmptyText("No guild news yet.\n\nWhen someone joins or leaves the guild, is promoted, or comes back after a month or more away, it shows up here. Guild Tales reads this from the guild roster, so it covers every member, with or without the addon.")
        end
    elseif tales == 0 and (search ~= "" or filterKind) then
        list:SetEmptyText("No tales match.")
    else
        list:SetEmptyText("No tales yet. Cast a line!\n\nWhen you or a guildmate running Guild Tales lands rare loot, levels up, hits a profession milestone or earns a Legacy point, the story shows up here.")
    end
    list:SetItems(items)
    FillStats()

    -- The kind and loot filters are for tales; guild news has neither.
    view.kinds:SetShown(not guildPage)
    view.loot:SetShown(not guildPage)
    view.lootLabel:SetShown(not guildPage)
    view.kinds:Select(filterKind)
    view.loot:Select((ns.settings.minLoot or 3) >= 4 and 4 or 3)
    local noun = guildPage and "event" or "tale"
    view.count:SetText(tales == 1 and ("1 " .. noun) or (tales .. " " .. noun .. "s"))
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------

-- Fills `parent`, the window's content area.
function FeedUI.Build(parent)
    view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints(parent)
    view:Hide()

    local tabs = Skin.PageTabs(view, function(key)
        page = key
        list.offset = 0
        FeedUI.Refresh()
    end)
    tabs:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
    tabs:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
    tabs:SetTabs(PAGES, page)
    view.tabs = tabs

    -- At the right end of the tab strip, clear of the stone's corner ornaments.
    local count = view:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    count:SetPoint("RIGHT", tabs, "RIGHT", -2, 0)
    view.count = count

    local strip = Skin.StatStrip(view, { "tales today", "online with Guild Tales", "cheers this week", "top storyteller this week" })
    strip:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 0, -8)
    strip:SetPoint("TOPRIGHT", tabs, "BOTTOMRIGHT", 0, -8)
    view.strip = strip
    view.stats = strip.stats
    view.stats[4]:EnableMouse(true)
    view.stats[4]:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Storyteller", 1, 0.82, 0)
        if self.top then
            GameTooltip:AddLine(self.top.name .. " has told " .. self.top.value .. (self.top.value == 1 and " tale" or " tales") .. " this week.", 1, 1, 1, true)
        else
            GameTooltip:AddLine("Nobody has told a tale yet this week.", 1, 1, 1, true)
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
    view.box = box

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
    view.lootLabel = lootLabel

    -- The away panel takes the list's place under the filters when it shows, and the
    -- list starts below it (FillAway).
    view.away = BuildAway(strip)
    local card = Skin.Card(view)
    card:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", 0, -40)
    card:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
    view.card = card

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

-- Opens the window on the Feed tab with nothing filtered out, for whatever sent the
-- player to see something there.
function FeedUI.Open()
    ns.UI.Show()
    page, filterKind, search = "feed", nil, ""
    view.tabs:Select(page)
    view.box:SetText("")
    list.offset = 0
    ns.UI.SetView("feed")
end

ns.Feed.OnChange(function() FeedUI.Refresh() end)
ns.Stats.OnChange(function() FeedUI.Refresh() end)
ns.Crew.OnChange(function() FeedUI.Refresh() end)
ns.Lookout.OnChange(function() FeedUI.Refresh() end)
