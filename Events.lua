-- Guild events, read from the game's own calendar. Every member's game already holds
-- the guild's events, so nothing is sent between addons: each client reads its own
-- calendar and lists what the guild put on it.
--
-- Only events made for the guild count: guild events (with sign-ups) and guild
-- announcements. Holidays, raid resets, the game's own entries and invitations sent to
-- single players are left out.
--
-- The calendar is read a month at a time, by day, the way the game's calendar window
-- does it. The game counts months from whichever one its calendar is showing, so every
-- read works that out afresh and leaves the month the player chose alone.
local ADDON, ns = ...

local Events = {}
ns.Events = Events

-- The calendar's kinds that are the guild's own.
local GUILD_KINDS = { GUILD_EVENT = "event", GUILD_ANNOUNCEMENT = "announcement" }

Events.MONTHS_BACK = 1   -- how far the page can turn back from this month
Events.MONTHS_AHEAD = 12 -- and ahead: the game takes events up to a year out

local REQUEST_EVERY = 30 -- seconds between requests once the calendar has arrived
local ANSWER_WAIT = 5    -- retry an unanswered request once after this long

-- What an event is for (Enum.CalendarEventType), and a picture for each.
local TYPES = {
    [0] = { label = "Raid", icon = "Interface\\Icons\\INV_Misc_Head_Dragon_01" },
    [1] = { label = "Dungeon", icon = "Interface\\Icons\\INV_Misc_Key_03" },
    [2] = { label = "PvP", icon = "Interface\\Icons\\Ability_DualWield" },
    [3] = { label = "Meeting", icon = "Interface\\Icons\\INV_Misc_Note_01" },
    [4] = { label = "Other", icon = "Interface\\Icons\\INV_Misc_PocketWatch_01" },
}
local ANNOUNCEMENT_ICON = "Interface\\Icons\\INV_Misc_Horn_01"

-- Your own answer to an event (Enum.CalendarStatus), as words and a colour.
local STATUS = {
    [0] = { label = "Invited", hex = "ffffd100" },
    [1] = { label = "Accepted", hex = "ff40e659" },
    [2] = { label = "Declined", hex = "ffe05050" },
    [3] = { label = "Confirmed", hex = "ff40e659" },
    [4] = { label = "Out", hex = "ffe05050" },
    [5] = { label = "Standby", hex = "ffffa040" },
    [6] = { label = "Signed up", hex = "ff40e659" },
    [7] = { label = "Not signed up", hex = "ff808080" },
    [8] = { label = "Tentative", hex = "ffffa040" },
}

local WEEKDAYS = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
local MONTHS = {
    "January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December",
}

local months = {}    -- ["2026-12"] = the last good read of that month
local stale = {}     -- ["2026-12"] = true once the game says the calendar changed
local listeners = {}
local calendarState -- "waiting", "ready", or nil before a request or after a timeout
local lastRequest

---------------------------------------------------------------------------
-- Dates
---------------------------------------------------------------------------

-- A day as a count of days, for telling two dates apart and naming the weekday.
function Events.DayNumber(year, month, day)
    local a = math.floor((14 - month) / 12)
    local y = year + 4800 - a
    local m = month + 12 * a - 3
    return day + math.floor((153 * m + 2) / 5) + 365 * y
        + math.floor(y / 4) - math.floor(y / 100) + math.floor(y / 400) - 32045
end

function Events.Weekday(year, month, day)
    return WEEKDAYS[(Events.DayNumber(year, month, day) + 1) % 7 + 1]
end

function Events.MonthName(month)
    return MONTHS[month] or "?"
end

-- Now, on the realm's clock: the one the calendar's times are on.
function Events.Now()
    local getTime = ns.Resolve("C_DateAndTime.GetCurrentCalendarTime")
    if getTime then
        local ok, now = pcall(getTime)
        if ok and type(now) == "table" and not ns.IsSecret(now.year)
            and type(now.year) == "number" and type(now.month) == "number" and type(now.monthDay) == "number" then
            return { year = now.year, month = now.month, day = now.monthDay, hour = now.hour or 0, minute = now.minute or 0 }
        end
    end
    local now = date("*t")
    return { year = now.year, month = now.month, day = now.day, hour = now.hour, minute = now.min }
end

-- "7:00 PM" or "19:00", whichever the game's clock is set to show.
function Events.Clock(hour, minute)
    if GameTime_GetFormattedTime then
        local ok, text = pcall(GameTime_GetFormattedTime, hour, minute, true)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    return string.format("%02d:%02d", hour, minute)
end

---------------------------------------------------------------------------
-- Reading the calendar
---------------------------------------------------------------------------

function Events.Supported()
    return ns.Resolve("C_Calendar.GetNumDayEvents") ~= nil and ns.Resolve("C_Calendar.GetDayEvent") ~= nil
        and ns.Resolve("C_Calendar.GetMonthInfo") ~= nil
end

-- How many months `year`, `month` is from the one the game's calendar is showing, and
-- how many days it has. Nil when the game won't say.
local function Offset(year, month)
    local ok, shown = pcall(C_Calendar.GetMonthInfo, 0)
    if not ok or type(shown) ~= "table" or ns.IsSecret(shown.year)
        or type(shown.year) ~= "number" or type(shown.month) ~= "number" then
        return nil
    end
    local offset = (year - shown.year) * 12 + (month - shown.month)
    local found, info = pcall(C_Calendar.GetMonthInfo, offset)
    if not found or type(info) ~= "table" or info.year ~= year or info.month ~= month
        or type(info.numDays) ~= "number" then
        return nil
    end
    return offset, info.numDays
end

local function Plain(value, kind)
    return not ns.IsSecret(value) and type(value) == kind
end

-- One entry of the game's calendar as an event of ours, nil when it isn't the guild's,
-- or false when it can't be read (a value hidden in a fight, say).
local function Event(raw, year, month, day, index)
    if type(raw) ~= "table" or ns.IsSecret(raw.calendarType) then return false end
    local kind = GUILD_KINDS[raw.calendarType]
    if not kind then return nil end
    if not Plain(raw.title, "string") then return false end
    local start = raw.startTime
    local hour = type(start) == "table" and Plain(start.hour, "number") and start.hour or 0
    local minute = type(start) == "table" and Plain(start.minute, "number") and start.minute or 0
    local event = {
        kind = kind,
        title = raw.title ~= "" and raw.title or "Guild event",
        year = year, month = month, day = day, hour = hour, minute = minute,
        index = index,
        id = Plain(raw.eventID, "string") and raw.eventID or (Plain(raw.eventID, "number") and tostring(raw.eventID)) or nil,
        type = Plain(raw.eventType, "number") and raw.eventType or nil,
        status = Plain(raw.inviteStatus, "number") and raw.inviteStatus or nil,
        by = Plain(raw.invitedBy, "string") and raw.invitedBy ~= "" and raw.invitedBy or nil,
    }
    event.dayNumber = Events.DayNumber(year, month, day)
    return event
end

-- Reads one month from the game. Returns the guild's events in it, earliest first, or
-- nil when the read can't be trusted.
local function Read(year, month)
    local offset, days = Offset(year, month)
    if not offset then return nil end
    local list = {}
    for day = 1, days do
        local ok, count = pcall(C_Calendar.GetNumDayEvents, offset, day)
        if not ok or not Plain(count, "number") then return nil end
        for index = 1, count do
            local got, raw = pcall(C_Calendar.GetDayEvent, offset, day, index)
            if not got then return nil end
            local event = Event(raw, year, month, day, index)
            if event == false then return nil end
            if event then list[#list + 1] = event end
        end
    end
    table.sort(list, function(a, b)
        if a.day ~= b.day then return a.day < b.day end
        if a.hour ~= b.hour then return a.hour < b.hour end
        if a.minute ~= b.minute then return a.minute < b.minute end
        if a.title ~= b.title then return a.title < b.title end
        return a.index < b.index
    end)
    return list
end

local function Key(year, month)
    return year .. "-" .. month
end

function Events.Ready()
    return calendarState == "ready"
end

function Events.Waiting()
    return calendarState == "waiting"
end

-- Reread the days on each visit, even if the game hasn't announced a change.
-- Return the last good list and whether we can trust an empty result.
function Events.Month(year, month, again)
    if not Events.Supported() or not ns.InGuild() then return {}, false end
    local key = Key(year, month)
    if again or not months[key] or stale[key] then
        local list = Read(year, month)
        if list and (Events.Ready() or #list > 0) then
            months[key] = list
            stale[key] = nil
        else
            stale[key] = true
        end
    end
    return months[key] or {}, Events.Ready() and not stale[key]
end

---------------------------------------------------------------------------
-- What the page shows about an event
---------------------------------------------------------------------------

function Events.TypeLabel(event)
    if event.kind == "announcement" then return "Announcement" end
    local entry = TYPES[event.type]
    return entry and entry.label or "Event"
end

function Events.Icon(event)
    if event.kind == "announcement" then return ANNOUNCEMENT_ICON end
    local entry = TYPES[event.type]
    return entry and entry.icon or TYPES[4].icon
end

-- Your answer to an event as coloured text, or nil when there is none to give (an
-- announcement has no sign-up).
function Events.StatusText(event)
    if event.kind == "announcement" then return nil end
    local entry = STATUS[event.status]
    if not entry then return nil end
    return "|c" .. entry.hex .. entry.label .. "|r"
end

---------------------------------------------------------------------------
-- Opening an event in the game's calendar
---------------------------------------------------------------------------

-- Shows the game's calendar window. Returns false and why when it can't.
function Events.ShowCalendar()
    -- The game holds its own windows back in a fight; don't try.
    if InCombatLockdown and InCombatLockdown() then return false, "fight" end
    if not CalendarFrame then
        if Calendar_LoadUI then
            pcall(Calendar_LoadUI)
        else
            local load = ns.Resolve("C_AddOns.LoadAddOn") or LoadAddOn
            if load then pcall(load, "Blizzard_Calendar") end
        end
    end
    local window = CalendarFrame
    if type(window) ~= "table" or not window.IsShown then return false, "missing" end
    if not window:IsShown() then
        if Calendar_Show then
            pcall(Calendar_Show)
        elseif ShowUIPanel then
            pcall(ShowUIPanel, window)
        else
            window:Show()
        end
    end
    if not window:IsShown() then return false, "missing" end
    return true
end

-- Where the event is in the game's list for its day right now: the place it was read
-- at if it is still there, else wherever an entry with its id or title is.
local function FindIndex(event, offset)
    local ok, count = pcall(C_Calendar.GetNumDayEvents, offset, event.day)
    if not ok or not Plain(count, "number") then return nil end
    local byTitle
    for index = 1, count do
        local got, raw = pcall(C_Calendar.GetDayEvent, offset, event.day, index)
        local found = got and Event(raw, event.year, event.month, event.day, index)
        if found and found.title == event.title and found.hour == event.hour and found.minute == event.minute then
            if event.id and found.id == event.id then return index end
            byTitle = byTitle or index
        end
    end
    return byTitle
end

-- Opens the event in the game's calendar, where it can be read in full and signed up
-- for. Returns false and why when it can't: "fight", "missing" (no calendar window on
-- this client) or "gone" (the event is no longer on the calendar).
function Events.Open(event)
    local open = ns.Resolve("C_Calendar.OpenEvent")
    local setMonth = ns.Resolve("C_Calendar.SetAbsMonth")
    if not open or not setMonth or not Events.Supported() then return false, "missing" end
    local shown, why = Events.ShowCalendar()
    if not shown then return false, why end
    Events.Unhand() -- a description being read would be taken for this one
    -- Turn the game's calendar to the event's month, as if the player had.
    pcall(setMonth, event.month, event.year)
    if CalendarFrame_Update then pcall(CalendarFrame_Update) end
    local offset = Offset(event.year, event.month)
    local index = offset and FindIndex(event, offset)
    if not index then return false, "gone" end
    pcall(open, offset, event.day, index)
    return true
end

---------------------------------------------------------------------------
-- Changes
---------------------------------------------------------------------------

function Events.OnChange(fn)
    listeners[#listeners + 1] = fn
end

local pending = false
local function Notify()
    pending = false
    for i = 1, #listeners do
        local ok, err = pcall(listeners[i])
        if not ok then geterrorhandler()(err) end
    end
end

local function NotifySoon()
    if pending then return end
    pending = true
    ns.After(0.3, Notify)
end

-- The game says the calendar changed. Its events come in bursts, so the months are
-- read again once, a moment after the last of them.
local function Changed()
    for key in pairs(months) do stale[key] = true end
    NotifySoon()
end

---------------------------------------------------------------------------
-- Asking for the calendar
---------------------------------------------------------------------------

local function Uptime()
    return GetTime and GetTime() or 0
end

local function Blocked()
    if InCombatLockdown and InCombatLockdown() then return true end
    local window = CalendarFrame
    return type(window) == "table" and window.IsShown ~= nil and window:IsShown() and true or false
end

-- Before the window has ever opened, month zero can still be the game's earliest
-- date. Give it the same starting month as the window, without moving a live view.
local function InitMonth()
    if Blocked() or not C_Calendar.GetMinDate or not C_Calendar.SetAbsMonth then return end
    local first, shown = C_Calendar.GetMinDate(), C_Calendar.GetMonthInfo(0)
    if first and shown and Plain(shown.year, "number") and Plain(shown.month, "number")
        and shown.year == first.year and shown.month == first.month then
        local now = Events.Now()
        C_Calendar.SetAbsMonth(now.month, now.year)
    end
end

-- A request made during login can go unanswered. Give it one more try, then
-- let the player retry by reopening Events. A late answer still counts.
local function Ask(open, retry)
    pcall(InitMonth)
    local sent = Uptime()
    lastRequest, calendarState = sent, "waiting"
    pcall(open)
    ns.After(ANSWER_WAIT, function()
        if lastRequest ~= sent then return end
        if Events.Ready() then
            if next(stale) then NotifySoon() end -- an update preceded a failed read
            return
        end
        if retry or not ns.InGuild() then
            calendarState = nil
        else
            Ask(open, true)
        end
        Changed() -- the days may now be readable even without an update
    end)
end

function Events.Request(force)
    local open = ns.Resolve("C_Calendar.OpenCalendar")
    if not open or not ns.InGuild() then return end
    if not force then
        if Events.Waiting() then return end
        if Events.Ready() and lastRequest and Uptime() - lastRequest < REQUEST_EVERY then return end
    end
    Ask(open, false)
end

---------------------------------------------------------------------------
-- Descriptions
---------------------------------------------------------------------------

-- The game's list of a day's events has no descriptions: it hands one over only once
-- the event is opened. So the events the page is showing are opened one at a time,
-- read, and closed again, with nothing on screen. That is left alone while the game's
-- own calendar window is up (the player is using it: opening an event would change
-- what they are looking at) and in a fight; it carries on once both are over.
--
-- A description is read again when the game says its list of events changed, and each
-- time the page is opened if the last read is older than RECHECK.

local FETCH_WAIT = 3   -- seconds an opened event is waited for
local FETCH_GAP = 0.3  -- seconds between two
local BLOCKED_RETRY = 2 -- seconds until another try while the calendar window is up
local ECHO = 2         -- calendar news this soon after a read is taken for its own echo
local RECHECK = 30     -- the page reads a description again when it is this old
local MAX_WANTED = 40  -- events of one month that are asked about
local BUDGET, BUDGET_SPAN = 60, 120 -- at most this many reads in this many seconds

local details = {}  -- [key] = { description =, at =, stale =, missed = }
local queue = {}    -- events still to read, in order
local fetching      -- { event =, key = } while one is open
local lastFetch = -100 -- when the last read ended
local pumpSet = false
local spanStart, spanCount = 0, 0
local fetched, missed = 0, 0

-- The id alone would do, but a client that gives every event the same one would then
-- give them all the same description.
local function DetailKey(event)
    return (event.id or "") .. "|" .. event.year .. "-" .. event.month .. "-" .. event.day
        .. " " .. event.hour .. ":" .. event.minute .. " " .. event.title
end

-- The event's description, or nil when it has none or it hasn't been read yet.
function Events.Description(event)
    local entry = details[DetailKey(event)]
    return entry and entry.description or nil
end

local Pump

local function PumpLater(seconds)
    if pumpSet then return end
    pumpSet = true
    ns.After(seconds, function()
        pumpSet = false
        Pump()
    end)
end

-- Opens the next event in the queue, if nothing stands in the way.
function Pump()
    if fetching or #queue == 0 then return end
    local now = Uptime()
    if Blocked() then return PumpLater(BLOCKED_RETRY) end
    if now - lastFetch < FETCH_GAP then return PumpLater(FETCH_GAP) end
    if now - spanStart >= BUDGET_SPAN then spanStart, spanCount = now, 0 end
    if spanCount >= BUDGET then return PumpLater(BUDGET_SPAN - (now - spanStart)) end

    local event = table.remove(queue, 1)
    local offset = Offset(event.year, event.month)
    local index = offset and FindIndex(event, offset)
    if not index then return Pump() end -- no longer on the calendar: nothing to ask about
    local this = { event = event, key = DetailKey(event) }
    fetching = this
    spanCount = spanCount + 1
    pcall(C_Calendar.OpenEvent, offset, event.day, index)
    ns.After(FETCH_WAIT, function()
        if fetching ~= this then return end
        -- No answer. Keep what was known and try again when the page next asks.
        fetching = nil
        lastFetch = Uptime()
        local entry = details[this.key] or {}
        entry.at, entry.missed, entry.stale = lastFetch, true, nil
        details[this.key] = entry
        missed = missed + 1
        Pump()
    end)
end

-- The game opened an event. If it is the one asked about, its description is kept.
local function Opened()
    local this = fetching
    if not this then return end
    local getInfo = ns.Resolve("C_Calendar.GetEventInfo")
    if not getInfo then return end
    local ok, info = pcall(getInfo)
    if not ok or type(info) ~= "table" or not Plain(info.title, "string") then return end
    -- Something else may have been opened meanwhile (the player's own click, say).
    local event = this.event
    if info.title ~= event.title and not (info.title == "" and event.title == "Guild event") then return end
    if type(info.time) == "table" and Plain(info.time.monthDay, "number") and info.time.monthDay ~= event.day then return end

    fetching = nil
    lastFetch = Uptime()
    local text = Plain(info.description, "string") and info.description:match("^%s*(.-)%s*$") or ""
    details[this.key] = { description = text ~= "" and text or nil, at = lastFetch }
    fetched = fetched + 1
    -- Leave the game's calendar as it was found: with nothing open.
    if not Blocked() then
        local close = ns.Resolve("C_Calendar.CloseEvent")
        if close then pcall(close) end
    end
    NotifySoon()
    Pump()
end

-- Lets go of the event being read, if one is: its answer is then left alone, and it is
-- asked about again later. For when the player opens an event themselves.
function Events.Unhand()
    local this = fetching
    if not this then return end
    fetching = nil
    lastFetch = Uptime()
    table.insert(queue, 1, this.event)
    PumpLater(BLOCKED_RETRY)
end

-- The game's list of events changed: any description may have. News that comes while
-- an event is being read, or right after, is that read's own doing and doesn't count.
local function StaleDetails()
    if fetching or Uptime() - lastFetch < ECHO then return end
    for _, entry in pairs(details) do entry.stale = true end
end

-- The page says which events it is showing (nil for none): their descriptions are read
-- if they haven't been, or have changed since. With `again`, also those read more than
-- RECHECK seconds ago. Events.OnChange tells when one has come in.
function Events.Want(list, again)
    wipe(queue)
    if not list or not ns.Resolve("C_Calendar.OpenEvent") or not ns.Resolve("C_Calendar.GetEventInfo") then return end
    local now = Uptime()
    for i = 1, math.min(#list, MAX_WANTED) do
        local key = DetailKey(list[i])
        local entry = details[key]
        -- Marked, so it stays wanted when the page asks again after each one comes in.
        if again and entry and (entry.missed or now - entry.at >= RECHECK) then entry.stale = true end
        local due = not entry or entry.stale
        if due and not (fetching and fetching.key == key) then queue[#queue + 1] = list[i] end
    end
    Pump()
end

-- For /gt probe calendar.
function Events.Debug()
    local held, described = 0, 0
    for _ in pairs(months) do held = held + 1 end
    for _, entry in pairs(details) do
        if entry.description then described = described + 1 end
    end
    return {
        supported = Events.Supported(), received = Events.Ready(), months = held, lastRequest = lastRequest,
        fetched = fetched, missed = missed, described = described, queued = #queue, fetching = fetching ~= nil,
    }
end

function Events.Start()
    if not Events.Supported() then return end
    ns.On("CALENDAR_UPDATE_EVENT_LIST", function()
        calendarState = "ready"
        StaleDetails()
        Changed()
    end)
    ns.On("CALENDAR_UPDATE_GUILD_EVENTS", function()
        StaleDetails()
        Changed()
    end)
    ns.On("CALENDAR_NEW_EVENT", function()
        StaleDetails()
        Changed()
    end)
    ns.On("CALENDAR_UPDATE_EVENT", Changed)
    ns.On("CALENDAR_UPDATE_INVITE_LIST", Changed)
    ns.On("CALENDAR_OPEN_EVENT", Opened)
    -- Joining or leaving a guild changes whose events these are.
    ns.On("PLAYER_GUILD_UPDATE", function(unit)
        if ns.IsSecret(unit) or (unit and unit ~= "player") then return end
        wipe(months)
        wipe(stale)
        if not ns.InGuild() then calendarState, lastRequest = nil, nil end
        Events.Request()
        Changed()
    end)
    -- The game hands the calendar over when asked, a little after login.
    ns.After(6, function() Events.Request() end)
end
