-- The lookout: watches the guild roster for things worth telling.
--
-- Members.lua reports what changed between two reads of the roster. While you play,
-- each change becomes a tale in the Daily Catch, for members with or without Fish
-- Tales: a level-up, someone joining or leaving, a promotion, someone back after a
-- long time. These "seen" tales are worked out by every client from the game's own
-- roster. They are never sent to anyone and never passed on in catch-up, so they
-- can't be forged or relayed.
--
-- The first read after you log in is compared with the snapshot from your last
-- session. Nobody knows when each of those changes happened, so they are gathered into
-- one "While you were away" summary instead of alerts: a toast, and a panel at the top
-- of the Daily Catch until you close it. They also go quietly in the lists, under a
-- "While you were away" heading of their own: level-ups on the Feed tab (one card each,
-- "38 to 40"), the rest on the Guild tab. The panel leaves the level-ups out, since the
-- Feed tab under it already shows them; it is there for the rest, a tab away.
local ADDON, ns = ...

local Lookout = {}
ns.Lookout = Lookout

local AWAY_MIN = 300       -- a shorter gap (a /reload) isn't "away": its changes are told as tales
local AWAY_KEEP = 86400    -- the summary is offered for a day, then forgotten
local STALE = 900          -- changes found after this long without a full read go in the feed without alerts
local RECHECK = 70         -- a second roster read this long after the first confirms who left while you were away
local ANNOUNCE_DELAY = 4   -- the toast waits a moment for the login rush to pass
local MAX_EACH = 80        -- entries kept of each kind
local ICON = "Interface\\Icons\\INV_Misc_Spyglass_02"

-- The summary's parts, in the order shown. `feed` marks a part the Feed tab already
-- lists under its "While you were away" heading: the toast counts it, the panel leaves
-- it out.
local PARTS = {
    { kind = "level", title = "Levelled up", one = "level-up", many = "level-ups", feed = true },
    { kind = "join", title = "Joined", one = "new member", many = "new members" },
    { kind = "leave", title = "Left", one = "left", many = "left" },
    { kind = "rank", title = "Changed rank", one = "rank change", many = "rank changes" },
    { kind = "back", title = "Back after a long time", one = "back after a long time", many = "back after a long time" },
}

local listeners = {}
local current     -- this session's away record, once the first roster read is in
local firstAt     -- when that read happened
local firstGuild  -- and for which guild
local announced = false

local function Notify()
    for i = 1, #listeners do listeners[i]() end
end

-- fn() whenever the summary changes.
function Lookout.OnChange(fn)
    listeners[#listeners + 1] = fn
end

---------------------------------------------------------------------------
-- Tales from the roster
---------------------------------------------------------------------------

-- Every client gives a seen tale the same id, so a "Nice catch!" or an officer's
-- removal reaches everyone who has it.
local function SeenId(...)
    local text = table.concat({ ... }, "\n")
    local a, b = 5381, 52711
    for i = 1, #text do
        local c = text:byte(i)
        a = (a * 33 + c) % 16777216
        b = (b * 31 + c * 7 + i) % 16777216
    end
    return string.format("5e%06x%06x", a, b)
end

-- `since`, for a change found at login, is when your last session ended: the tale is
-- dated at login and marked as having happened while you were away.
local function Tell(change, guild, now, quiet, since)
    local who = change.name:lower()
    local day = math.floor(now / 86400)
    local tale = { t = now, who = change.name, class = change.class, g = guild, seen = true, away = since }
    if change.kind == "level" then
        tale.kind, tale.level = "level", change.to
        if change.to - change.from > 1 then tale.from = change.from end
        tale.id = SeenId(guild, who, "level", change.to)
    elseif change.kind == "join" then
        tale.kind, tale.level = "join", change.level
        tale.id = SeenId(guild, who, "join", day)
    elseif change.kind == "leave" then
        tale.kind, tale.level = "leave", change.level
        tale.id = SeenId(guild, who, "leave", day)
    elseif change.kind == "rank" then
        -- Only a promotion is a tale. A demotion is nobody's news to announce.
        if not (change.to < change.from) or type(change.rankName) ~= "string" then return end
        tale.kind, tale.rank = "rank", change.rankName
        tale.id = SeenId(guild, who, "rank", change.to, day)
    elseif change.kind == "back" then
        tale.kind, tale.days = "back", change.days
        tale.id = SeenId(guild, who, "back", day)
    else
        return
    end
    ns.Feed.Add(tale, quiet)
end

---------------------------------------------------------------------------
-- While you were away
---------------------------------------------------------------------------

-- The record is saved, so the panel survives a /reload:
--   ns.db.away = { guild =, since =, at =, dismissed =, level = {}, join = {}, leave = {}, rank = {}, back = {} }
-- Each list holds the changes of that kind as Members.lua reported them.
local function NewRecord(guild, since, now)
    return { guild = guild, since = since, at = now, level = {}, join = {}, leave = {}, rank = {}, back = {} }
end

local function HasEntries(record)
    for _, part in ipairs(PARTS) do
        if #record[part.kind] > 0 then return true end
    end
    return false
end

-- Returns true when the change was kept (each kind keeps MAX_EACH at most).
local function Remember(change)
    local list = current[change.kind]
    if not list or #list >= MAX_EACH then return false end
    list[#list + 1] = {
        name = change.name, class = change.class, level = change.level,
        from = change.from, to = change.to, rankName = change.rankName, days = change.days,
    }
    ns.db.away = current -- from the first entry on, this is the summary on offer
    return true
end

local function Name(entry)
    return "|c" .. ns.ClassHex(entry.class) .. entry.name .. "|r"
end

-- How one entry reads, or nil when a setting or a block hides it.
local function EntryText(kind, entry)
    if type(entry) ~= "table" or type(entry.name) ~= "string" then return nil end
    if ns.Mod and ns.Mod.IsBlocked(entry.name) then return nil end
    if kind == "level" then
        local from, to = tonumber(entry.from), tonumber(entry.to)
        if not from or not to then return nil end
        -- The level-up alert setting applies here too.
        local step = ns.settings.levelAlerts or 1
        if step == 0 or math.floor(to / step) <= math.floor(from / step) then return nil end
        if to - from > 1 then return Name(entry) .. " " .. from .. " to " .. to end
        return Name(entry) .. " " .. to
    elseif kind == "join" then
        local what = entry.level and ("level " .. entry.level) or nil
        local class = ns.ProfileUI.ClassName(entry.class)
        if class then what = (what and (what .. " ") or "") .. class end
        return Name(entry) .. (what and (" (" .. what .. ")") or "")
    elseif kind == "leave" then
        return Name(entry)
    elseif kind == "rank" then
        if type(entry.rankName) ~= "string" then return nil end
        return Name(entry) .. ", now " .. entry.rankName:gsub("|", "||")
    elseif kind == "back" then
        return Name(entry) .. ", after " .. (tonumber(entry.days) or 30) .. " days"
    end
    return nil
end

-- The summary to show, or nil when there is none: it was closed, is a day old, is
-- another guild's, is switched off, or holds nothing the settings let through.
--   { since =, total =, parts = { { kind =, title =, one =, many =, feed =, items = { "text", ... } }, ... } }
function Lookout.Away()
    local record = ns.db and ns.db.away
    if type(record) ~= "table" or record.dismissed or not ns.settings.awaySummary then return nil end
    if record.guild ~= ns.GuildName() then return nil end
    if type(record.at) ~= "number" or time() - record.at > AWAY_KEEP then return nil end
    local summary = { since = record.since, total = 0, parts = {} }
    for _, part in ipairs(PARTS) do
        local items = {}
        for _, entry in ipairs(type(record[part.kind]) == "table" and record[part.kind] or {}) do
            local text = EntryText(part.kind, entry)
            if text then items[#items + 1] = text end
        end
        if #items > 0 then
            summary.parts[#summary.parts + 1] = { kind = part.kind, title = part.title, one = part.one, many = part.many, feed = part.feed, items = items }
            summary.total = summary.total + #items
        end
    end
    if summary.total == 0 then return nil end
    return summary
end

-- "While you were away: 6 level-ups, 2 new members, 1 left"
function Lookout.Headline(summary)
    local bits = {}
    for _, part in ipairs(summary.parts) do
        bits[#bits + 1] = #part.items .. " " .. (#part.items == 1 and part.one or part.many)
    end
    return "While you were away: " .. table.concat(bits, ", ")
end

-- The x on the panel: gone until the next time something happens while you're away.
function Lookout.DismissAway()
    local record = ns.db and ns.db.away
    if type(record) ~= "table" or record.dismissed then return end
    record.dismissed = true
    Notify()
end

-- /gt away: brings a closed summary back. Returns false when there is none to show.
function Lookout.ShowAway()
    local record = ns.db and ns.db.away
    if type(record) == "table" then record.dismissed = nil end
    Notify()
    return Lookout.Away() ~= nil
end

local function Announce()
    if announced then return end
    local summary = Lookout.Away()
    if not summary then return end
    announced = true
    local text = Lookout.Headline(summary)
    ns.Toast.Show(ICON, text, function()
        ns.UI.Show()
        ns.UI.SetView("feed")
    end)
    if ns.settings.chat then ns.Print(text .. ". " .. ns.Members.FeedName() .. " (/gt) has the list.") end
end

---------------------------------------------------------------------------
-- Each roster read
---------------------------------------------------------------------------

local function OnRoster(changes, context)
    if context.result ~= "full" then return end
    local guild = ns.GuildName()
    if not guild then return end
    local now = time()

    local away = false
    if context.first or guild ~= firstGuild then
        firstAt, firstGuild = now, guild
        current = nil
        announced = false
        if context.since and now - context.since >= AWAY_MIN then
            away = true
            current = NewRecord(guild, context.since, now)
            -- Someone missing from this read only counts as gone once a second read,
            -- a minute on, agrees. Ask for that read rather than wait for one.
            ns.After(RECHECK, function() ns.Members.Refresh() end)
        end
    end
    -- After a /reload, the saved summary's changes go in the lists again if they aren't
    -- there (they were found by a version that kept them out). Tale ids stop doubles.
    local saved = ns.db.away
    if not away and context.first and type(saved) == "table" and saved.guild == guild
        and type(saved.at) == "number" and type(saved.since) == "number" and now - saved.at <= AWAY_KEEP then
        for _, part in ipairs(PARTS) do
            local kind = part.kind
            for _, entry in ipairs(type(saved[kind]) == "table" and saved[kind] or {}) do
                if type(entry) == "table" and type(entry.name) == "string" then
                    Tell({ kind = kind, name = entry.name, class = entry.class, level = entry.level, from = entry.from,
                        to = entry.to, rankName = entry.rankName, days = entry.days }, guild, saved.at, true, saved.since)
                end
            end
        end
    end

    local quiet = context.since ~= nil and now - context.since > STALE

    local added = false
    for _, change in ipairs(changes) do
        if change.name ~= ns.player.name then
            -- A leave reported later still belongs to the summary if the member was
            -- already missing at this session's first read.
            local wasAway = away or (current ~= nil and change.kind == "leave"
                and type(change.gone) == "number" and change.gone <= firstAt)
            if wasAway then
                -- It also goes in the lists, quietly, under a "While you were away"
                -- heading: level-ups on the Feed tab, the rest on the Guild tab.
                if Remember(change) then Tell(change, guild, firstAt, true, current.since) end
                added = true
            else
                Tell(change, guild, now, quiet)
            end
        end
    end

    if added then
        Notify()
        if away then
            ns.After(ANNOUNCE_DELAY, Announce)
        else
            Announce() -- nothing was known at login; this is the first there is to say
        end
    end
end

function Lookout.Start()
    ns.Members.OnRoster(OnRoster)
end
