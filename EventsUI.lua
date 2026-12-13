-- The Events page: the guild's events for one month, under a heading for each day, so
-- what's coming up and when can be read at a glance. The arrows turn the month; Today
-- comes back to this one. Events.lua reads the events from the game's calendar. They
-- are made and signed up for there: a click on one opens it in the game's calendar.
local ADDON, ns = ...

local EventsUI = {}
ns.EventsUI = EventsUI

local Skin = ns.Skin
local Events = ns.Events

local ROW_H = 44
local NOTE_ROW_H = 60 -- an event with a description: one more line
local DAY_H = 30 -- a day's heading in the list
local PAST_ALPHA = 0.45
local PREV = "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up"
local NEXT = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"

local view
local list
local items = {}
local turned = 0 -- months from this one: 0 is the month it is now
local startOwed = false -- the list is still to be put at the month's start

-- The month `by` months after (or before) the given one.
local function Shift(year, month, by)
    local count = year * 12 + (month - 1) + by
    return math.floor(count / 12), count % 12 + 1
end

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------

-- "Today, Thursday 10 December", "Tomorrow, Friday 11 December", "Friday, 18 December".
local function DayTitle(heading, today)
    local weekday = Events.Weekday(heading.year, heading.month, heading.day)
    local rest = heading.day .. " " .. Events.MonthName(heading.month)
    local away = heading.dayNumber - today
    if away == 0 then return "Today, " .. weekday .. " " .. rest end
    if away == 1 then return "Tomorrow, " .. weekday .. " " .. rest end
    return weekday .. ", " .. rest
end

-- How far off a day is, for the right of its heading. Today and tomorrow say so already.
local function DayAway(heading, today)
    local away = heading.dayNumber - today
    if away > 1 then return "in " .. away .. " days" end
    if away == -1 then return "yesterday" end
    if away < -1 then return -away .. " days ago" end
    return ""
end

-- Whoever put the event on the calendar, in their class colour when they are on the roster.
local function PostedBy(event)
    if not event.by then return nil end
    local member = ns.Members.Get(event.by)
    if member then return "|c" .. ns.ClassHex(member.class) .. member.name .. "|r" end
    return ns.ShortName(event.by)
end

-- A description as the player typed it, with nothing in it the game would read as a
-- colour or a link.
local function Typed(text)
    return (text:gsub("|", "||"))
end

-- The description on one line, for a row. The tooltip has it whole.
local function Note(event)
    local text = Events.Description(event)
    if not text then return nil end
    return (Typed(text):gsub("%s+", " "))
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local function RowEnter(self)
    local event = self.event
    if not event then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(event.title, 1, 1, 1, 1, true)
    GameTooltip:AddLine(Events.Weekday(event.year, event.month, event.day) .. ", " .. event.day .. " "
        .. Events.MonthName(event.month) .. " " .. event.year .. " at " .. Events.Clock(event.hour, event.minute), 1, 0.82, 0)
    local by = PostedBy(event)
    GameTooltip:AddLine(Events.TypeLabel(event) .. (by and ("  -  posted by " .. by) or ""), 0.8, 0.8, 0.8)
    local status = Events.StatusText(event)
    if status then GameTooltip:AddLine("You: " .. status, 0.8, 0.8, 0.8) end
    local description = Events.Description(event)
    if description then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Typed(description), 1, 1, 1, true)
        GameTooltip:AddLine(" ")
    end
    GameTooltip:AddLine("Click to open it in the game's calendar.", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function RowLeave()
    GameTooltip:Hide()
end

local WHY_NOT = {
    fight = "the game's calendar can't be opened during a fight.",
    missing = "this game client has no calendar window to open.",
    gone = "that event is no longer on the calendar.",
}

local function RowClick(self)
    local event = self.event
    if not event then return end
    Skin.Sound()
    local ok, why = Events.Open(event)
    if ok then return end
    ns.Print(WHY_NOT[why] or WHY_NOT.missing)
    if why == "gone" then Events.Request(true) end
end

local function NewRow(parent)
    local row = CreateFrame("Button", nil, parent)
    Skin.RowHighlight(row)

    -- From the top, so a row with a description grows downwards.
    local icon = Skin.Icon(row, 32)
    icon:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -6)
    row.icon = icon

    local status = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    status:SetPoint("RIGHT", row, "TOPRIGHT", -10, -ROW_H / 2)
    status:SetJustifyH("RIGHT")
    row.status = status

    local title = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
    title:SetPoint("RIGHT", status, "LEFT", -10, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    row.title = title

    local when = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    when:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 10, 3)
    when:SetPoint("RIGHT", status, "LEFT", -10, 0)
    when:SetJustifyH("LEFT")
    when:SetWordWrap(false)
    row.when = when

    local note = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", when, "BOTTOMLEFT", 0, -5)
    note:SetPoint("RIGHT", row, "RIGHT", -10, 0)
    note:SetJustifyH("LEFT")
    note:SetWordWrap(false)
    note:SetTextColor(0.8, 0.8, 0.8)
    row.note = note

    row:SetScript("OnEnter", RowEnter)
    row:SetScript("OnLeave", RowLeave)
    row:SetScript("OnClick", RowClick)
    return row
end

local function FillRow(row, event, past, note)
    row.event = event
    row.note:SetText(note or "")
    row.note:SetShown(note ~= nil)
    row.icon:SetIcon(Events.Icon(event))
    row.title:SetText(event.title)
    local when = "|cffffffff" .. Events.Clock(event.hour, event.minute) .. "|r  -  " .. Events.TypeLabel(event)
    local by = PostedBy(event)
    if by then when = when .. "  -  posted by " .. by end
    row.when:SetText(when)
    row.status:SetText(Events.StatusText(event) or "")
    row:SetAlpha(past and PAST_ALPHA or 1)
    row:Show()
end

-- One slot in the list: it can show a day's heading or an event.
local function NewSlot(parent)
    local slot = CreateFrame("Frame", nil, parent)

    local stripe = slot:CreateTexture(nil, "BACKGROUND")
    stripe:SetAllPoints()
    stripe:SetColorTexture(1, 1, 1, 0.03)
    slot.stripe = stripe

    local row = NewRow(slot)
    row:SetAllPoints(slot)
    slot.row = row

    local day = slot:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    day:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 6, 8)
    slot.day = day
    local away = slot:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    away:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -8, 8)
    slot.away = away
    local rule = Skin.Divider(slot)
    rule:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 2, 3)
    rule:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -2, 3)
    slot.rule = rule
    return slot
end

local function FillSlot(slot, item)
    local heading = item.heading == true
    slot.day:SetShown(heading)
    slot.away:SetShown(heading)
    slot.rule:SetShown(heading)
    if heading then
        slot.stripe:Hide()
        slot.row.event = nil
        slot.row:Hide()
        slot.day:SetText(item.title)
        slot.away:SetText(item.away)
        local alpha = item.past and PAST_ALPHA or 1
        slot.day:SetAlpha(alpha)
        slot.away:SetAlpha(alpha)
    else
        slot.stripe:SetShown(item.stripe)
        FillRow(slot.row, item.event, item.past, item.note)
    end
end

local function ItemHeight(item)
    if item.heading then return DAY_H end
    return item.note and NOTE_ROW_H or ROW_H
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

-- Fills `items` with the month's events under a heading for each day. Returns the
-- place in the list of the first day that isn't over yet, if there is one.
local function Gather(events, today)
    wipe(items)
    local heading, upcoming
    for i = 1, #events do
        local event = events[i]
        if not heading or heading.dayNumber ~= event.dayNumber then
            heading = {
                heading = true, count = 0, past = event.dayNumber < today,
                year = event.year, month = event.month, day = event.day, dayNumber = event.dayNumber,
            }
            heading.title = DayTitle(heading, today)
            heading.away = DayAway(heading, today)
            items[#items + 1] = heading
            if not upcoming and not heading.past then upcoming = #items end
        end
        heading.count = heading.count + 1
        items[#items + 1] = { event = event, stripe = heading.count % 2 == 0, past = heading.past, note = Note(event) }
    end
    return upcoming
end

local function EmptyText(year, month, ready)
    if not Events.Supported() then return "This game client has no calendar that addons can read." end
    if not ns.InGuild() then return "Join a guild to see its events." end
    if Events.Waiting() then return "Asking the game for its calendar..." end
    if not ready then return "The game's calendar isn't available yet. Reopen Events to try again." end
    return "No guild events in " .. Events.MonthName(month) .. " " .. year .. ".\n\n"
        .. "Events made for the guild in the game's calendar show up here."
end

local function Dim(button, off)
    if off then button:Disable() else button:Enable() end
    button:SetAlpha(off and 0.35 or 1)
    if button.icon.SetDesaturated then button.icon:SetDesaturated(off) end
end

-- `toStart` puts the list where the month begins: at the first day still to come for
-- this month (earlier days stay above it, a scroll away), at the top for any other.
-- When the game's calendar hasn't arrived yet, that waits until it has.
function EventsUI.Refresh(toStart)
    if not view or not view:IsVisible() then return end
    local now = Events.Now()
    local today = Events.DayNumber(now.year, now.month, now.day)
    local year, month = Shift(now.year, now.month, turned)

    view.month:SetText(Events.MonthName(month) .. " " .. year)
    Dim(view.back, turned <= -Events.MONTHS_BACK)
    Dim(view.ahead, turned >= Events.MONTHS_AHEAD)

    local events, ready = Events.Month(year, month, toStart)
    local upcoming = Gather(events, today)
    Events.Want(events, toStart) -- their descriptions; each one that comes in refreshes the page
    list:SetEmptyText(EmptyText(year, month, ready))
    if toStart then startOwed = true end
    if startOwed and (#items > 0 or ready) then
        startOwed = false
        list.offset = upcoming and (upcoming - 1) or 0
    end
    list:SetItems(items)
end

local function Turn(to)
    turned = math.max(-Events.MONTHS_BACK, math.min(Events.MONTHS_AHEAD, to))
    EventsUI.Refresh(true)
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------

-- `parent` is the window's content area; the page fills it.
function EventsUI.Build(parent)
    view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints(parent)
    view:Hide()

    -- The month and the buttons that turn it. The page has no sub-pages, so no tab strip.
    local today = Skin.Button(view, "Today", nil, 22, function()
        Skin.Sound()
        Turn(0)
    end)
    today:SetPoint("TOPLEFT", view, "TOPLEFT", 0, -2)
    Skin.Tip(today, "Today", "Back to this month, at the next day with an event.")

    local back = Skin.IconButton(view, 26, PREV, function()
        Skin.Sound()
        Turn(turned - 1)
    end)
    back:SetPoint("LEFT", today, "RIGHT", 10, 0)
    view.back = back
    local ahead = Skin.IconButton(view, 26, NEXT, function()
        Skin.Sound()
        Turn(turned + 1)
    end)
    ahead:SetPoint("LEFT", back, "RIGHT", 2, 0)
    view.ahead = ahead

    local month = view:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    month:SetPoint("LEFT", ahead, "RIGHT", 10, 0)
    view.month = month

    local calendar = Skin.Button(view, "Open calendar", nil, 22, function()
        Skin.Sound()
        local ok, why = Events.ShowCalendar()
        if not ok then ns.Print(WHY_NOT[why] or WHY_NOT.missing) end
    end)
    calendar:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, -2)
    Skin.Tip(calendar, "The game's calendar", "Guild events are made and signed up for there. They show up here by themselves.", "ANCHOR_BOTTOMLEFT")

    local note = view:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("RIGHT", calendar, "LEFT", -12, 0)
    note:SetText("From the game's calendar, in realm time")

    local card = Skin.Card(view)
    card:SetPoint("TOPLEFT", view, "TOPLEFT", 0, -34)
    card:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
    list = Skin.List(card, ROW_H, NewSlot, FillSlot, ItemHeight)
    list:SetPoint("TOPLEFT", card, "TOPLEFT", 5, -5)
    list:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -5, 5)
    list.isHeading = function(item) return item.heading end

    view:SetScript("OnShow", function()
        Events.Request()
        EventsUI.Refresh(true)
    end)
    view:SetScript("OnHide", function() Events.Want(nil) end)
    return view
end

Events.OnChange(function() EventsUI.Refresh() end)
