-- Members: one record per guild member, whether or not they run Guild Tales.
--
-- A record is merged from up to three sources:
--   the guild roster   everyone: name, level, class, rank, zone, notes, online, last online
--   the crew card      members with the addon: gear, looks, professions (Crew.lua)
--   the companion app  what Blizzard's web API knows, for whoever runs the app (Companion.lua)
-- It also works out who is whose alt (GroupAlts, below).
--
-- This file is the only one that reads the roster and the guild info text. It also
-- keeps a small snapshot of the roster in the saved data, per guild, so that what
-- changed between two reads (and between two sessions) can be worked out:
--   GuildTalesDB.roster[guild] = { at = time of the last full read, members = {
--       [key] = { name =, level =, rank =, class =, first =, last =, ver =, verAt =, gone = } } }
--     key    the name in lower case      first  when this account first saw them
--     last   when they were last online  ver    the Guild Tales version they last said hello with
--     gone   when a full read first lacked them (they count as left a minute later)
--
-- A read is only trusted when it is full: the game reported at least one member, every
-- row gave a name and nothing in it was a secret value. Anything less updates what it
-- can but never touches the snapshot, so a half-loaded roster can't look like a guild
-- that everyone left.
local ADDON, ns = ...

local Members = {}
ns.Members = Members

local POLL_SECONDS = 15     -- how often a fresh roster is asked for while a window is open
local POLL_IDLE_EVERY = 4   -- with no window open: every 4th tick (a minute), so level-ups are seen soon
local READ_DELAY = 0.5      -- roster events come in bursts; read once they settle
local GONE_SECONDS = 60     -- a member missing from two full reads this far apart has left
local BACK_SECONDS = 30 * 86400 -- online again after this long away is worth a mention
local MAX_LINK = 120
-- The guild's own names ("GT feed:", "GT cheer:" in the guild info), and what a guild
-- that hasn't set them sees.
local MAX_FEED, MAX_CHEER = 24, 20
local DEFAULT_FEED, DEFAULT_CHEER = "Guild News", "Grats!"
local LINK_KEYS = { discord = true, softres = true, addon = true }

local rows = {}             -- [key] = the live roster row for a member
local rowsGuild             -- the guild `rows` belongs to
local info = { blocks = {}, links = {}, private = {} } -- the GT lines of the guild info text
local listCache             -- the merged records, until something changes
local rosterListeners = {}  -- fn(changes, context) after every roster read
local changeListeners = {}  -- fn() when any record may have changed
local readToken
local startedAt
local stats = { events = 0, full = 0, partial = 0, secret = 0, empty = 0, requests = 0 }

local function Key(name)
    return type(name) == "string" and name:lower() or ""
end

local function Clear(value)
    return value ~= nil and not ns.IsSecret(value)
end

---------------------------------------------------------------------------
-- Saved snapshot, per guild
---------------------------------------------------------------------------

local function Saved(create)
    local guild = ns.GuildName()
    if not guild or not ns.db then return nil end
    if type(ns.db.roster) ~= "table" then
        if not create then return nil end
        ns.db.roster = {}
    end
    local s = ns.db.roster[guild]
    if type(s) ~= "table" then
        if not create then return nil end
        s = {}
        ns.db.roster[guild] = s
    end
    if type(s.members) ~= "table" then s.members = {} end
    return s
end

---------------------------------------------------------------------------
-- The guild info text
---------------------------------------------------------------------------

local function Names(into, list)
    for name in list:lower():gmatch("[^,]+") do
        name = name:match("^%s*(.-)%s*$")
        if name ~= "" then into[name] = true end
    end
end

-- A name from the guild info, safe to show: no escape codes or control characters,
-- spaces squeezed, and no longer than `most` bytes (without cutting a letter in half).
-- nil when nothing is left.
local function PlainName(text, most)
    -- Colours, textures and links go whole, then any "|" left over.
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|H.-|h(.-)|h", "%1")
    text = text:gsub("[|%c]", ""):gsub("%s+", " "):match("^%s*(.-)%s*$")
    if #text > most then
        text = text:sub(1, most)
        -- A letter of several bytes cut short at the end goes whole.
        local lead = text:match("()[\192-\255][\128-\191]*$")
        if lead then
            local need = text:byte(lead) >= 240 and 4 or text:byte(lead) >= 224 and 3 or 2
            if #text - lead + 1 < need then text = text:sub(1, lead - 1) end
        end
        text = text:match("^(.-)%s*$")
    end
    return text ~= "" and text or nil
end

-- Lines such as "GT officers: 3" or "GT discord: https://...". Only ranks the guild
-- trusts can edit the info text, and everyone can read it with no officer online.
local function ReadInfoText()
    local fresh = { blocks = {}, links = {}, private = {} }
    info = fresh
    if not GetGuildInfoText then return end
    local ok, text = pcall(GetGuildInfoText)
    if not ok or ns.IsSecret(text) or type(text) ~= "string" then return end
    for line in (text .. "\n"):gmatch("(.-)\r?\n") do
        -- "FT" is how the lines were spelled when the addon was called Fish Tales.
        local word, value = line:match("^%s*[GgFf][Tt]%s+(%a+)%s*:%s*(.-)%s*$")
        word = word and word:lower()
        if word == "officers" then
            local count = tonumber(value:match("^%d+"))
            if count and count >= 1 and count <= 10 then fresh.officers = count end
        elseif word == "companion" then
            -- How many ranks may share companion data; 0 switches sharing off.
            local count = tonumber(value:match("^%d+"))
            if count and count >= 0 and count <= 10 then fresh.companion = count end
        elseif word == "feed" or word == "cheer" then
            -- The guild's own names for the feed's page and its cheer button.
            local name = PlainName(value, word == "feed" and MAX_FEED or MAX_CHEER)
            if name then fresh[word] = name end
        elseif word == "block" then
            Names(fresh.blocks, value)
        elseif word == "private" then
            Names(fresh.private, value)
        elseif word and LINK_KEYS[word] then
            -- Web addresses keep their capitals. "|" and control characters go, so
            -- nothing can smuggle escape codes into the window.
            value = value:gsub("[|%c]", ""):sub(1, MAX_LINK)
            if value ~= "" then fresh.links[word] = value end
        end
    end
end

-- The guild's message of the day as plain text, and any web addresses in it.
local motd, motdLinks = "", {}
local textPending = false -- the info text and message of the day wait for a fight to end

local function InFight()
    return InCombatLockdown and InCombatLockdown() and true or false
end

local function ReadMotd()
    motd, motdLinks = "", {}
    if not GetGuildRosterMOTD then return end
    local ok, text = pcall(GetGuildRosterMOTD)
    if not ok or ns.IsSecret(text) or type(text) ~= "string" then return end
    motd = text:gsub("[|%c]", " "):gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
    for address in motd:gmatch("https?://[%w%-%._~:/%?#%[%]@!%$&'%(%)%*%+,;=%%]+") do
        address = address:gsub("[%.,;%)]+$", ""):sub(1, MAX_LINK)
        if #motdLinks < 4 then motdLinks[#motdLinks + 1] = address end
    end
end

---------------------------------------------------------------------------
-- Reading the roster
---------------------------------------------------------------------------

-- The game has given "away" and "busy" as a number and, on older clients, as text.
local function Status(value)
    if value == 1 or value == 2 then return value end
    if type(value) == "string" then
        if value:find("AFK", 1, true) then return 1 end
        if value:find("DND", 1, true) then return 2 end
    end
    return 0
end

-- When an offline member was last online, from "years, months, days, hours ago".
local function LastOnline(index, now)
    if not GetGuildRosterLastOnline then return nil end
    local ok, years, months, days, hours = pcall(GetGuildRosterLastOnline, index)
    if not ok then return nil end
    local total, any = 0, false
    for _, part in ipairs({ { years, 8766 }, { months, 730.5 }, { days, 24 }, { hours, 1 } }) do
        local value = part[1]
        if ns.IsSecret(value) then return nil end
        if type(value) == "number" then
            total = total + value * part[2]
            any = true
        end
    end
    if not any then return nil end
    return math.floor(now - total * 3600)
end

-- One roster row as a plain table, or nil when it has no name. The second value is
-- true when something in the row was a secret.
local function ReadRow(index, now)
    local r = { pcall(GetGuildRosterInfo, index) }
    if not r[1] then return nil, false end
    local secret = false
    for i = 2, 18 do
        if r[i] ~= nil and ns.IsSecret(r[i]) then
            r[i] = nil
            secret = true
        end
    end
    local name = r[2]
    if type(name) ~= "string" or name == "" then return nil, secret end
    name = ns.ShortName(name)
    local online = r[10] == true or r[10] == 1
    local row = {
        name = name,
        rankName = type(r[3]) == "string" and r[3] or nil,
        rank = type(r[4]) == "number" and r[4] or nil,
        level = (type(r[5]) == "number" and r[5] > 0) and r[5] or nil,
        zone = (type(r[7]) == "string" and r[7] ~= "") and r[7] or nil,
        note = (type(r[8]) == "string" and r[8] ~= "") and r[8] or nil,
        officerNote = (type(r[9]) == "string" and r[9] ~= "") and r[9] or nil,
        online = online,
        status = online and Status(r[11]) or 0,
        class = (type(r[12]) == "string" and r[12]:match("^%u+$")) and r[12] or nil,
        guid = type(r[18]) == "string" and r[18] or nil,
    }
    row.last = online and now or LastOnline(index, now)
    return row, secret
end

-- Brings the snapshot up to date after a full read and returns what changed:
--   { kind = "join",  name =, level =, class = }
--   { kind = "leave", name =, level =, class =, gone = when they were first found missing }
--   { kind = "level", name =, from =, to =, class = }
--   { kind = "rank",  name =, from =, to =, rankName =, class = }   a lower number is a higher rank
--   { kind = "back",  name =, days =, class = }     online again after 30 days or more
-- The first read ever made for a guild only fills the snapshot.
local function UpdateSnapshot(now)
    local s = Saved(true)
    if not s then return {}, nil end
    local since = type(s.at) == "number" and s.at or nil
    local changes = {}
    for key, row in pairs(rows) do
        local m = s.members[key]
        if type(m) ~= "table" then
            m = { first = now }
            s.members[key] = m
            if since then
                changes[#changes + 1] = { kind = "join", name = row.name, level = row.level, class = row.class }
            end
        else
            if row.level and type(m.level) == "number" and row.level > m.level then
                changes[#changes + 1] = { kind = "level", name = row.name, from = m.level, to = row.level, class = row.class or m.class }
            end
            if row.rank and type(m.rank) == "number" and row.rank ~= m.rank then
                changes[#changes + 1] = { kind = "rank", name = row.name, from = m.rank, to = row.rank, rankName = row.rankName, class = row.class or m.class }
            end
            -- Measured to the last read, not to now: after a month away yourself, everyone
            -- would otherwise look like they had just come back.
            if row.online and since and type(m.last) == "number" and since - m.last >= BACK_SECONDS then
                changes[#changes + 1] = { kind = "back", name = row.name, days = math.floor((now - m.last) / 86400), class = row.class or m.class }
            end
        end
        m.name = row.name
        m.level = row.level or m.level
        m.rank = row.rank or m.rank
        m.class = row.class or m.class
        m.last = row.last or m.last
        m.gone = nil
    end
    for key, m in pairs(s.members) do
        if not rows[key] then
            if type(m) ~= "table" then
                s.members[key] = nil
            elseif type(m.gone) ~= "number" then
                m.gone = now
            elseif now - m.gone >= GONE_SECONDS then
                s.members[key] = nil
                changes[#changes + 1] = { kind = "leave", name = m.name or key, level = m.level, class = m.class, gone = m.gone }
            end
        end
    end
    s.at = now
    return changes, since
end

-- Members seen with the addon keep the version they last said hello with, so the
-- roster can show it while they are offline.
local function NotePeers()
    local s = Saved(false)
    if not s then return false end
    local now = time()
    local changed = false
    local function Note(name, version)
        local m = s.members[Key(name)]
        if type(m) ~= "table" then return end
        version = tostring(version or "?"):gsub("[|%c]", ""):sub(1, 12)
        if version == "?" and m.ver then version = m.ver end
        if m.ver ~= version then changed = true end
        m.ver = version
        m.verAt = now
    end
    Note(ns.player.name, ns.VERSION)
    for _, peer in ipairs(ns.Comms.Peers()) do Note(peer.name, peer.version) end
    return changed
end

local function NotifyChange()
    listCache = nil
    for i = 1, #changeListeners do changeListeners[i]() end
end

-- Reads the roster and the info text now. Returns "full", "partial", "secret" or
-- "empty" (no guild, or the game has no roster to give yet).
local function Read()
    readToken = nil
    local guild = ns.GuildName()
    if guild ~= rowsGuild then
        wipe(rows)
        rowsGuild = guild
        stats.fullHere = 0
    end
    -- The game won't let an addon read the guild info text in a fight (and says so
    -- loudly, pcall or not). The lines read before it stand until the fight is over.
    if InFight() then
        textPending = true
    else
        textPending = false
        ReadInfoText()
        ReadMotd()
    end

    local result = "empty"
    local changes, since = {}, nil
    local total
    if guild and GetNumGuildMembers and GetGuildRosterInfo then
        local ok, count = pcall(GetNumGuildMembers)
        if ok and not ns.IsSecret(count) and type(count) == "number" and count > 0 then total = count end
    end
    if total then
        local now = time()
        local fresh, named, secret = {}, 0, false
        for index = 1, total do
            local row, rowSecret = ReadRow(index, now)
            if rowSecret then secret = true end
            if row then
                named = named + 1
                local key = Key(row.name)
                -- A row that hid something keeps what an earlier read learned about it.
                fresh[key] = (rowSecret and rows[key]) or row
            end
        end
        if secret then
            result = "secret"
        elseif named < total then
            result = "partial"
        else
            result = "full"
        end
        if result == "full" then
            rows = fresh
            changes, since = UpdateSnapshot(now)
            stats.fullHere = (stats.fullHere or 0) + 1
            if not stats.firstFullAfter and startedAt then stats.firstFullAfter = now - startedAt end
        else
            for key, row in pairs(fresh) do rows[key] = row end
        end
        stats.total, stats.named = total, named
    end
    stats[result] = (stats[result] or 0) + 1
    stats.last = result
    NotePeers()

    -- first: this is the first full read of this guild since logging in, so `changes`
    -- is what happened since the last session. Members who left while you were away
    -- only show up in a later read, a minute on (see GONE_SECONDS).
    local context = { result = result, first = result == "full" and stats.fullHere == 1, since = since }
    for i = 1, #rosterListeners do rosterListeners[i](changes, context) end
    NotifyChange()
    return result
end

local function ReadSoon()
    stats.events = stats.events + 1
    if not (C_Timer and C_Timer.After) then return Read() end
    local token = {}
    readToken = token
    C_Timer.After(READ_DELAY, function()
        if readToken == token then Read() end
    end)
end

---------------------------------------------------------------------------
-- Questions other files ask
---------------------------------------------------------------------------

-- fn(changes, context) after every roster read. `changes` is empty unless the read was
-- full; context = { result =, first =, since = when the snapshot was last brought up to date }.
function Members.OnRoster(fn)
    rosterListeners[#rosterListeners + 1] = fn
end

-- fn() whenever a record may have changed: a roster read, a crew card, a hello.
function Members.OnChange(fn)
    changeListeners[#changeListeners + 1] = fn
end

-- Asks the game for a fresh roster. The game answers with a roster event, and
-- ignores requests that come too close together.
function Members.Refresh()
    stats.requests = stats.requests + 1
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        pcall(C_GuildInfo.GuildRoster)
    elseif GuildRoster then
        pcall(GuildRoster)
    end
end

-- The roster's rank index for a name (0 is Guild Master), nil if the roster lacks it.
function Members.RankOf(name)
    local row = rows[Key(name)]
    return row and row.rank or nil
end

-- The name as the roster spells it, matched without caring about capitals.
function Members.RosterName(name)
    local row = rows[Key(name)]
    return row and row.name or nil
end

-- How many ranks count as officers according to the guild info text, or nil.
function Members.OfficerRanks()
    return info.officers
end

-- How many ranks may share companion data according to the guild info text, or nil.
function Members.CompanionRanks()
    return info.companion
end

function Members.InfoBlocked(name)
    return info.blocks[Key(name)] == true
end

-- Named in the guild info's "GT private:" line: no data from Blizzard's site is shown
-- for them.
function Members.InfoPrivate(name)
    return info.private[Key(name)] == true
end

-- Sorted, lower-case names from the "GT block:" line.
function Members.InfoBlocks()
    local list = {}
    for name in pairs(info.blocks) do list[#list + 1] = name end
    table.sort(list)
    return list
end

-- { discord =, softres =, addon = }, each a web address or nil: the guild info's lines only.
function Members.Links()
    return info.links
end

-- What the guild calls the feed's page ("GT feed:" in the guild info), and whether
-- that is the guild's own choice or the default.
function Members.FeedName()
    return info.feed or DEFAULT_FEED, info.feed ~= nil
end

-- The guild's cheer, the button on a guildmate's tale ("GT cheer:"), the same way.
function Members.CheerText()
    return info.cheer or DEFAULT_CHEER, info.cheer ~= nil
end

-- The guild's message of the day, as plain text ("" when there is none).
function Members.Motd()
    return motd
end

local LINK_ORDER = { "discord", "softres", "addon" }
local LINK_LABELS = { discord = "Discord", softres = "SoftRes", addon = "Get the addon" }

-- The guild's links as buttons would show them: { { key =, label =, url =, from = }, ... }.
-- Lines in the guild info come first ("info"); a web address in the message of the day
-- fills a gap when it names the place ("motd"), and any other address is a plain "Link".
function Members.LinkList()
    local list, have = {}, {}
    for _, key in ipairs(LINK_ORDER) do
        if info.links[key] then
            list[#list + 1] = { key = key, label = LINK_LABELS[key], url = info.links[key], from = "info" }
            have[key] = true
        end
    end
    for _, address in ipairs(motdLinks) do
        local lower = address:lower()
        local key = (lower:find("discord", 1, true) and "discord") or (lower:find("softres", 1, true) and "softres") or nil
        if key == nil then
            list[#list + 1] = { key = "link", label = "Link", url = address, from = "motd" }
        elseif not have[key] then
            list[#list + 1] = { key = key, label = LINK_LABELS[key], url = address, from = "motd" }
            have[key] = true
        end
    end
    return list
end

-- Has a trustworthy roster been read for this guild since logging in?
function Members.Ready()
    return (stats.fullHere or 0) > 0 and rowsGuild == ns.GuildName()
end

local function Record(key, row, m, peers)
    local name = (row and row.name) or (m and m.name) or key
    local card = ns.Crew.Get(name)
    if card and ns.Mod and ns.Mod.IsBlocked(name) then card = nil end
    local peer = peers[key]
    local isMe = key == Key(ns.player.name)
    -- A sheet from Blizzard's site stands in for a card when there is none. One this
    -- computer's own companion app wrote also replaces a card the member has played
    -- since; one a guildmate shared never replaces a member's own card.
    local api = ns.Companion.Get(name)
    local cardFrom = card and "card" or nil
    local hasCard = card ~= nil
    -- What their own card says about a main (checked against the main's card below).
    local saidMain = card and type(card.main) == "string" and card.main or nil
    local saidKin = card and type(card.kin) == "table" and card.kin or nil
    if api and not isMe and (not card or (not api.from and (card.seen or 0) < api.seen)) then
        card, cardFrom = api, "api"
    end
    return {
        key = key,
        name = name,
        live = row ~= nil, -- false: from the saved snapshot, the roster isn't in yet
        level = (row and row.level) or (m and m.level) or (card and card.level) or nil,
        class = (row and row.class) or (m and m.class) or (card and card.class) or nil,
        rank = (row and row.rank) or (m and m.rank) or nil,
        rankName = row and row.rankName or nil,
        zone = row and row.zone or nil,
        note = row and row.note or nil,
        officerNote = row and row.officerNote or nil,
        online = row and row.online or false,
        status = row and row.status or 0, -- 0 here, 1 away, 2 busy
        last = (row and row.last) or (m and m.last) or nil,
        first = m and m.first or nil,
        guid = row and row.guid or nil,
        card = card,         -- gear, looks and professions: their crew card, or the companion's sheet
        cardFrom = cardFrom, -- "card", "api" or nil
        spec = api and api.spec or nil,
        saidMain = saidMain, saidKin = saidKin,
        -- Filled in by GroupAlts: main (an alt's main, by name), mainFrom ("card",
        -- "note" or "mine") and alts (a main's alts, by name).
        -- The Guild Tales version they last said hello with, and whether they run it now.
        version = (isMe and ns.VERSION) or (peer and peer.version ~= "?" and peer.version) or (m and m.ver) or nil,
        versionAt = m and m.verAt or nil,
        -- A crew card means the addon too, even one that a guildmate passed on.
        hasAddon = isMe or peer ~= nil or (m ~= nil and m.ver ~= nil) or hasCard,
        addonOnline = isMe or peer ~= nil,
        isMe = isMe,
    }
end

---------------------------------------------------------------------------
-- Alts and mains
---------------------------------------------------------------------------

-- The name a guild note gives as this character's main, as typed, or nil. Notes are
-- free text, so only a few plain shapes count:
--   alt of Name     alt: Name     alt - Name     Name's alt     Name alt
local function NoteMain(note)
    if type(note) ~= "string" then return nil end
    note = note:lower()
    local name = note:match("%f[%a]alt%s+of%s+([^,;%.%)%]/]+)")
        or note:match("%f[%a]alts?%s*[:=>%-]+%s*([^,;%.%)%]/]+)")
        or note:match("([^%s,;%(%[]+)'s%s+alt%f[%A]")
        or note:match("^%s*([^%s,;%(%[]+)%s+alt%s*$")
    name = name and name:match("^%s*(.-)%s*$")
    return (name and name ~= "") and name or nil
end

-- Works out who is whose alt and writes it on the records. Three sources, the first
-- that answers wins:
--   mine   your own characters: this account knows them and the main you picked
--   card   their crew cards. An alt's card names its main, and that only counts when
--          the main's own card names itself as main and lists the alt, so nobody can
--          call themselves the guild master's alt. (Both cards come from the same
--          saved data, so they agree once each character has logged in.)
--   note   the guild note, for members without the addon
local function GroupAlts(list)
    local byKey, byFirst, sharing = {}, {}, {}
    for _, member in ipairs(list) do
        byKey[member.key] = member
        local first = member.key:match("^(%S+)")
        if first and first ~= member.key then
            -- A first name stands for a member only when nobody else has it.
            if byFirst[first] == nil then byFirst[first] = member else byFirst[first] = false end
            sharing[first] = sharing[first] or {}
            table.insert(sharing[first], member)
        end
    end

    local target, from = {}, {}

    local myMain = ns.Crew.MyMain()
    local mine = {}
    for _, c in ipairs(ns.Crew.MyCharacters()) do mine[Key(c.name)] = true end
    mine[Key(ns.player.name)] = true

    -- A main by your own choice, or by its own crew card.
    local function KnownMain(member)
        if mine[member.key] then return myMain ~= nil and Key(myMain) == member.key end
        return member.saidMain ~= nil and Key(member.saidMain) == member.key
    end
    -- The member a note names: by full name, else by a first name only they have. A
    -- first name several members share ("Pookie alt" with Pookie Pal, Pookie Pebbles
    -- and Pookie Pox in the guild) stands for the one of them who is a known main.
    local function Find(name)
        local key = Key(name):match("^%s*(.-)%s*$")
        if key == "" then return nil end
        local first = key:match("^(%S+)")
        local found = byKey[key] or byFirst[key] or byKey[first] or byFirst[first]
        if found then return found end
        local main
        for _, member in ipairs(sharing[first] or {}) do
            if KnownMain(member) then
                if main then return nil end -- two mains with that name: no telling which
                main = member
            end
        end
        return main
    end

    for _, member in ipairs(list) do
        local key = member.key
        if mine[key] then
            local main = myMain and byKey[Key(myMain)]
            if main and main ~= member then target[key], from[key] = main, "mine" end
        elseif member.saidMain then
            local main = byKey[Key(member.saidMain)]
            if main and main ~= member and not mine[main.key]
                and main.saidMain and Key(main.saidMain) == main.key and main.saidKin then
                for _, kin in ipairs(main.saidKin) do
                    if Key(kin) == key then
                        target[key], from[key] = main, "card"
                        break
                    end
                end
            end
        end
    end

    for _, member in ipairs(list) do
        local key = member.key
        -- A character whose card or account says it is the main isn't an alt by note.
        local isMain = (mine[key] and myMain ~= nil) or (member.saidMain and Key(member.saidMain) == key)
        if not target[key] and not isMain then
            local main = Find(NoteMain(member.note))
            if main and main ~= member then target[key], from[key] = main, "note" end
        end
    end

    -- An alt of an alt belongs to the main at the end of the chain; a circle of notes
    -- belongs to nobody.
    local alts = {}
    for _, member in ipairs(list) do
        local main, steps = target[member.key], 0
        while main and target[main.key] and steps < 4 do
            main, steps = target[main.key], steps + 1
        end
        if main and (target[main.key] or main == member) then main = nil end
        if main then
            member.main, member.mainFrom = main.name, from[member.key]
            alts[main.key] = alts[main.key] or {}
            table.insert(alts[main.key], member.name)
        end
    end
    for key, names in pairs(alts) do
        table.sort(names)
        byKey[key].alts = names
    end
end

local function BuildList()
    local s = Saved(false)
    local saved = s and s.members or {}
    local peers = {}
    for _, peer in ipairs(ns.Comms.Peers()) do peers[Key(peer.name)] = peer end
    local list = {}
    for key, row in pairs(rows) do
        list[#list + 1] = Record(key, row, type(saved[key]) == "table" and saved[key] or nil, peers)
    end
    if not Members.Ready() then
        -- Until the roster is in, show the members the last session knew about.
        for key, m in pairs(saved) do
            if not rows[key] and type(m) == "table" and not m.gone then
                list[#list + 1] = Record(key, nil, m, peers)
            end
        end
    end
    table.sort(list, function(a, b) return a.key < b.key end)
    GroupAlts(list)
    return list
end

-- Every member, sorted by name. The list and its records are shared: don't change them.
function Members.List()
    if not listCache then
        local list = BuildList()
        local byKey = {}
        for i = 1, #list do byKey[list[i].key] = list[i] end
        listCache = { list = list, byKey = byKey }
    end
    return listCache.list
end

function Members.Get(name)
    Members.List()
    return listCache.byKey[Key(name)]
end

-- Total, online, and how many have been seen with Guild Tales.
function Members.Counts()
    local total, online, addon = 0, 0, 0
    for _, member in ipairs(Members.List()) do
        total = total + 1
        if member.online then online = online + 1 end
        if member.hasAddon then addon = addon + 1 end
    end
    return total, online, addon
end

-- For /gt probe: what the roster reads have looked like this session.
function Members.Debug()
    local s = Saved(false)
    local snapshot = 0
    if s then
        for _ in pairs(s.members) do snapshot = snapshot + 1 end
    end
    local live = 0
    for _ in pairs(rows) do live = live + 1 end
    local links = {}
    for word in pairs(info.links) do links[#links + 1] = word end
    table.sort(links)
    return {
        events = stats.events, requests = stats.requests,
        full = stats.full, partial = stats.partial, secret = stats.secret, empty = stats.empty,
        last = stats.last, total = stats.total, named = stats.named,
        firstFullAfter = stats.firstFullAfter,
        rows = live, snapshot = snapshot, ready = Members.Ready(),
        officers = info.officers, blocks = #Members.InfoBlocks(), links = table.concat(links, " "),
    }
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------

function Members.Start()
    startedAt = time()
    ns.On("GUILD_ROSTER_UPDATE", ReadSoon)
    ns.On("PLAYER_GUILD_UPDATE", ReadSoon)
    ns.On("GUILD_MOTD", function()
        if InFight() then
            textPending = true
            return
        end
        ReadMotd()
        NotifyChange()
    end)
    -- Out of a fight: what it held back is read now.
    ns.On("PLAYER_REGEN_ENABLED", function()
        if not textPending then return end
        textPending = false
        ReadInfoText()
        ReadMotd()
        NotifyChange()
    end)
    ns.Crew.OnChange(NotifyChange)
    ns.Companion.OnChange(NotifyChange)
    ns.Comms.OnPeersChanged(function()
        NotePeers()
        NotifyChange()
    end)
    -- A peer is first noticed before their hello has been read; the version follows.
    ns.Comms.OnHello(function()
        if NotePeers() then NotifyChange() end
    end)

    Read()
    Members.Refresh()

    if C_Timer and C_Timer.NewTicker then
        local ticks = 0
        C_Timer.NewTicker(POLL_SECONDS, function()
            ticks = ticks + 1
            local watching = (ns.UI and ns.UI.IsShown()) or (ns.GuildTab and ns.GuildTab.IsShown())
            if watching or ticks % POLL_IDLE_EVERY == 0 then Members.Refresh() end
        end)
    end
end
