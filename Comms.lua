-- Guild sync: tales travel between guildmates on the guild's hidden addon channel.
--
-- Wire format, protocol 1: tab-separated fields, 255 bytes at most.
--
-- Live, as things happen:
--   1  L  id  class  itemString  itemName  quality  crafted(0/1)
--   1  U  id  class  level
--   1  P  id  class  professionName  skill  iconFileID
--   1  A  id  class  achievementID  achievementName  legacyPoints
--   1  C  id  taleId                "nice catch!" on that tale
--   1  H  session  version          "hello, I just logged in" (everyone answers with h)
--   1  h  session  version          "I'm here too"
--   1  X  id  class  kindCode  ...      a test tale (/gt test send): the live fields for
--                                      that kind. Shown, never stored or re-shared.
--                                      Versions before 0.4.1 ignore it.
--
-- Catch-up, for tales missed while offline:
--   1  Q  id  targetSession  mode  age     "send me tales from the last `age` seconds"
--                                          mode a = every tale you hold, o = only your own
--   1  S  id  queryId  mode  age  more  delay    the answer, then one tale per line:
--      kind  id  class  who  ageSeconds  ...the same fields as the live message
--
-- Catch-up sends ages, not clock times, so two computers with different clocks agree.
-- `delay` is how long the answer waited in the sender's queue; it is added to each age.
-- Answers go to the whole guild: anyone else who was missing those tales gets them too.
--
-- Everything received is treated as untrusted: fields are length-capped, numbers are
-- range-checked and "|" is stripped so nobody can smuggle escape codes into the window.
local ADDON, ns = ...

local Comms = {}
ns.Comms = Comms

local PROTOCOL = "1"
local MAX_BYTES = 255
local PUMP_SECONDS = 3
local PUMP_BUDGET = 3       -- messages per pump: about the rate the game's throttle refills
local GIVE_UP_SECONDS = 600 -- a message that still can't be sent after 10 minutes is dropped
local MAX_QUEUE = 120

local SYNC_VERSION = "0.2.0" -- first version that answers catch-up queries
local MAX_AGE = 7 * 86400    -- catch-up never reaches further back than a week
local MAX_TALES = 60         -- most tales one answer carries
local BODY_MAX = 208         -- bytes left for tales after the longest S header (45 bytes)
local SERVE_QUIET = 30       -- seconds an answer covers repeat queries for

local KIND_CODE = { loot = "L", level = "U", prof = "P", legacy = "A" }

local session = ns.NewId()
local sent = {}    -- [id] = true for messages this client sent (its own echoes are ignored)
local queue = {}   -- { text = } or { head =, body = }, plus at: waiting for their turn, a throttle or a lockdown
local pumping = false
local peers = {}   -- [fullName] = { name =, version =, session = } guildmates seen with the addon
local peerListeners = {}
local helloListeners = {} -- called as fn(sender, isReply) for every hello
local joinListeners = {}  -- called as fn() when this character joins a guild mid-session
local extensions = {}     -- [code] = fn(fields, sender): message kinds other files handle
local toldNewer = false

local previousOnline -- when this account was last online in this guild before this session; false: never
local general = nil  -- the catch-up asked for at login: { age =, qid =, tries =, asked =, answered = }
local wants = {}     -- [fullName] = { age = } own-tales queries waiting to be sent to a peer who just logged in
local served = {}    -- [mode] = { at =, age = } the last answer this client gave
local caughtUp = 0
local summaryToken

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function Clean(text, maxLen)
    text = tostring(text or ""):gsub("[|%c]", "")
    return text:sub(1, maxLen or 80)
end

local function Split(text, separator)
    separator = separator or "\t"
    local fields, n = {}, 0
    for field in (text .. separator):gmatch("(.-)" .. separator) do
        n = n + 1
        fields[n] = field
    end
    return fields
end

local function Pack(...)
    local parts = {}
    for i = 1, select("#", ...) do
        local value = select(i, ...)
        parts[i] = value == nil and "" or tostring(value)
    end
    return table.concat(parts, "\t")
end

local function Number(text, low, high)
    local n = tonumber(text)
    if not n or n ~= n then return nil end
    n = math.floor(n)
    if n < low or n > high then return nil end
    return n
end

local function ValidId(id)
    return type(id) == "string" and #id <= 16 and id:match("^%x+$") ~= nil
end

local function ValidClass(class)
    if type(class) == "string" and #class <= 20 and class:match("^%u+$") then return class end
    return nil
end

local function VersionNumber(version)
    local a, b, c = tostring(version):match("^(%d+)%.(%d+)%.?(%d*)")
    return (tonumber(a) or 0) * 1000000 + (tonumber(b) or 0) * 1000 + (tonumber(c) or 0)
end

local function Lockdown()
    local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
    if not f then return false end
    local ok, on = pcall(f)
    return ok and not ns.IsSecret(on) and on == true
end

local function PeersChanged()
    for i = 1, #peerListeners do peerListeners[i]() end
end

-- Notes that this guildmate runs the addon, whatever message told us so.
local function Touch(sender)
    local peer = peers[sender]
    if not peer then
        peer = { name = ns.ShortName(sender), version = "?" }
        peers[sender] = peer
        PeersChanged()
    end
    return peer
end

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------

-- What the game said about the last send, for /gt who: { at =, what = }.
local lastSend = nil

-- Refusals that mean "wait and try again". Anything else will never succeed, so the
-- message is dropped instead of blocking everything queued behind it.
local RETRY = { AddonMessageThrottle = true, ChannelThrottle = true, GeneralError = true, NotInGuild = true }

local function ResultName(result)
    local results = Enum and Enum.SendAddonMessageResult
    if type(results) == "table" then
        for name, value in pairs(results) do
            if value == result then return name end
        end
    end
    return nil
end

-- true: sent (or can never be sent, so stop trying). false: try again later.
local function TrySend(text)
    local send = C_ChatInfo and C_ChatInfo.SendAddonMessage
    if not send then return true end
    if not ns.InGuild() then return true end
    if Lockdown() then
        lastSend = { at = time(), what = "waiting: the game is blocking addon messages right now" }
        return false
    end
    local ok, result = pcall(send, ns.PREFIX, text, "GUILD")
    if not ok then
        lastSend = { at = time(), what = "dropped a message the game rejected: " .. tostring(result) }
        return true
    end
    if ns.IsSecret(result) or result == nil or result == true then
        lastSend = { at = time(), what = "sent" }
        return true
    end
    local results = Enum and Enum.SendAddonMessageResult
    local success = results and results.Success
    if success == nil then success = 0 end
    if result == success then
        lastSend = { at = time(), what = "sent" }
        return true
    end
    local name = ResultName(result)
    if not name or RETRY[name] then
        lastSend = { at = time(), what = "waiting: " .. (name or ("result " .. tostring(result))) }
        return false
    end
    lastSend = { at = time(), what = "dropped a message the game refused: " .. name }
    return true
end

-- A catch-up answer is finished only as it leaves, so it can say how long it waited.
local function Wire(m, now)
    if m.text then return m.text end
    return m.head .. "\t" .. (now - m.at) .. "\n" .. m.body
end

local function Pump()
    local now = time()
    local budget = PUMP_BUDGET
    while queue[1] and budget > 0 do
        local m = queue[1]
        if now - m.at > GIVE_UP_SECONDS then
            table.remove(queue, 1)
        elseif TrySend(Wire(m, now)) then
            table.remove(queue, 1)
            budget = budget - 1
        else
            break
        end
    end
    if queue[1] then
        ns.After(PUMP_SECONDS, Pump)
    else
        pumping = false
    end
end

-- Background traffic (catch-up answers, crew cards, trophy counts) is `paced`: it
-- trickles out in turn. Live messages go ahead of it.
local function Enqueue(m)
    if #queue >= MAX_QUEUE then table.remove(queue) end
    m.at = time()
    local pos = #queue + 1
    if not m.paced then
        pos = 1
        while queue[pos] and not queue[pos].paced do pos = pos + 1 end
    end
    table.insert(queue, pos, m)
    if not pumping then
        pumping = true
        ns.After(PUMP_SECONDS, Pump)
    end
end

-- Goes out at once when it can; otherwise waits in the queue.
local function Send(text)
    if #text > MAX_BYTES then return end
    local liveWaiting = queue[1] ~= nil and not queue[1].paced
    if not liveWaiting and TrySend(text) then return end
    Enqueue({ text = text })
end

-- The fields after the common ones. `bare` cuts a loot tale's item string to its id.
local function Payload(tale, bare)
    local kind = tale.kind
    if kind == "loot" then
        local item = tale.item
        if bare then item = item:match("^item:%d+") or "item:0" end
        return Pack(item, Clean(tale.name), tale.q, tale.crafted and 1 or 0)
    elseif kind == "level" then
        return tostring(tale.level)
    elseif kind == "prof" then
        return Pack(Clean(tale.prof, 40), tale.skill, tale.icon)
    elseif kind == "legacy" then
        return Pack(tale.ach, Clean(tale.name), tale.pts or 0)
    end
end

-- Shares one of this character's own tales with the guild.
function Comms.Broadcast(tale)
    local code = KIND_CODE[tale.kind]
    if not code then return end
    local text, short
    if tale.test then
        text = Pack(PROTOCOL, "X", tale.id, tale.class, code, Payload(tale, false))
        short = Pack(PROTOCOL, "X", tale.id, tale.class, code, Payload(tale, true))
    else
        text = Pack(PROTOCOL, code, tale.id, tale.class, Payload(tale, false))
        short = Pack(PROTOCOL, code, tale.id, tale.class, Payload(tale, true))
    end
    if #text > MAX_BYTES and tale.kind == "loot" then text = short end
    sent[tale.id] = true
    Send(text)
end

-- "Nice catch!": tells the guild this character cheered that tale.
function Comms.Cheer(tale)
    if not tale.id or not ns.Feed.Cheer(tale.id, ns.player.name) then return end
    if tale.sample then return end
    local id = ns.NewId()
    sent[id] = true
    Send(Pack(PROTOCOL, "C", id, tale.id))
end

local helloAt -- when this client last said hello (not counting replies)

local function SendHello(reply)
    if not reply then helloAt = time() end
    sent[session] = true
    Send(Pack(PROTOCOL, reply and "h" or "H", session, ns.VERSION))
end

---------------------------------------------------------------------------
-- Decoding
---------------------------------------------------------------------------

-- Fills the tale from fields f[i]..., for the kind with that wire code.
local function DecodePayload(tale, code, f, i)
    if code == "L" then
        local item = f[i]
        if type(item) ~= "string" or #item > 160 or not item:match("^item:%d[%d:%-]*$") then return false end
        tale.kind, tale.item = "loot", item
        tale.name = Clean(f[i + 1])
        tale.q = Number(f[i + 2], 0, 6)
        tale.crafted = f[i + 3] == "1" or nil
        return tale.name ~= "" and tale.q ~= nil
    elseif code == "U" then
        tale.kind = "level"
        tale.level = Number(f[i], 1, 200)
        return tale.level ~= nil
    elseif code == "P" then
        tale.kind = "prof"
        tale.prof = Clean(f[i], 40)
        tale.skill = Number(f[i + 1], 1, 2000)
        tale.icon = Number(f[i + 2], 1, 99999999)
        return tale.prof ~= "" and tale.skill ~= nil
    elseif code == "A" then
        tale.kind = "legacy"
        tale.ach = Number(f[i], 1, 99999999)
        tale.name = Clean(f[i + 1])
        tale.pts = Number(f[i + 2], 0, 50) or 0
        return tale.name ~= ""
    end
    return false
end

local function DecodeLive(f, sender)
    if not ValidId(f[3]) then return nil end
    local tale = { id = f[3], t = time(), who = ns.ShortName(sender), class = ValidClass(f[4]), g = ns.GuildName() }
    if f[2] == "X" then
        tale.test = true
        if not DecodePayload(tale, f[5], f, 6) then return nil end
    elseif not DecodePayload(tale, f[2], f, 5) then
        return nil
    end
    return tale
end

local function DecodeRecord(r, delay)
    if not ValidId(r[2]) then return nil end
    local who = Clean(r[4], 40)
    local age = Number(r[5], 0, MAX_AGE + 86400)
    if who == "" or not age then return nil end
    local tale = { id = r[2], t = time() - age - delay, who = who, class = ValidClass(r[3]), g = ns.GuildName() }
    if not DecodePayload(tale, r[1], r, 6) then return nil end
    if who == ns.player.name then tale.own = true end
    return tale
end

---------------------------------------------------------------------------
-- Catch-up: asking
---------------------------------------------------------------------------

-- Remembers when this account was last online in this guild, for the next login.
local function Stamp()
    local guild = ns.GuildName()
    if not guild then return end
    local last = ns.db.lastOnline
    if type(last) ~= "table" then
        last = {}
        ns.db.lastOnline = last
    end
    if previousOnline == nil then previousOnline = last[guild] or false end
    last[guild] = time()
end

-- How far back this client's gap reaches, in seconds.
local function SinceAge(full)
    if full or not previousOnline then return MAX_AGE end
    local age = time() - previousOnline + 120
    if age < 600 then age = 600 end
    if age > MAX_AGE then age = MAX_AGE end
    return age
end

local function CanSync(peer)
    return peer.session ~= nil and VersionNumber(peer.version) >= VersionNumber(SYNC_VERSION)
end

local function Ask(fullName, mode, age)
    local peer = peers[fullName]
    if not peer or not peer.session then return nil end
    local qid = ns.NewId()
    sent[qid] = true
    Send(Pack(PROTOCOL, "Q", qid, peer.session, mode, age))
    return qid
end

-- Asks one online guildmate for everything; if they stay silent, tries two more.
local function AskSomeone(g)
    if g ~= general or g.answered or g.tries >= 3 then return false end
    local pool = {}
    for fullName, peer in pairs(peers) do
        if CanSync(peer) and not g.asked[fullName] then pool[#pool + 1] = fullName end
    end
    if #pool == 0 then return false end
    table.sort(pool)
    local pick = pool[math.random(#pool)]
    g.asked[pick] = true
    g.tries = g.tries + 1
    g.qid = Ask(pick, "a", g.age)
    ns.After(40, function() AskSomeone(g) end)
    return true
end

-- `full` asks for the whole week again (the /gt sync command).
function Comms.CatchUp(full)
    Stamp()
    general = { age = SinceAge(full), tries = 0, asked = {}, answered = false }
    return AskSomeone(general)
end

-- A guildmate just logged in. They may hold tales of their own that nobody online has
-- (told while they played alone), so ask for those once they've settled in.
local function WantOwnTales(sender)
    Stamp()
    local want = { age = SinceAge(false) }
    wants[sender] = want
    ns.After(20 + math.random() * 30, function()
        if wants[sender] ~= want then return end -- answered meanwhile, or asked afresh
        wants[sender] = nil
        Ask(sender, "o", want.age)
    end)
end

local function QueueSummary()
    local token = {}
    summaryToken = token
    ns.After(5, function()
        if summaryToken ~= token or caughtUp == 0 then return end
        ns.Print("caught up on " .. caughtUp .. (caughtUp == 1 and " tale" or " tales") .. " you missed.")
        caughtUp = 0
    end)
end

local function OnBatch(f, body, sender)
    local mode = f[5]
    local age = Number(f[6], 0, MAX_AGE) or 0
    local delay = Number(f[8], 0, GIVE_UP_SECONDS + 60) or 0
    local added = 0
    for record in (body .. "\n"):gmatch("(.-)\n") do
        if record ~= "" then
            local tale = DecodeRecord(Split(record), delay)
            if tale and ns.Feed.Add(tale, true) then added = added + 1 end
        end
    end
    Touch(sender)

    -- An answer to anyone settles our own questions if it reaches back far enough.
    local want = wants[sender]
    if want and age >= want.age then wants[sender] = nil end
    if general and (f[4] == general.qid or (mode == "a" and age >= general.age)) then
        general.answered = true
    end

    if added > 0 then
        caughtUp = caughtUp + added
        QueueSummary()
    end
end

---------------------------------------------------------------------------
-- Catch-up: answering
---------------------------------------------------------------------------

-- One line of an answer, or nil if the tale can't be made to fit.
local function Record(tale, age)
    local code = KIND_CODE[tale.kind]
    if not code or not tale.id then return nil end
    local record = Pack(code, tale.id, tale.class, Clean(tale.who, 40), age, Payload(tale, false))
    if #record > BODY_MAX and tale.kind == "loot" then
        record = Pack(code, tale.id, tale.class, Clean(tale.who, 40), age, Payload(tale, true))
    end
    if #record > BODY_MAX then return nil end
    return record
end

local function Serve(qid, mode, age)
    local now = time()
    -- A recent answer that reached at least as far back already covers this query:
    -- it went to the whole guild, the asker included.
    local all, own = served.a, served.o
    if all and now - all.at < SERVE_QUIET and all.age >= age then return end
    if mode == "o" and own and now - own.at < SERVE_QUIET and own.age >= age then return end
    local guild = ns.GuildName()
    if not guild then return end
    served[mode] = { at = now, age = age }

    local records = {}
    local feed = ns.db.feed -- newest first
    for i = 1, #feed do
        if #records >= MAX_TALES then break end
        local tale = feed[i]
        local taleAge = now - (tale.t or 0)
        if taleAge > age then break end
        if taleAge < 0 then taleAge = 0 end
        -- Seen tales stay with the client that worked them out: each has its own roster.
        if tale.g == guild and not tale.sample and not tale.test and not tale.seen and (mode == "a" or tale.own) then
            local record = Record(tale, taleAge)
            if record then records[#records + 1] = record end
        end
    end

    -- Pack the lines into as few messages as they fit. An empty answer is still sent,
    -- so the asker knows not to try someone else.
    local bodies, lines, size = {}, {}, 0
    for _, record in ipairs(records) do
        if #lines > 0 and size + #record + 1 > BODY_MAX then
            bodies[#bodies + 1] = table.concat(lines, "\n")
            lines, size = {}, 0
        end
        lines[#lines + 1] = record
        size = size + #record + 1
    end
    bodies[#bodies + 1] = table.concat(lines, "\n")

    -- Answers always take their turn in the queue, so a long one trickles out instead
    -- of tripping the game's throttle.
    for i, body in ipairs(bodies) do
        local id = ns.NewId()
        sent[id] = true
        Enqueue({ head = Pack(PROTOCOL, "S", id, qid, mode, age, i < #bodies and 1 or 0), body = body, paced = true })
    end
end

local function OnQuery(f, sender)
    if f[4] ~= session or not ValidId(f[3]) then return end
    local mode = f[5]
    if mode ~= "a" and mode ~= "o" then return end
    local age = Number(f[6], 60, MAX_AGE)
    if not age then return end
    Touch(sender)
    Serve(f[3], mode, age)
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------

local function OnHello(f, sender, isReply)
    local version = Clean(f[4], 12)
    local peer = Touch(sender)
    peer.version = version
    if ValidId(f[3]) then peer.session = f[3] end
    if not toldNewer and VersionNumber(version) > VersionNumber(ns.VERSION) then
        toldNewer = true
        ns.Print("a newer version (" .. version .. ") is out - ask " .. peer.name .. " where to get it.")
    end
    if not isReply then
        -- Stagger the answers so a full guild doesn't all reply in the same instant.
        ns.After(1 + math.random() * 4, function() SendHello(true) end)
        if CanSync(peer) then WantOwnTales(sender) end
    end
    for i = 1, #helloListeners do helloListeners[i](sender, isReply) end
end

local function OnCheer(f, sender)
    if not ValidId(f[3]) or not ValidId(f[4]) then return end
    Touch(sender)
    ns.Feed.Cheer(f[4], ns.ShortName(sender))
end

local function OnMessage(prefix, text, channel, sender)
    if ns.IsSecret(prefix) or ns.IsSecret(text) or ns.IsSecret(channel) or ns.IsSecret(sender) then return end
    if prefix ~= ns.PREFIX or channel ~= "GUILD" then return end
    if type(text) ~= "string" or type(sender) ~= "string" then return end
    -- Only catch-up answers have more than one line.
    local head, body = text:match("^([^\n]*)\n?(.*)$")
    local f = Split(head)
    if f[1] ~= PROTOCOL then return end -- a newer protocol: not ours to guess at
    if f[3] and sent[f[3]] then return end -- our own message coming back
    if ns.Mod and ns.Mod.IsBlocked(ns.ShortName(sender)) then return end
    local code = f[2]
    if code == "H" or code == "h" then return OnHello(f, sender, code == "h") end
    if code == "Q" then return OnQuery(f, sender) end
    if code == "S" then return OnBatch(f, body, sender) end
    if code == "C" then return OnCheer(f, sender) end
    local extension = extensions[code]
    if extension then
        Touch(sender)
        return extension(f, sender)
    end
    local tale = DecodeLive(f, sender)
    if not tale then return end
    Touch(sender)
    ns.Feed.Add(tale)
end

-- "%s has gone offline." -> a pattern that captures the name.
local function OfflinePattern()
    local fmt = _G.ERR_FRIEND_OFFLINE_S
    if type(fmt) ~= "string" then return nil end
    local pattern = fmt:gsub("%%%d+%$", "%%"):gsub("%%s", "\1")
    pattern = pattern:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    pattern = pattern:gsub("\1", "(.+)")
    return "^" .. pattern .. "$"
end

---------------------------------------------------------------------------
-- For other files (Crew.lua) that send their own kinds of message
---------------------------------------------------------------------------

Comms.PROTOCOL = PROTOCOL
Comms.MAX_BYTES = MAX_BYTES
Comms.Clean, Comms.Split, Comms.Pack, Comms.Number = Clean, Split, Pack, Number

-- Handles every message whose second field is `code`. Old versions ignore the kind.
function Comms.Handle(code, fn)
    extensions[code] = fn
end

function Comms.OnHello(fn)
    helloListeners[#helloListeners + 1] = fn
end

-- Called when this character joins a guild after logging in (an invite, a guild
-- change): anything that was shared at login went nowhere and should go out again.
function Comms.OnJoinedGuild(fn)
    joinListeners[#joinListeners + 1] = fn
end

-- An id for a new message; its echo from the guild channel will be ignored.
function Comms.NewMessageId()
    local id = ns.NewId()
    sent[id] = true
    return id
end

-- Goes out at once when it can (ahead of background traffic).
function Comms.SendNow(text)
    Send(text)
end

-- Sends in turn, paced, behind anything already waiting.
function Comms.Queue(text)
    if #text <= MAX_BYTES then Enqueue({ text = text, paced = true }) end
end

-- How many messages are waiting to go out. The queue holds a limited number and drops
-- what doesn't fit, so a file with a lot to send (Relay.lua) feeds it a few at a time.
function Comms.Backlog()
    return #queue
end

---------------------------------------------------------------------------
-- Peers
---------------------------------------------------------------------------

function Comms.OnPeersChanged(fn)
    peerListeners[#peerListeners + 1] = fn
end

-- Sorted list of guildmates seen online with the addon (not counting you).
function Comms.Peers()
    local list = {}
    for _, peer in pairs(peers) do
        list[#list + 1] = peer
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

function Comms.PrintPeers()
    local list = Comms.Peers()
    if #list == 0 then
        ns.Print("no other guildmates online with Guild Tales yet.")
        -- Say why, so "just you" can be told apart from a problem.
        if not helloAt then
            ns.Print("  you haven't said hello yet: that happens 8 seconds after loading, and answers take a few more.")
        else
            ns.Print("  you said hello " .. (time() - helloAt) .. " seconds ago; anyone online with Guild Tales answers within about 5.")
        end
        if #queue > 0 then
            ns.Print("  " .. #queue .. (#queue == 1 and " message is" or " messages are") .. " waiting to go out.")
        end
        if lastSend then
            ns.Print("  last send, " .. (time() - lastSend.at) .. " seconds ago: " .. lastSend.what .. ".")
        end
        -- A hello or its answers may have been lost: ask again.
        if helloAt and time() - helloAt >= 30 then
            SendHello(false)
            ns.Print("  said hello again: try /gt who in a few seconds.")
        end
        return
    end
    local names = {}
    for i, peer in ipairs(list) do
        names[i] = peer.name .. " (" .. peer.version .. ")"
    end
    ns.Print(#list .. " online with Guild Tales: " .. table.concat(names, ", "))
end

---------------------------------------------------------------------------
-- Joining and leaving a guild mid-session
---------------------------------------------------------------------------

-- The guild hello went out to: its name, true (in a guild whose name the game hasn't
-- told us yet), false (not in a guild), or nil (the login hello hasn't gone out yet).
local greeted = nil
local joinToken

local function CurrentGuild()
    if not ns.InGuild() then return false end
    return ns.GuildName() or true
end

local function ForgetPeers()
    local had = next(peers) ~= nil
    peers, wants, served = {}, {}, {}
    general = nil
    if had then PeersChanged() end
end

-- Greets a guild this character just joined, as if it had logged in there.
local function Joined()
    local token = {}
    joinToken = token
    greeted = true -- so roster updates while we wait don't start this over
    -- The guild's name can lag a moment behind joining; wait for it so tales and
    -- cards get filed under the right guild.
    local tries = 0
    local function Go()
        if joinToken ~= token or not ns.InGuild() then return end
        local guild = ns.GuildName()
        if not guild and tries < 10 then
            tries = tries + 1
            ns.After(2, Go)
            return
        end
        greeted = guild or true
        previousOnline = nil -- worked out afresh for this guild (a new one: its whole week)
        SendHello(false)
        ns.After(12, function()
            if joinToken == token then Comms.CatchUp(false) end
        end)
        for i = 1, #joinListeners do joinListeners[i]() end
    end
    ns.After(2, Go)
end

local function CheckGuild()
    if greeted == nil then return end -- still logging in: the login hello covers it
    local now = CurrentGuild()
    if now == greeted then return end
    if now == false then
        -- Left the guild (or was removed): its members are no longer peers.
        greeted = false
        joinToken = nil
        ForgetPeers()
    elseif greeted == false then
        Joined() -- joined a guild
    elseif now == true then
        return   -- same guild, its name just isn't known this instant
    elseif greeted == true then
        greeted = now -- the name of the guild we're in just arrived
    else
        -- Moved straight from one guild to another.
        ForgetPeers()
        Joined()
    end
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------

function Comms.Start()
    local register = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix
    if register then pcall(register, ns.PREFIX) end
    ns.On("CHAT_MSG_ADDON", OnMessage)
    ns.On("PLAYER_LOGOUT", Stamp)

    local offline = OfflinePattern()
    if offline then
        ns.On("CHAT_MSG_SYSTEM", function(text)
            if ns.IsSecret(text) or type(text) ~= "string" then return end
            local name = text:match(offline)
            if not name then return end
            local changed = false
            for fullName, peer in pairs(peers) do
                if peer.name == name or fullName == name then
                    peers[fullName] = nil
                    wants[fullName] = nil
                    changed = true
                end
            end
            if changed then PeersChanged() end
        end)
    end

    -- Joining or leaving a guild mid-session. The login hello below only reaches the
    -- guild the character was in at the time; without this, someone invited later
    -- stays invisible to everyone until they reload.
    ns.On("PLAYER_GUILD_UPDATE", CheckGuild)
    ns.On("GUILD_ROSTER_UPDATE", CheckGuild)

    -- Say hello once the login rush has passed, then ask what we missed once the
    -- crew has had time to answer.
    ns.After(8, function()
        greeted = CurrentGuild()
        SendHello(false)
    end)
    ns.After(20, function() Comms.CatchUp(false) end)
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(60, Stamp) end
end
