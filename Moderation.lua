-- Moderation: lets officers remove wrong or malicious data for the whole guild.
--
-- Trust comes from the game, not from the message: the server names the real sender
-- of every addon message, and the guild roster gives that sender's rank. An action is
-- obeyed only when the character who sent it holds an officer rank right now. Nothing
-- is ever obeyed on someone else's say-so, so a member can't relay or forge a removal.
--
-- Who is an officer: the top OFFICER_RANKS ranks (Guild Master is rank 0). A line in
-- the guild info text changes that, since only trusted ranks can edit the info text:
--   FT officers: 3          the top three ranks
--   FT block: Name, Name    these members are blocked, no officer online needed
--
-- Wire format (see Comms.lua for the basics):
--   1  M  msgId  actionId  action  target  by  ageSeconds  detail
--      action  t  remove the tale with id `target`
--              w  remove everything from member `target` (tales, crew card, counts)
--              b  block member `target`: their messages are ignored, their data hidden
--              u  unblock member `target`
--      by      the officer who took the action (for the log; a re-send keeps it)
--      detail  plain text for the log, such as what the removed tale said
--
-- Each client remembers what was removed, so catch-up can't bring it back, and an
-- officer online re-sends the active actions when a guildmate logs in.
local ADDON, ns = ...

local Mod = {}
ns.Mod = Mod

local OFFICER_RANKS = 2            -- Guild Master and the rank below
local REMEMBER = 9 * 86400         -- removals outlive catch-up's one-week reach
local MAX_LOG = 100
local MAX_RESEND = 40
local RESEND_COOLDOWN = 300
local PENDING_SECONDS = 120        -- how long an action waits for the roster to name its sender's rank
local WIPE_MARGIN = 120            -- caught-up tale times are approximate

local ranks = {}       -- [short name, lowercased] = rank index, from the roster
local rosterNames = {} -- [lowercased] = the name as the roster spells it
local infoRanks        -- officer ranks from the guild info text, nil when it has none
local infoBlocks = {}  -- [lowercased name] = true, from the guild info text
local pending = {}     -- { f =, sender =, at = } actions waiting for the roster
local lastResend = 0   -- when this client last re-sent the list, or saw an officer do it

---------------------------------------------------------------------------
-- Saved state, per guild
---------------------------------------------------------------------------

-- { actions = { [actionId] = { t =, a =, target =, by =, detail = } },
--   log = { { t =, text = }, ... } newest last, kept after the actions themselves expire }
local function State()
    local guild = ns.GuildName()
    if not guild or not ns.db then return nil end
    if type(ns.db.mod) ~= "table" then ns.db.mod = {} end
    local s = ns.db.mod[guild]
    if type(s) ~= "table" then
        s = {}
        ns.db.mod[guild] = s
    end
    if type(s.actions) ~= "table" then s.actions = {} end
    if type(s.log) ~= "table" then s.log = {} end
    return s
end

local function Key(name)
    return type(name) == "string" and name:lower() or ""
end

-- The latest block or unblock decides; tale removals and wipes expire.
local function Prune(s)
    local now = time()
    local latestBlock = {}
    for aid, act in pairs(s.actions) do
        if type(act) ~= "table" or type(act.t) ~= "number" then
            s.actions[aid] = nil
        elseif act.a == "b" or act.a == "u" then
            local k = Key(act.target)
            local prev = latestBlock[k]
            if not prev or s.actions[prev].t < act.t then
                if prev then s.actions[prev] = nil end
                latestBlock[k] = aid
            else
                s.actions[aid] = nil
            end
        elseif now - act.t > REMEMBER then
            s.actions[aid] = nil
        end
    end
end

---------------------------------------------------------------------------
-- Ranks
---------------------------------------------------------------------------

local function Short(name)
    if type(name) ~= "string" or ns.IsSecret(name) then return nil end
    return ns.ShortName(name)
end

local function ReadRoster()
    if not (GetNumGuildMembers and GetGuildRosterInfo) then return end
    local ok, total = pcall(GetNumGuildMembers)
    if not ok or ns.IsSecret(total) or type(total) ~= "number" then return end
    wipe(ranks)
    wipe(rosterNames)
    for i = 1, total do
        local okRow, name, _, rankIndex = pcall(GetGuildRosterInfo, i)
        local short = okRow and Short(name)
        if short and type(rankIndex) == "number" and not ns.IsSecret(rankIndex) then
            ranks[Key(short)] = rankIndex
            rosterNames[Key(short)] = short
        end
    end
end

local function ReadInfoText()
    infoRanks = nil
    wipe(infoBlocks)
    if not GetGuildInfoText then return end
    local ok, text = pcall(GetGuildInfoText)
    if not ok or type(text) ~= "string" or ns.IsSecret(text) then return end
    for line in (text .. "\n"):gmatch("(.-)\n") do
        local lower = line:lower()
        local count = lower:match("^%s*ft%s+officers%s*:%s*(%d+)")
        if count then
            count = tonumber(count)
            if count and count >= 1 and count <= 10 then infoRanks = count end
        end
        local names = lower:match("^%s*ft%s+block%s*:%s*(.-)%s*$")
        if names then
            for name in names:gmatch("[^,]+") do
                name = name:match("^%s*(.-)%s*$")
                if name ~= "" then infoBlocks[name] = true end
            end
        end
    end
end

-- The roster's rank index for a name (0 is Guild Master), nil if the roster lacks it.
function Mod.RankOf(name)
    return ranks[Key(Short(name))]
end

function Mod.OfficerRanks()
    return infoRanks or OFFICER_RANKS
end

-- true, false, or nil when the roster doesn't know this sender (yet).
local function SenderIsOfficer(sender)
    local rank = ranks[Key(Short(sender))]
    if rank == nil then return nil end
    return rank < Mod.OfficerRanks()
end

function Mod.IsOfficer()
    if IsGuildLeader then
        local ok, leader = pcall(IsGuildLeader)
        if ok and not ns.IsSecret(leader) and leader then return true end
    end
    if not GetGuildInfo then return false end
    local ok, _, _, rankIndex = pcall(GetGuildInfo, "player")
    if not ok or type(rankIndex) ~= "number" or ns.IsSecret(rankIndex) then return false end
    return rankIndex < Mod.OfficerRanks()
end

---------------------------------------------------------------------------
-- Questions other files ask
---------------------------------------------------------------------------

function Mod.IsBlocked(name)
    local k = Key(name)
    if k == "" then return false end
    if infoBlocks[k] then return true end
    local s = State()
    if not s then return false end
    for _, act in pairs(s.actions) do
        if act.a == "b" and Key(act.target) == k then return true end
    end
    return false
end

-- true when a tale arriving now must not be kept: blocked teller, or told before
-- an officer removed everything from them.
function Mod.Rejects(tale)
    if Mod.IsBlocked(tale.who) then return true end
    local s = State()
    if not s then return false end
    local k = Key(tale.who)
    for _, act in pairs(s.actions) do
        if act.a == "w" and Key(act.target) == k and (tale.t or 0) <= act.t + WIPE_MARGIN then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Applying actions
---------------------------------------------------------------------------

local function Plain(text, maxLen)
    return ns.Comms.Clean(text, maxLen or 80)
end

-- "Finn: Arcanite Fishing Pole" - what a tale said, without colours or links.
local function TaleSummary(tale)
    local what
    if tale.kind == "loot" then what = tale.name
    elseif tale.kind == "level" then what = "level " .. tostring(tale.level)
    elseif tale.kind == "prof" then what = tostring(tale.skill) .. " " .. tostring(tale.prof)
    elseif tale.kind == "legacy" then what = tale.name
    end
    return Plain(tostring(tale.who) .. ": " .. tostring(what or tale.kind), 70)
end

local function Apply(act)
    if act.a == "t" then
        ns.Feed.Remove(act.target)
        ns.db.removed[act.target] = act.t
    elseif act.a == "w" then
        local k = Key(act.target)
        ns.Feed.RemoveWhere(function(tale) return Key(tale.who) == k and (tale.t or 0) <= act.t + WIPE_MARGIN end)
        if k == Key(ns.player.name) then
            -- It's us: an honest addon drops its own counts too.
            ns.Stats.Reset()
        else
            ns.Crew.Forget(act.target)
        end
    end
    -- Blocks need no work here: IsBlocked is asked every time something is shown.
end

local listeners = {}
function Mod.OnChange(fn) listeners[#listeners + 1] = fn end
local function Notify()
    for i = 1, #listeners do listeners[i]() end
    if ns.UI then ns.UI.Refresh() end
    if ns.GuildTab then ns.GuildTab.Refresh() end
    if ns.CrewUI then ns.CrewUI.Refresh() end
    if ns.TrophyUI then ns.TrophyUI.Refresh() end
end

local ACTION_TEXT = { t = "removed a tale", w = "removed everything from", b = "blocked", u = "unblocked" }

local function Describe(act)
    local text = act.by .. " " .. (ACTION_TEXT[act.a] or "?")
    if act.a == "t" then
        if act.detail and act.detail ~= "" then text = text .. " (" .. act.detail .. ")" end
    else
        text = text .. " " .. act.target
    end
    return text
end

-- Records an action and carries it out. Returns false if it was already known.
local function Record(aid, act, announce)
    local s = State()
    if not s or s.actions[aid] then return false end
    if act.a == "b" or act.a == "u" then
        -- A re-sent block from before a later unblock (or the reverse) changes nothing.
        local k = Key(act.target)
        for _, known in pairs(s.actions) do
            if (known.a == "b" or known.a == "u") and Key(known.target) == k and known.t >= act.t then return false end
        end
    end
    s.actions[aid] = act
    s.log[#s.log + 1] = { t = act.t, text = Describe(act) }
    while #s.log > MAX_LOG do table.remove(s.log, 1) end
    Prune(s)
    Apply(act)
    Notify()
    if announce then ns.Print(Describe(act) .. ".") end
    return true
end

---------------------------------------------------------------------------
-- Wire
---------------------------------------------------------------------------

local function Wire(aid, act)
    local Comms = ns.Comms
    local age = math.max(0, time() - act.t)
    return Comms.Pack(Comms.PROTOCOL, "M", Comms.NewMessageId(), aid, act.a,
        Plain(act.target, 40), Plain(act.by, 40), age, Plain(act.detail or "", 70))
end

local function ValidAction(a)
    return a == "t" or a == "w" or a == "b" or a == "u"
end

local function Handle(f, sender)
    local Comms = ns.Comms
    local aid, a = f[4], f[5]
    if type(aid) ~= "string" or #aid > 16 or not aid:match("^%x+$") or not ValidAction(a) then return end
    local target = Plain(f[6], 40)
    if target == "" then return end
    if a == "t" and not target:match("^%x+$") then return end

    local officer = SenderIsOfficer(sender)
    if officer == nil then
        -- The roster may not be in yet; ask for it and try again when it arrives.
        if #pending < 50 then pending[#pending + 1] = { f = f, sender = sender, at = time() } end
        if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
        return
    end
    if not officer then return end

    local age = Comms.Number(f[8], 0, 10 * 365 * 86400) or 0
    local by = Plain(f[7], 40)
    if by == "" then by = Short(sender) or "?" end
    lastResend = time() -- an officer is active: no need for us to re-send just now
    Record(aid, { t = time() - age, a = a, target = target, by = by, detail = Plain(f[9] or "", 70) }, age < 60)
end

local function RetryPending()
    if #pending == 0 then return end
    local waiting = pending
    pending = {}
    local now = time()
    for _, p in ipairs(waiting) do
        if now - p.at < PENDING_SECONDS then
            if SenderIsOfficer(p.sender) == nil then
                pending[#pending + 1] = p
            else
                Handle(p.f, p.sender)
            end
        end
    end
end

-- An officer takes an action: carried out here, then told to the guild.
local function Take(a, target, detail)
    if not Mod.IsOfficer() then
        ns.Print("only the top " .. Mod.OfficerRanks() .. " guild ranks can do that.")
        return false
    end
    local aid = ns.NewId()
    local act = { t = time(), a = a, target = target, by = ns.player.name, detail = detail }
    if not Record(aid, act, false) then return false end
    ns.Comms.SendNow(Wire(aid, act))
    return true
end

-- Someone just logged in: an officer re-sends what's in force, in case they missed it.
local function ResendSoon()
    if not Mod.IsOfficer() or time() - lastResend < RESEND_COOLDOWN then return end
    ns.After(30 + math.random() * 30, function()
        if time() - lastResend < RESEND_COOLDOWN then return end
        lastResend = time()
        local s = State()
        if not s then return end
        Prune(s)
        local list = {}
        for aid, act in pairs(s.actions) do list[#list + 1] = { aid = aid, act = act } end
        table.sort(list, function(x, y) return x.act.t > y.act.t end)
        for i = 1, math.min(#list, MAX_RESEND) do
            ns.Comms.Queue(Wire(list[i].aid, list[i].act))
        end
    end)
end

---------------------------------------------------------------------------
-- What officers and members call
---------------------------------------------------------------------------

function Mod.RemoveTale(tale)
    if not tale or not tale.id or tale.sample then return false end
    return Take("t", tale.id, TaleSummary(tale))
end

-- The name as the guild spells it, matched without caring about capitals.
function Mod.ResolveName(text)
    text = (text or ""):match("^%s*(.-)%s*$")
    if text == "" then return nil end
    local k = Key(text)
    if rosterNames[k] then return rosterNames[k] end
    for _, card in ipairs(ns.Crew.List(true)) do
        if Key(card.name) == k then return card.name end
    end
    for _, tale in ipairs(ns.db.feed) do
        if Key(tale.who) == k then return tale.who end
    end
    return nil
end

-- Newest first: { text =, t = }
function Mod.Log()
    local s = State()
    local out = {}
    if not s then return out end
    for i = #s.log, 1, -1 do
        if type(s.log[i]) == "table" then out[#out + 1] = s.log[i] end
    end
    table.sort(out, function(x, y) return (x.t or 0) > (y.t or 0) end)
    return out
end

local function Status()
    ns.Print("moderation: the top " .. Mod.OfficerRanks() .. " guild ranks are officers"
        .. (infoRanks and " (set in the guild info text)." or " (add 'FT officers: 3' to the guild info text to change it)."))
    ns.Print("you " .. (Mod.IsOfficer() and "are" or "are not") .. " an officer.")
    local blocked = {}
    local s = State()
    if s then
        for _, act in pairs(s.actions) do
            if act.a == "b" then blocked[#blocked + 1] = act.target end
        end
    end
    for name in pairs(infoBlocks) do blocked[#blocked + 1] = name .. " (info text)" end
    table.sort(blocked)
    ns.Print("blocked: " .. (#blocked > 0 and table.concat(blocked, ", ") or "nobody") .. ".")
    ns.Print("  /ft mod wipe Name - remove everything from a member, for everyone")
    ns.Print("  /ft mod block Name, /ft mod unblock Name - ignore a member, or stop ignoring them")
    ns.Print("  /ft mod log - what officers have removed")
    ns.Print("  right-click a tale - remove it for everyone")
end

-- `/ft mod ...`, with `rest` in its original capitals.
function Mod.Command(rest)
    local verb, arg = (rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    verb = verb:lower()
    if verb == "" then return Status() end
    if verb == "log" then
        local log = Mod.Log()
        if #log == 0 then
            ns.Print("nothing has been removed.")
            return
        end
        ns.Print("moderation log, newest first:")
        for i = 1, math.min(#log, 20) do
            ns.Print("  " .. date("%a %d %b %H:%M", log[i].t) .. "  " .. log[i].text)
        end
        return
    end
    if verb ~= "wipe" and verb ~= "block" and verb ~= "unblock" then return Status() end
    if arg == "" then
        ns.Print("use /ft mod " .. verb .. " Name.")
        return
    end
    local name = Mod.ResolveName(arg)
    if not name then
        if verb == "unblock" then
            name = arg
        else
            ns.Print("no guildmate called " .. arg .. " found. Check the spelling.")
            return
        end
    end
    if verb == "wipe" then
        if Take("w", name, "") then ns.Print("removed everything from " .. name .. " for everyone online.") end
    elseif verb == "block" then
        if Mod.IsBlocked(name) then
            ns.Print(name .. " is already blocked.")
        elseif Take("b", name, "") then
            ns.Print(name .. " is blocked: everyone online ignores their tales, card and counts.")
        end
    else
        if not Mod.IsBlocked(name) then
            ns.Print(name .. " isn't blocked.")
        elseif infoBlocks[Key(name)] then
            ns.Print(name .. " is blocked in the guild info text; take them out of the 'FT block:' line there.")
        elseif Take("u", name, "") then
            ns.Print(name .. " is no longer blocked.")
        end
    end
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------

function Mod.Start()
    ns.Comms.Handle("M", Handle)
    local s = State()
    if s then Prune(s) end
    ns.On("GUILD_ROSTER_UPDATE", function()
        ReadRoster()
        ReadInfoText()
        RetryPending()
        Notify()
    end)
    ns.On("PLAYER_GUILD_UPDATE", function()
        ReadRoster()
        ReadInfoText()
    end)
    ns.Comms.OnHello(function(_, isReply)
        if not isReply then ResendSoon() end
    end)
    ReadRoster()
    ReadInfoText()
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        pcall(C_GuildInfo.GuildRoster)
    elseif GuildRoster then
        pcall(GuildRoster)
    end
end
