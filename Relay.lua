-- The relay: passes the companion app's sheets (Companion.lua) between guildmates, so
-- one member running the app is enough for everyone with Guild Tales to see them.
--
-- What comes from Blizzard's website can't be checked by whoever receives it, so sheets
-- are only taken from members of a rank the guild trusts: the officer ranks, or the
-- top N ranks when the guild info has a line "GT companion: N" (0 switches sharing
-- off). The sender's rank is looked up on the roster, as Moderation.lua does. A trusted
-- member who was sent the sheets can pass them on too, so they keep moving when the
-- member with the app is offline. Everyone else keeps what they are sent and passes
-- nothing on.
--
-- A guild's sheets are hundreds of messages, so nothing is sent that wasn't asked for:
--
--   1  D  id  count  digest                     "I hold `count` sheets; all of them
--                                               together hash to `digest`". Sent a while
--                                               after logging in and after someone else
--                                               does. One message.
--   1  N  id  holder  digest                    "holder, list them": from someone the
--                                               digest was news to
--   1  I  id  digest  part  parts  entries      the list: one entry of 18 characters per
--                                               sheet (member id, revision, hash)
--   1  W  id  holder  memberId  memberId ...    "holder, send me these"
--   1  Y  id  memberId  revision  hash  part  parts  text
--                                               a sheet, in as many pieces as it takes
--
-- All of it goes to the whole guild, like everything else, so one answer serves
-- everyone who was missing the same thing, and a member who hears someone else ask
-- doesn't ask again. A digest that turned out to hold nothing new is remembered and
-- never asked about again. Versions before 0.6 ignore every one of these.
--
-- Crew cards travel the same way (Crew.lua keeps each one whole, with a revision), so
-- a member's card reaches guildmates who were offline when it was sent. The same ranks
-- pass them on, for the same reason: a card that someone else hands over can't be
-- checked against anything. Cards change far more often than sheets, so they are a
-- list of their own with a digest of their own: a new piece of gear somewhere doesn't
-- make anyone fetch the list of sheets again. Their D also waits until the cards of
-- members who are online have gone round by themselves, so only the rest is asked for.
local ADDON, ns = ...

local Relay = {}
ns.Relay = Relay

local ENTRY = 18            -- characters per index entry: id 6, revision 6, hash 6
local PER_INDEX = 11        -- entries per I message
local CHUNK = 200           -- bytes of sheet text per Y message
local PER_WANT = 25         -- ids per W message
local MAX_PARTS = 40        -- most pieces one sheet may come in
local MAX_INDEX_PARTS = 200 -- most I messages one list may come in (2200 sheets)
local MAX_OUT = 4000        -- most messages waiting here to be sent
local DRIP_SECONDS = 3      -- how often waiting messages are fed to Comms' queue
local DRIP_COUNT = 3        -- how many each time: Comms sends about one a second
local DRIP_ROOM = 9         -- ...and only while its queue is shorter than this
local LOGIN_DELAY = 40      -- seconds after login before the first D (plus up to 30)
local HELLO_DELAY = 20      -- seconds after someone's hello before a D for them (plus up to 20)
local ASK_DELAY = 3         -- seconds before asking for a list (plus up to 7)
local WANT_DELAY = 2        -- seconds before asking for sheets (plus up to 6)
local QUIET = 15            -- seconds one answer covers repeat requests for
local ASK_QUIET = 45        -- seconds a request heard from anyone stops this client repeating it
local RETRY = 60            -- seconds before looking again for a list that never came
local STALE = 600           -- seconds before half-received pieces are thrown away
local KEEP_DONE = 40        -- digests remembered as holding nothing new
local CARDS_LATER = 70      -- seconds more before a D about cards: live cards go round first
local CARDS_LOGIN = 110     -- ...and after logging in: time to catch up before saying what is held

local KINDS = { "sheets", "cards" } -- the two lists: Companion.lua's lines, Crew.lua's cards
local index = {}            -- [kind] = what this client holds, as a list: { entries = {}, text =, digest =, count = }
local out, outHead = {}, 1  -- messages waiting to be fed to Comms: { text =, id = the member a sheet is about }
local waiting = {}          -- [memberId] = pieces of that sheet still waiting in `out`
local dripping = false
local announceToken = {}    -- [kind] = the D that is scheduled, if any
local announceFor = {}      -- [kind] = when the hello (or login) it is for happened
local heard = {}            -- [digest] = when a D with it was last heard or sent
local offers = {}           -- [sender] = { digest =, tries = } the latest D from each holder
local early = {}            -- [sender] = fields of a D that came before the roster was in
local asked = {}            -- [digest] = when its list was last asked for by anyone, or seen arriving
local lists = {}            -- [digest] = { parts = {}, total =, got =, at =, from =, entries =, tries = }
local listSent = {}         -- [digest] = when this client last sent that list
local wanted = {}           -- [memberId] = when it was last asked for, by anyone
local served = {}           -- [memberId] = when this client last sent it
local pieces = {}           -- [sender .. id] = { rev =, hash =, total =, parts = {}, got =, at = }
local pieceCount = 0
local refused = {}          -- [memberId .. hash] = true for a sheet that arrived whole and failed its checks
local counts = { sent = 0, kept = 0, cards = 0 } -- for /gt companion

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"

-- A time as six base-36 characters.
local function Base36(n)
    local text = ""
    for _ = 1, 6 do
        local digit = n % 36
        text = DIGITS:sub(digit + 1, digit + 1) .. text
        n = math.floor(n / 36)
    end
    return text
end

---------------------------------------------------------------------------
-- Who is trusted
---------------------------------------------------------------------------

-- How many ranks may share sheets: the guild info's "GT companion" line, or the
-- officer ranks without one.
function Relay.Ranks()
    return ns.Members.CompanionRanks() or ns.Mod.OfficerRanks()
end

-- true, false, or nil when the roster doesn't know this member (yet).
local function Trusted(name)
    local rank = ns.Members.RankOf(ns.ShortName(name))
    if rank == nil then return nil end
    return rank < Relay.Ranks()
end

---------------------------------------------------------------------------
-- What this client holds
---------------------------------------------------------------------------

local function Index(kind)
    if not index[kind] then
        local entries = {}
        local docs = kind == "cards" and ns.Crew.Docs() or ns.Companion.Docs()
        for _, doc in ipairs(docs) do
            entries[#entries + 1] = doc.id .. Base36(doc.rev) .. doc.hash
        end
        table.sort(entries)
        local text = table.concat(entries)
        index[kind] = { kind = kind, entries = entries, text = text, count = #entries, digest = ns.Companion.Digest(text) }
    end
    return index[kind]
end

-- The list of this client's that a digest stands for, or nil.
local function Mine(digest)
    for _, kind in ipairs(KINDS) do
        local mine = Index(kind)
        if mine.count > 0 and mine.digest == digest then return mine end
    end
    return nil
end

-- This client passes that list on: its rank is trusted, the roster is in, it holds some.
local function IsHolder(kind)
    return ns.Members.Ready() and Trusted(ns.player.name) == true and Index(kind).count > 0
end

-- A line by its relay id, whichever of the two files it belongs to.
local function Doc(id)
    return ns.Companion.Doc(id) or ns.Crew.Doc(id)
end

local function Wants(id, rev, hash)
    return ns.Companion.Wants(id, rev, hash) or ns.Crew.Wants(id, rev, hash)
end

---------------------------------------------------------------------------
-- Sending, a little at a time
---------------------------------------------------------------------------

local function Drip()
    dripping = false
    local fed = 0
    while out[outHead] and fed < DRIP_COUNT and ns.Comms.Backlog() < DRIP_ROOM do
        local m = out[outHead]
        ns.Comms.Queue(m.text)
        out[outHead] = nil
        outHead = outHead + 1
        fed = fed + 1
        counts.sent = counts.sent + 1
        if m.id then
            waiting[m.id] = (waiting[m.id] or 1) - 1
            if waiting[m.id] <= 0 then
                -- The whole sheet has gone: requests in the next moments are covered.
                waiting[m.id] = nil
                served[m.id] = time()
            end
        end
    end
    if out[outHead] then
        dripping = true
        ns.After(DRIP_SECONDS, Drip)
    else
        out, outHead = {}, 1
    end
end

local function Push(text, id)
    out[#out + 1] = { text = text, id = id }
    if id then waiting[id] = (waiting[id] or 0) + 1 end
    if not dripping then
        dripping = true
        ns.After(DRIP_SECONDS, Drip)
    end
end

local function Message(code, ...)
    return ns.Comms.Pack(ns.Comms.PROTOCOL, code, ns.Comms.NewMessageId(), ...)
end

-- "I hold these": one message, unless a holder with the very same sheets has said so
-- since `since`.
local function Announce(since, kind)
    if not IsHolder(kind) then return end
    local mine = Index(kind)
    if heard[mine.digest] and heard[mine.digest] >= since then return end
    heard[mine.digest] = time()
    ns.Comms.Queue(Message("D", mine.count, mine.digest))
end

-- Schedules a D for whoever came online at `since`, unless one is already on its way.
local function AnnounceSoon(delay, since, kind)
    announceFor[kind] = since -- the D that is on its way has to reach this one too
    if announceToken[kind] then return end
    local token = {}
    announceToken[kind] = token
    ns.After(delay, function()
        if announceToken[kind] ~= token then return end
        announceToken[kind] = nil
        Announce(announceFor[kind], kind)
    end)
end

local function SendList(mine)
    if listSent[mine.digest] and time() - listSent[mine.digest] < QUIET then return end
    listSent[mine.digest] = time()
    local parts = math.ceil(mine.count / PER_INDEX)
    for part = 1, parts do
        local from = (part - 1) * PER_INDEX + 1
        Push(Message("I", mine.digest, part, parts, table.concat(mine.entries, "", from, math.min(from + PER_INDEX - 1, mine.count))))
    end
end

local function SendSheet(doc)
    local text, chunks, pos = doc.text, {}, 1
    while pos <= #text do
        local stop = math.min(pos + CHUNK - 1, #text)
        -- Never cut a character of several bytes in two.
        while stop < #text and stop > pos do
            local byte = text:byte(stop + 1)
            if byte < 128 or byte >= 192 then break end
            stop = stop - 1
        end
        chunks[#chunks + 1] = text:sub(pos, stop)
        pos = stop + 1
    end
    if #chunks > MAX_PARTS or #out - outHead + 1 + #chunks > MAX_OUT then return end
    local rev = Base36(doc.rev)
    for part, chunk in ipairs(chunks) do
        Push(Message("Y", doc.id, rev, doc.hash, part, #chunks, chunk), doc.id)
    end
end

---------------------------------------------------------------------------
-- Asking for what is missing
---------------------------------------------------------------------------

-- Digests whose lists held nothing this client wanted, kept between sessions.
local function Done()
    local guild = ns.GuildName()
    if not guild or not ns.db then return {} end
    if type(ns.db.sheetsDone) ~= "table" then ns.db.sheetsDone = {} end
    if type(ns.db.sheetsDone[guild]) ~= "table" then ns.db.sheetsDone[guild] = {} end
    return ns.db.sheetsDone[guild]
end

local function MarkDone(digest)
    local done = Done()
    done[digest] = time()
    local list = {}
    for d, at in pairs(done) do list[#list + 1] = { d = d, at = type(at) == "number" and at or 0 } end
    if #list > KEEP_DONE then
        table.sort(list, function(a, b) return a.at > b.at end)
        for i = KEEP_DONE + 1, #list do done[list[i].d] = nil end
    end
    lists[digest] = nil
end

-- The ids in a list that would be news here.
local function Missing(list)
    local ids = {}
    for pos = 1, #list.entries, ENTRY do
        local id = list.entries:sub(pos, pos + 5)
        local rev = tonumber(list.entries:sub(pos + 6, pos + 11), 36)
        local hash = list.entries:sub(pos + 12, pos + 17)
        if rev and not refused[id .. hash] and Wants(id, rev, hash) then ids[#ids + 1] = id end
    end
    return ids
end

-- Asks the holder for whatever in its list is still missing and nobody has asked for
-- lately, then looks again later: once more for anything that never arrived.
local function AskForSheets(digest)
    local list = lists[digest]
    if not list or not list.entries or not ns.Members.Ready() then return end
    local missing = Missing(list)
    if #missing == 0 then return MarkDone(digest) end
    local now, ids = time(), {}
    for _, id in ipairs(missing) do
        if not wanted[id] or now - wanted[id] >= ASK_QUIET then
            ids[#ids + 1] = id
            wanted[id] = now
        end
    end
    local holder = ns.ShortName(list.from)
    for from = 1, #ids, PER_WANT do
        ns.Comms.Queue(Message("W", holder, table.concat(ids, "\t", from, math.min(from + PER_WANT - 1, #ids))))
    end
    list.tries = (list.tries or 0) + 1
    if list.tries > 3 then return end
    -- Sheets arrive at about one message a second, behind whatever else is waiting.
    ns.After(ASK_QUIET + 15 + #missing * 4, function()
        if lists[digest] == list then AskForSheets(digest) end
    end)
end

-- A holder said what it holds. If that is news, ask for its list (unless someone
-- else just did, or the list is already here).
local function Consider(sender)
    local offer = offers[sender]
    if not offer or not ns.Members.Ready() then return end
    local digest = offer.digest
    if Done()[digest] or Mine(digest) then return end
    local list = lists[digest]
    if list and list.entries then
        -- Its list is here already. If asking its first holder got nowhere, ask this one.
        if (list.tries or 0) > 3 then
            list.tries, list.from = 0, sender
            AskForSheets(digest)
        end
        return
    end
    offer.tries = (offer.tries or 0) + 1
    if offer.tries > 3 then return end
    local now = time()
    if not asked[digest] or now - asked[digest] >= ASK_QUIET then
        asked[digest] = now
        ns.Comms.Queue(Message("N", ns.ShortName(sender), digest))
    end
    ns.After(RETRY, function()
        if offers[sender] == offer then Consider(sender) end
    end)
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------

local function ValidDigest(digest)
    return type(digest) == "string" and #digest == 12 and digest:match("^%x+$") ~= nil
end

local function ValidMemberId(id)
    return type(id) == "string" and #id == 6 and id:match("^%x+$") ~= nil
end

local function OnDigest(f, sender)
    local count, digest = ns.Comms.Number(f[4], 0, 100000), f[5]
    if not count or not ValidDigest(digest) then return end
    local trusted = Trusted(sender)
    if trusted == nil and not ns.Members.Ready() then
        early[sender] = f -- the roster isn't in: look again when it is
        return
    end
    if not trusted then return end
    heard[digest] = time()
    local offer = { digest = digest }
    offers[sender] = offer
    ns.After(ASK_DELAY + math.random() * 7, function()
        if offers[sender] == offer then Consider(sender) end
    end)
end

local function OnNeed(f, sender)
    local holder, digest = f[4], f[5]
    if type(holder) ~= "string" or not ValidDigest(digest) then return end
    asked[digest] = time()
    if holder ~= ns.player.name or not ns.Members.Ready() or Trusted(ns.player.name) ~= true then return end
    local mine = Mine(digest)
    if mine then
        heard[digest] = time()
        SendList(mine)
    else
        -- What this client holds changed since it said so: say so again.
        for _, kind in ipairs(KINDS) do Announce(time() - QUIET, kind) end
    end
end

local function OnList(f, sender)
    local digest, entries = f[4], f[7]
    local part, total = ns.Comms.Number(f[5], 1, MAX_INDEX_PARTS), ns.Comms.Number(f[6], 1, MAX_INDEX_PARTS)
    if not ValidDigest(digest) or not part or not total or part > total then return end
    if type(entries) ~= "string" or #entries == 0 or #entries % ENTRY ~= 0 or not entries:match("^[0-9a-z]+$") then return end
    if not Trusted(sender) then return end
    asked[digest] = time() -- it is arriving: nobody needs to ask
    if Done()[digest] then return end
    local list = lists[digest]
    if not list or list.total ~= total or list.from ~= sender then
        if list and list.entries then return end
        list = { parts = {}, total = total, got = 0, at = time(), from = sender }
        lists[digest] = list
    end
    if list.entries or list.parts[part] then return end
    list.parts[part] = entries
    list.got = list.got + 1
    if list.got < total then return end
    local text = table.concat(list.parts)
    if ns.Companion.Digest(text) ~= digest then
        lists[digest] = nil
        return
    end
    list.entries, list.parts = text, nil
    ns.After(WANT_DELAY + math.random() * 6, function()
        if lists[digest] == list then AskForSheets(digest) end
    end)
end

local function OnWant(f, sender)
    local holder = f[4]
    if type(holder) ~= "string" then return end
    local now = time()
    local mine = holder == ns.player.name and ns.Members.Ready() and Trusted(ns.player.name) == true
    for i = 5, math.min(#f, 4 + PER_WANT * 2) do
        local id = f[i]
        if ValidMemberId(id) then
            wanted[id] = now
            -- Not again while it is still waiting to go, or has only just gone.
            if mine and not waiting[id] and (not served[id] or now - served[id] >= QUIET) then
                local doc = Doc(id)
                if doc then SendSheet(doc) end
            end
        end
    end
end

local function OnSheet(f, sender)
    local id, hash, chunk = f[4], f[6], f[9]
    local rev = type(f[5]) == "string" and #f[5] == 6 and f[5]:match("^[0-9a-z]+$") and tonumber(f[5], 36) or nil
    local part, total = ns.Comms.Number(f[7], 1, MAX_PARTS), ns.Comms.Number(f[8], 1, MAX_PARTS)
    if not ValidMemberId(id) or not ValidMemberId(hash) or not rev or not part or not total or part > total then return end
    if type(chunk) ~= "string" or chunk == "" or #f > 9 then return end
    if not ns.Members.Ready() or not Trusted(sender) then return end
    if refused[id .. hash] or not Wants(id, rev, hash) then return end -- held already, or not for keeping
    local key = sender .. id
    local now = time()
    local p = pieces[key]
    if not p or p.rev ~= rev or p.hash ~= hash or p.total ~= total or now - p.at > STALE then
        if not p then pieceCount = pieceCount + 1 end
        if pieceCount > 80 then
            -- Throw away sheets whose other pieces never came.
            for k, old in pairs(pieces) do
                if now - old.at > STALE then
                    pieces[k] = nil
                    pieceCount = pieceCount - 1
                end
            end
        end
        p = { rev = rev, hash = hash, total = total, parts = {}, got = 0, at = now }
        pieces[key] = p
    end
    if p.parts[part] then return end
    p.parts[part] = chunk
    p.got = p.got + 1
    if p.got < total then return end
    pieces[key] = nil
    pieceCount = pieceCount - 1
    local text, from = table.concat(p.parts), ns.ShortName(sender)
    -- The id says whose it is: a sheet or a list of recipe names, or else a crew card.
    if ns.Companion.Wants(id, rev, hash) then
        if ns.Companion.Accept(text, rev, hash, from) then counts.kept = counts.kept + 1 else refused[id .. hash] = true end
    elseif ns.Crew.Accept(text, rev, hash, from) then
        counts.cards = counts.cards + 1
    else
        refused[id .. hash] = true -- don't ask for it again this session
    end
end

---------------------------------------------------------------------------
-- /gt companion
---------------------------------------------------------------------------

-- `status` is Companion.Status().
function Relay.Print(status)
    local ranks = Relay.Ranks()
    local how = ns.Members.CompanionRanks() and "the guild info's GT companion line" or "the officer ranks; a line \"GT companion: 3\" in the guild info changes it"
    if ranks == 0 then
        ns.Print("sharing is switched off for this guild (GT companion: 0 in the guild info): each member sees only what their own app wrote.")
        return
    end
    local who = ranks == 1 and "the Guild Master" or ("the top " .. ranks .. " ranks")
    if not ns.Members.Ready() then
        ns.Print("sheets are shared by " .. who .. " (" .. how .. "). The roster isn't in yet, so nothing is passed on for now.")
    elseif Trusted(ns.player.name) then
        if Index("sheets").count > 0 then
            ns.Print("you share these with the guild: sheets are taken from " .. who .. " (" .. how .. "), and your rank is one of them. Guildmates ask for what they lack; nothing is sent unasked.")
        else
            ns.Print("your rank may share sheets with the guild (" .. who .. ": " .. how .. "), but you hold none yet.")
        end
    elseif status.mine > 0 then
        ns.Print("only you see what your app wrote: the guild takes shared sheets from " .. who .. " (" .. how .. ").")
    else
        ns.Print("sheets are shared by " .. who .. " (" .. how .. ").")
    end
    -- Crew cards go the same way, from the same ranks.
    local whole, passedOn = ns.Crew.Held()
    if whole > 0 then
        local own = whole - passedOn
        ns.Print("crew cards: " .. whole .. " held whole (" .. own .. " heard from " .. (own == 1 and "its member" or "their members") .. ", "
            .. passedOn .. " passed on by a guildmate)."
            .. (ns.Members.Ready() and Trusted(ns.player.name) and " Your rank passes them on to members who were offline when they were sent." or ""))
    end
    local queued = #out - outHead + 1
    if counts.sent > 0 or counts.kept > 0 or counts.cards > 0 or queued > 0 then
        ns.Print("this session: " .. counts.kept .. (counts.kept == 1 and " sheet" or " sheets") .. " received, "
            .. (counts.cards > 0 and (counts.cards .. (counts.cards == 1 and " crew card, " or " crew cards, ")) or "") .. counts.sent
            .. (counts.sent == 1 and " message" or " messages") .. " sent" .. (queued > 0 and (", " .. queued .. " waiting to go") or "") .. ".")
    end
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------

function Relay.Start()
    local Comms = ns.Comms
    Comms.Handle("D", OnDigest)
    Comms.Handle("N", OnNeed)
    Comms.Handle("I", OnList)
    Comms.Handle("W", OnWant)
    Comms.Handle("Y", OnSheet)

    local function Forget() index = {} end
    ns.Companion.OnChange(Forget)
    ns.Members.OnChange(Forget) -- which also hears every change to a crew card

    -- The roster is in: look at what holders said before it was.
    ns.Members.OnRoster(function()
        if not ns.Members.Ready() or not next(early) then return end
        local waiting = early
        early = {}
        for sender, f in pairs(waiting) do OnDigest(f, sender) end
    end)

    -- Someone logged in: tell them what is on offer, a little after they settle.
    Comms.OnHello(function(_, isReply)
        if isReply then return end
        local delay = HELLO_DELAY + math.random() * 20
        AnnounceSoon(delay, time(), "sheets")
        AnnounceSoon(delay + CARDS_LATER, time(), "cards")
    end)
    Comms.OnJoinedGuild(function()
        AnnounceSoon(LOGIN_DELAY, time(), "sheets")
        AnnounceSoon(LOGIN_DELAY + CARDS_LOGIN, time(), "cards")
    end)
    local delay = LOGIN_DELAY + math.random() * 30
    AnnounceSoon(delay, time(), "sheets")
    AnnounceSoon(delay + CARDS_LOGIN, time(), "cards")
end
