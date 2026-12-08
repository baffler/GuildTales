-- Trophy Wall numbers: each character counts its own deeds, shares the counts with
-- the guild, and the boards rank whatever cards this client holds.
--
-- Wire format (see Comms.lua for the basics):
--   1  T  id  week  key=total:thisWeek  key=total:thisWeek ...
--
-- Counting starts when a character first runs this version; nothing is back-filled.
-- The week turns over on Tuesday 15:00 UTC.
local ADDON, ns = ...

local Stats = {}
ns.Stats = Stats

local WEEK = 7 * 86400
local WEEK_OFFSET = 5 * 86400 + 15 * 3600 -- 1 Jan 1970 was a Thursday; this lands on Tuesday 15:00 UTC
local SHARE_DELAY = 90                    -- counts change often; share at most this often
local GREET_COOLDOWN = 300
local MAX_VALUE = 1000000000

local COUNTED = {
    fish = true, tales = true, cheersIn = true, cheersOut = true,
    loot = true, legacy = true, quests = true, deaths = true,
}

-- The boards, in the order the Trophies tab lists them. `card` boards read the crew
-- card (level, professions) and have no weekly version.
Stats.BOARDS = {
    { key = "fish", title = "Master Angler", label = "Fish caught", icon = "Interface\\Icons\\Trade_Fishing" },
    { key = "tales", title = "Storyteller", label = "Tales told", icon = "Interface\\Icons\\INV_Misc_Book_09" },
    { key = "cheersIn", title = "Crowd Favourite", label = "Cheers received", icon = "Interface\\Icons\\INV_Misc_Horn_01" },
    { key = "cheersOut", title = "Good Sport", label = "Cheers given", icon = "Interface\\Icons\\INV_Letter_15" },
    { key = "loot", title = "Treasure Hunter", label = "Rare or better items landed", icon = "Interface\\Icons\\INV_Misc_Bag_10" },
    { key = "legacy", title = "Living Legend", label = "Legacy points earned", icon = "Interface\\Icons\\INV_Crown_01" },
    { key = "quests", title = "Adventurer", label = "Quests completed", icon = "Interface\\Icons\\INV_Misc_Map_01" },
    { key = "deaths", title = "Spirit Healer's Regular", label = "Deaths", icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01" },
    { key = "level", title = "Veteran", label = "Level", card = true, icon = "Interface\\Icons\\INV_Misc_PocketWatch_01" },
    { key = "profs", title = "Jack of All Trades", label = "Total profession skill", card = true, icon = "Interface\\Icons\\Trade_Engineering" },
}

local listeners = {}
local shareToken
local lastGreet = 0
local lastFish = 0

function Stats.OnChange(fn)
    listeners[#listeners + 1] = fn
end

local function Notify()
    for i = 1, #listeners do listeners[i]() end
end

function Stats.Week(t)
    return math.floor(((t or time()) - WEEK_OFFSET) / WEEK)
end

-- This character's counts, with the weekly ones cleared when the week has turned.
local function Mine()
    local s = ns.char.stats
    if type(s) ~= "table" then
        s = {}
        ns.char.stats = s
    end
    if type(s.total) ~= "table" then s.total = {} end
    if type(s.weekly) ~= "table" then s.weekly = {} end
    local week = Stats.Week()
    if s.week ~= week then
        s.week = week
        s.weekly = {}
    end
    return s
end

-- A copy, for the crew card.
function Stats.Snapshot()
    local s = Mine()
    local copy = { week = s.week, total = {}, weekly = {} }
    for key in pairs(COUNTED) do
        copy.total[key] = s.total[key] or 0
        copy.weekly[key] = s.weekly[key] or 0
    end
    return copy
end

local function Send()
    local Comms = ns.Comms
    local s = Mine()
    local fields = {}
    for key in pairs(COUNTED) do
        local total = s.total[key] or 0
        if total > 0 then fields[#fields + 1] = key .. "=" .. total .. ":" .. (s.weekly[key] or 0) end
    end
    table.sort(fields)
    Comms.Queue(Comms.Pack(Comms.PROTOCOL, "T", Comms.NewMessageId(), s.week) .. "\t" .. table.concat(fields, "\t"))
end

local function SendSoon(delay)
    local token = {}
    shareToken = token
    ns.After(delay, function()
        if shareToken == token then Send() end
    end)
end

function Stats.Bump(key, amount)
    if not COUNTED[key] or not ns.char then return end
    amount = amount or 1
    local s = Mine()
    s.total[key] = math.min(MAX_VALUE, (s.total[key] or 0) + amount)
    s.weekly[key] = math.min(MAX_VALUE, (s.weekly[key] or 0) + amount)
    local own = ns.Crew.Get(ns.player.name)
    if own then own.stats = Stats.Snapshot() end
    Notify()
    SendSoon(SHARE_DELAY)
end

-- An officer removed everything from this character: start counting from zero.
function Stats.Reset()
    if not ns.char then return end
    ns.char.stats = nil
    local own = ns.Crew.Get(ns.player.name)
    if own then own.stats = Stats.Snapshot() end
    Notify()
    SendSoon(5)
end

---------------------------------------------------------------------------
-- Boards
---------------------------------------------------------------------------

local function Value(card, board, weekly)
    if board.key == "level" then return card.level or 0 end
    if board.key == "profs" then
        local sum = 0
        for _, prof in ipairs(card.profs or {}) do sum = sum + (prof.skill or 0) end
        return sum
    end
    local s = card.stats
    if type(s) ~= "table" then return 0 end
    if weekly then
        if s.week ~= Stats.Week() or type(s.weekly) ~= "table" then return 0 end
        return s.weekly[board.key] or 0
    end
    return type(s.total) == "table" and s.total[board.key] or 0
end

-- Ranked rows { name =, class =, value = } for a board, best first.
-- The board with this key ("tales"), or nil.
function Stats.BoardByKey(key)
    for _, board in ipairs(Stats.BOARDS) do
        if board.key == key then return board end
    end
    return nil
end

function Stats.Board(board, weekly)
    local rows = {}
    for _, card in ipairs(ns.Crew.List()) do
        local value = Value(card, board, weekly and not board.card)
        if value > 0 then rows[#rows + 1] = { name = card.name, class = card.class, value = value } end
    end
    table.sort(rows, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.name < b.name
    end)
    return rows
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------

local function OnStats(f, sender)
    local Comms = ns.Comms
    local week = Comms.Number(f[4], 0, 1000000)
    if not week then return end
    local card = ns.Crew.CardFor(sender)
    if not card then return end
    local stats = { week = week, total = {}, weekly = {} }
    for i = 5, #f do
        local key, total, weekly = f[i]:match("^(%a+)=(%d+):(%d+)$")
        if key and COUNTED[key] then
            stats.total[key] = Comms.Number(total, 0, MAX_VALUE) or 0
            stats.weekly[key] = Comms.Number(weekly, 0, MAX_VALUE) or 0
        end
    end
    card.stats = stats
    Notify()
end

---------------------------------------------------------------------------
-- Counting
---------------------------------------------------------------------------

function Stats.Start()
    ns.Comms.Handle("T", OnStats)

    -- Tales and cheers.
    ns.Feed.OnChange(function(tale, reason, _, name)
        if not tale or tale.sample or tale.test then return end
        if reason == "add" and tale.own and tale.g == ns.GuildName() and time() - (tale.t or 0) < 60 then
            Stats.Bump("tales")
            if tale.kind == "loot" then Stats.Bump("loot") end
            if tale.kind == "legacy" and (tale.pts or 0) > 0 then Stats.Bump("legacy", tale.pts) end
        elseif reason == "cheer" then
            if tale.own and name ~= ns.player.name then Stats.Bump("cheersIn") end
            if not tale.own and name == ns.player.name then Stats.Bump("cheersOut") end
        end
    end)

    ns.On("PLAYER_DEAD", function() Stats.Bump("deaths") end)
    ns.On("QUEST_TURNED_IN", function() Stats.Bump("quests") end)
    -- Fish: one count per cast that lands something, however many things were on the
    -- hook. A cast is spotted by its channel; the catch by whichever comes first of the
    -- loot window, the game's "loot is ready" signal, or your own loot line in chat
    -- (fast auto-loot addons such as Fishing Buddy never open the window).
    local casting, castEnded, castCounted = false, -100, true
    local function Now() return (GetTime and GetTime()) or time() end

    local function IsFishingSpell(spellID)
        if ns.IsSecret(spellID) or type(spellID) ~= "number" then return false end
        local name
        if C_Spell and C_Spell.GetSpellName then
            local ok, result = pcall(C_Spell.GetSpellName, spellID)
            if ok and type(result) == "string" and not ns.IsSecret(result) then name = result end
        end
        if not name then return false end
        if GetProfessions and GetProfessionInfo then
            local fishing = select(4, GetProfessions())
            if fishing then
                local ok, profName = pcall(GetProfessionInfo, fishing)
                if ok and profName == name then return true end
            end
        end
        return name == "Fishing"
    end

    local function CastInPlay()
        return casting or Now() - castEnded < 4
    end

    local function Catch()
        if castCounted then return end
        castCounted = true
        Stats.Bump("fish")
    end

    ns.On("UNIT_SPELLCAST_CHANNEL_START", function(unit, _, spellID)
        if ns.IsSecret(unit) or unit ~= "player" or not IsFishingSpell(spellID) then return end
        casting, castCounted = true, false
    end)
    ns.On("UNIT_SPELLCAST_CHANNEL_STOP", function(unit)
        if ns.IsSecret(unit) or unit ~= "player" or not casting then return end
        casting, castEnded = false, Now()
    end)

    local function OnFishingLoot()
        if not IsFishingLoot then return end
        local ok, fishing = pcall(IsFishingLoot)
        if not ok or ns.IsSecret(fishing) or not fishing then return end
        if CastInPlay() then return Catch() end
        -- The cast wasn't seen (unknown spell name): fall back to spacing by time.
        if Now() - lastFish < 1.5 then return end
        lastFish = Now()
        Stats.Bump("fish")
    end
    ns.On("LOOT_OPENED", OnFishingLoot)
    ns.On("LOOT_READY", OnFishingLoot)
    ns.On("CHAT_MSG_LOOT", function(message, _, _, _, _, _, _, _, _, _, _, guid)
        if ns.IsSecret(message) or ns.IsSecret(guid) or guid ~= ns.player.guid then return end
        if CastInPlay() then Catch() end
    end)

    -- Newcomers get these counts too, a little after they settle in.
    ns.Comms.OnHello(function(_, isReply)
        if isReply or time() - lastGreet < GREET_COOLDOWN then return end
        lastGreet = time()
        SendSoon(40 + math.random() * 30)
    end)
    -- Joined a guild after logging in: the login send went nowhere.
    ns.Comms.OnJoinedGuild(function() SendSoon(25) end)
    SendSoon(25)
end
