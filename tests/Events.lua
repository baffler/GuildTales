-- From the addon directory: lua5.1 tests/Events.lua
-- Drive the real login request, Events page and calendar callbacks on a fake clock.
local function noop() end
local widget = setmetatable({}, { __index = function(_, key)
    if key:match("^%u") then return noop end
end })
function CreateFrame() return setmetatable({}, { __index = widget }) end
widget.CreateFontString = CreateFrame
function widget:SetScript(name, fn) self[name] = fn end
function widget:IsVisible() return self.visible end
function widget:Show() self.visible = true; self:OnShow() end
function widget:Hide() self.visible = false; if self.OnHide then self:OnHide() end end
local function iconButton()
    local button = CreateFrame()
    button.icon = CreateFrame()
    return button
end
function wipe(t) for k in pairs(t) do t[k] = nil end end
local now, timers
function GetTime() return now end
C_Timer = { After = function(delay, fn)
    timers[#timers + 1] = { at = now + delay, fn = fn }
end }
local function advance(to)
    while #timers > 0 do
        table.sort(timers, function(a, b) return a.at < b.at end)
        if timers[1].at > to then break end
        now = timers[1].at
        table.remove(timers, 1).fn()
    end
    now = to
end

SlashCmdList = {}
C_DateAndTime = { GetCurrentCalendarTime = function() return { year = 2026, month = 12, monthDay = 12 } end }
local frame, page, list, requests, loaded, selected, inGuild
function IsInGuild() return inGuild end
function widget:RegisterEvent() frame = self end
local function answer(hasEvent)
    loaded = hasEvent
    frame:OnEvent("CALENDAR_UPDATE_EVENT_LIST")
end
local function start(onRequest)
    now, timers, requests, loaded, selected = 0, {}, 0, false, 12
    CalendarFrame, inGuild = nil, true
    list = CreateFrame()
    function list:SetEmptyText(text) self.empty = text end
    function list:SetItems(items) self.items = items end
    local ns = { Skin = { Button = CreateFrame, IconButton = iconButton, Tip = noop, Card = CreateFrame,
        List = function() return list end } }
    for _, file in ipairs({ "Core.lua", "Events.lua", "EventsUI.lua" }) do
        assert(loadfile(file))("GuildTales", ns)
    end
    C_Calendar = {
        GetMinDate = function() return { year = 2004, month = 11 } end,
        GetMonthInfo = function(offset)
            if not selected then return C_Calendar.GetMinDate() end
            return { year = 2026, month = selected + offset, numDays = 31 }
        end,
        SetAbsMonth = function(month, year) if year == 2026 then selected = month end end,
        GetNumDayEvents = function(offset, day)
            return loaded and selected and selected + offset == 12 and day == 15 and 1 or 0
        end,
        GetDayEvent = function() return { title = "Guild run", calendarType = "GUILD_EVENT" } end,
        OpenCalendar = function()
            requests = requests + 1
            onRequest(requests)
        end,
    }
    ns.Events.Start()
    page = ns.EventsUI.Build(nil)
end
local function title()
    return list.items[2] and list.items[2].event.title or list.empty
end
local function replySoon()
    C_Timer.After(0.1, function() answer(true) end)
end

-- A request made too early at login can go unanswered.
start(function(n) if n > 1 then replySoon() end end)
advance(12)
page:Show()
advance(18)
assert(title() == "Guild run", "Events needed the game's calendar window: " .. title())
assert(requests == 2 and not CalendarFrame, "Recover once without showing the calendar")

-- Guild information can be temporarily unavailable when the timer runs.
start(function(n) if n > 1 then replySoon() end end)
advance(7)
inGuild = false
advance(15)
assert(requests == 1, "Do not retry outside a guild")
inGuild = true
frame:OnEvent("PLAYER_GUILD_UPDATE", "player")
page:Show()
advance(16)
assert(title() == "Guild run", "A skipped retry must not block the next request")

-- Open the page before the login timer. Silence is never evidence of an empty month.
start(noop)
page:Show()
frame:OnEvent("PLAYER_GUILD_UPDATE", "nameplate1")
advance(15)
frame:OnEvent("PLAYER_GUILD_UPDATE", "nameplate1")
advance(25)
assert(requests == 2, "Unanswered requests should get one automatic retry")
assert(not title():find("No guild events") and title():find("try again"), title())
page:Hide()
page:Show()
assert(requests == 3, "Reopening the tab should retry after a timeout")
answer(false)
advance(26)
assert(title():find("No guild events"), "A confirmed empty month should say so")
page:Hide()
page:Show()
advance(35)
assert(requests == 3, "Keep the cooldown after an answer and cancel pending retries")
answer(true)
advance(36)
assert(title() == "Guild run", "An update should replace a confirmed empty month")

-- Data can become readable without an update. Recheck the days on timeout.
start(noop)
page:Show()
advance(1)
loaded = true
advance(12)
assert(title() == "Guild run", "An early empty read stuck in the cache")

start(noop)
page:Show()
advance(20)
answer(true)
advance(21)
assert(title() == "Guild run", "Accept a late reply without reopening Events")

-- A previous answer doesn't guarantee another notification when data changes.
start(function(n)
    C_Timer.After(0.1, function()
        if n == 1 then answer(false) else loaded = true end
    end)
end)
advance(7)
page:Show()
assert(title():find("No guild events"), title())
page:Hide()
loaded = true
page:Show()
assert(requests == 1 and title() == "Guild run", "Recheck the days on reopening, even during cooldown")
answer(false)
advance(8)
page:Hide()
advance(45)
page:Show()
advance(52)
assert(title() == "Guild run", "Recheck after a later request that got no notification")

-- The login answer doesn't count as an answer to a later refresh.
start(function(n)
    if n == 1 then C_Timer.After(0.1, function() answer(false) end)
    elseif n == 3 then replySoon() end
end)
advance(60)
page:Show()
advance(61)
assert(not title():find("No guild events"), title())
advance(80)
assert(title() == "Guild run" and requests == 3, "A missed refresh should retry too")

-- An update can arrive before the days are readable.
start(replySoon)
local days = C_Calendar.GetNumDayEvents
C_Calendar.GetNumDayEvents = noop
advance(7)
page:Show()
assert(not title():find("No guild events"), title())
C_Calendar.GetNumDayEvents = days
advance(15)
assert(title() == "Guild run", "Recover from a temporarily unreadable month")

-- Before the first visit, the calendar may still be at its minimum date.
start(replySoon)
selected = nil
advance(7)
page:Show()
assert(title() == "Guild run" and selected == 12, "Initialize the calendar before the first read")
start(replySoon)
selected = 11
CalendarFrame = { IsShown = function() return true end }
advance(7)
page:Show()
assert(title() == "Guild run" and selected == 11, "Leave the player's calendar on its own month")
start(replySoon)
selected = nil
CalendarFrame = { IsShown = function() return true end }
advance(7)
assert(not selected, "Do not reset the earliest month if the player is actually viewing it")
print("Events checks passed")
