-- The Daily Catch: the list of tales, newest first, kept in SavedVariables.
--
-- A tale is a plain table:
--   id     unique id from its author (used to drop duplicates)
--   t      when it happened, on this client's clock
--   who    character name, class its class token ("HUNTER")
--   g      guild the tale belongs to (nil for a guildless character's own tales)
--   own    true for this character's own tales
--   seen   true for a tale this client worked out from the guild roster (Lookout.lua)
--          rather than one its subject told. Seen tales are never sent to anyone.
--   away   on a seen tale found at login: when your last session ended. It happened
--          some time between then and `t`, and is listed under its own heading.
--   cheers names of guildmates who pressed "Nice catch!" (nil when none)
--   kind   "loot" | "level" | "prof" | "legacy", plus the fields for that kind:
--     loot    item ("item:19970"), name, q (quality 0-6), crafted
--     level   level (and `from`, on a seen tale that covers more than one level)
--     prof    prof (name), skill, icon (texture file id)
--     legacy  ach (achievement id), name, pts (Legacy points awarded)
--   and the kinds only the roster gives, always seen:
--     join    level
--     leave   level
--     rank    rank (the name of the rank they were promoted to)
--     back    days (how long they had been away)
local ADDON, ns = ...

local Feed = {}
ns.Feed = Feed

local MAX_TALES = 300
local MAX_CHEERS = 40
-- Removed tales are remembered a little longer than catch-up reaches back (a week),
-- so a guildmate's catch-up answer can't bring them back.
local REMEMBER_REMOVED = 9 * 86400

local QUALITY_HEX = {
    [0] = "9d9d9d", [1] = "ffffff", [2] = "1eff00", [3] = "0070dd",
    [4] = "a335ee", [5] = "ff8000", [6] = "e6cc80",
}
local GOLD = "|cffffd100"

local ICON_UNKNOWN = "Interface\\Icons\\INV_Misc_QuestionMark"
local ICON_LEVEL = 1386545 -- a golden figure with raised arms (file number, picked with /gt icons)
local ICON_PROF = "Interface\\Icons\\Trade_Fishing"
local ICON_LEGACY = "Interface\\Icons\\INV_Misc_Book_09"
local ICON_JOIN = "Interface\\Icons\\INV_Misc_GroupNeedMore"
local ICON_LEAVE = "Interface\\Icons\\Ability_Vanish"
local ICON_RANK = "Interface\\Icons\\INV_Misc_Ribbon_01"
local ICON_BACK = "Interface\\Icons\\INV_Misc_Spyglass_03"

-- The kinds the Daily Catch's Guild tab shows.
local GUILD_KINDS = { join = true, leave = true, rank = true, back = true }
local TWIN_SECONDS = 7 * 86400

-- Rare loot that comes quickly (a mailbox emptied, a batch crafted) is shown as one bundle:
-- at least BUNDLE_MIN items from one member, each within BUNDLE_GAP seconds of the next.
local BUNDLE_MIN = 3
local BUNDLE_GAP = 60
local BUNDLE_NAMES = 3  -- how many different items a bundle's line names
local SETTLE_SECONDS = 10 -- alerts: a run of loot is over when this long passes without more

-- Loot that is never worth a tale, whatever its quality, by how its name starts.
local DULL_LOOT = {
    "Craftsman's Writ", -- "Craftsman's Writ: Mithril Spurs" and so on
    "Sealed Journeyman's Writ", "Sealed Expert's Writ", "Sealed Artisan's Writ",
}

local byId = {}      -- [id] = tale, for every tale in the feed
local listeners = {}

-- Listeners are called as fn(tale, reason, quiet, name):
--   reason "add"    a new tale; quiet is true for catch-up tales (no alerts wanted)
--   reason "cheer"  `name` cheered `tale`
--   reason "clear"  the feed was emptied, or tales were removed; tale is nil
function Feed.OnChange(fn)
    listeners[#listeners + 1] = fn
end

local function Notify(tale, reason, quiet, name)
    for i = 1, #listeners do listeners[i](tale, reason, quiet, name) end
end

-- Whether a tale is about an item nobody needs to hear of.
local function IsDull(tale)
    if tale.kind ~= "loot" or type(tale.name) ~= "string" then return false end
    for _, start in ipairs(DULL_LOOT) do
        if tale.name:sub(1, #start) == start then return true end
    end
    return false
end

function Feed.Init()
    if type(ns.db.removed) ~= "table" then ns.db.removed = {} end
    local now = time()
    for id, at in pairs(ns.db.removed) do
        if type(at) ~= "number" or now - at > REMEMBER_REMOVED then ns.db.removed[id] = nil end
    end
    local feed = ns.db.feed
    for i = #feed, 1, -1 do
        local tale = feed[i]
        -- Test tales (/gt test send) are only for the session they arrive in. Dull loot
        -- was kept by versions up to 0.7.0.
        if type(tale) ~= "table" or type(tale.kind) ~= "string" or type(tale.who) ~= "string" or tale.test or IsDull(tale) then
            table.remove(feed, i)
        end
    end
    table.sort(feed, function(a, b) return (a.t or 0) > (b.t or 0) end)
    for i = 1, #feed do
        if feed[i].id then byId[feed[i].id] = feed[i] end
    end
end

-- A level-up can reach the feed twice: told by the member's own addon, and seen on the
-- guild roster by this one. Returns the tale already here for the same level-up, and
-- where it is in the feed.
local function Twin(tale)
    local feed = ns.db.feed
    for i = 1, #feed do
        local other = feed[i]
        if other.kind == "level" and other.who == tale.who and other.level == tale.level and other.g == tale.g
            and not other.sample and not other.test and math.abs((other.t or 0) - (tale.t or 0)) < TWIN_SECONDS then
            return other, i
        end
    end
    return nil
end

-- Puts the tale where its time belongs (catch-up tales can be hours old).
-- Returns false when the tale was already known, is too old to keep, or is about dull
-- loot. This character's own tale is then not shared.
function Feed.Add(tale, quiet)
    local feed = ns.db.feed
    if tale.id then
        if byId[tale.id] or ns.db.removed[tale.id] then return false end
    end
    if not tale.own and ns.Mod and ns.Mod.Rejects(tale) then return false end
    if IsDull(tale) then return false end
    local replaced = false
    if tale.kind == "level" and not tale.sample and not tale.test then
        local twin, index = Twin(tale)
        if twin and tale.seen then return false end -- already told, by them or by the roster
        if twin and twin.seen then
            -- Their own tale takes the place of the one worked out here, and keeps its cheers.
            if type(twin.cheers) == "table" and type(tale.cheers) ~= "table" then tale.cheers = twin.cheers end
            table.remove(feed, index)
            if twin.id then byId[twin.id] = nil end
            replaced = true
        end
    end
    if tale.id then
        byId[tale.id] = tale
    end
    -- A live tale goes above others from the same second; catch-up tales arrive
    -- newest first, so each goes below its equals to keep their order.
    local t = tale.t or 0
    local pos = 1
    while pos <= #feed and ((feed[pos].t or 0) > t or (quiet and (feed[pos].t or 0) == t)) do pos = pos + 1 end
    table.insert(feed, pos, tale)
    while #feed > MAX_TALES do
        local old = table.remove(feed)
        if old.id then byId[old.id] = nil end
        if old == tale then return false end
    end
    if replaced then
        Notify(nil, "clear") -- the lists redraw; nobody is alerted a second time
    else
        Notify(tale, "add", quiet and true or false)
    end
    return true
end

-- Clearing remembers every tale it drops, so /gt sync can't refill the feed with them.
function Feed.Clear()
    local now = time()
    for id in pairs(byId) do ns.db.removed[id] = now end
    wipe(ns.db.feed)
    wipe(byId)
    Notify(nil, "clear")
end

-- Takes out every tale `match(tale)` picks and remembers it as removed.
-- Returns how many went.
function Feed.RemoveWhere(match)
    local feed = ns.db.feed
    local now = time()
    local removed = 0
    for i = #feed, 1, -1 do
        local tale = feed[i]
        if match(tale) then
            if tale.id then
                byId[tale.id] = nil
                if not tale.sample then ns.db.removed[tale.id] = now end
            end
            table.remove(feed, i)
            removed = removed + 1
        end
    end
    if removed > 0 then Notify(nil, "clear") end
    return removed
end

function Feed.Remove(id)
    return Feed.RemoveWhere(function(tale) return tale.id == id end) > 0
end

---------------------------------------------------------------------------
-- Cheers
---------------------------------------------------------------------------

function Feed.HasCheered(tale, name)
    local cheers = tale.cheers
    if type(cheers) ~= "table" then return false end
    for i = 1, #cheers do
        if cheers[i] == name then return true end
    end
    return false
end

-- Whether a tale takes cheers at all. Someone joining or leaving the guild isn't
-- something they did worth a "Grats!".
local NO_CHEERS = { join = true, leave = true }
function Feed.CanCheer(tale)
    return not NO_CHEERS[tale.kind]
end

-- Returns the tale when the cheer is new, nil otherwise.
function Feed.Cheer(id, name)
    local tale = byId[id]
    if not tale or type(name) ~= "string" or name == "" then return nil end
    if not Feed.CanCheer(tale) then return nil end
    if Feed.HasCheered(tale, name) then return nil end
    if type(tale.cheers) ~= "table" then tale.cheers = {} end
    if #tale.cheers >= MAX_CHEERS then return nil end
    tale.cheers[#tale.cheers + 1] = name
    Notify(tale, "cheer", false, name)
    return tale
end

---------------------------------------------------------------------------
-- Filtering
---------------------------------------------------------------------------

-- Joins, leaves, promotions and returns: news about the guild rather than something a
-- member did. The Daily Catch lists these on its Guild tab, apart from the feed.
function Feed.IsGuildNews(tale)
    return GUILD_KINDS[tale.kind] == true
end

-- Whether a tale may be shown at all here: right guild, not blocked, loot good enough.
-- `kind` narrows it to one kind (the chip picked in the window), or to guild news
-- with "guild"; nil lets every kind through.
function Feed.Visible(tale, kind)
    if tale.g ~= ns.GuildName() then return false end
    if not tale.own and ns.Mod and ns.Mod.IsBlocked(tale.who) then return false end
    if kind == "guild" then
        if not GUILD_KINDS[tale.kind] then return false end
    elseif kind and tale.kind ~= kind then
        return false
    end
    if tale.kind == "loot" and (tale.q or 0) < (ns.settings.minLoot or 3) then return false end
    return true
end

-- Whether a guildmate's tale is worth interrupting you for. Returns two answers:
-- pop up a toast, and print a line in chat. The feed lists the tale either way.
function Feed.Alerts(tale)
    if tale.kind == "level" then
        -- "Level-up alerts": every level, every 5th or 10th, or none. A seen tale can
        -- cover several levels at once; it counts if it passed a step on the way.
        local step = ns.settings.levelAlerts or 1
        if step == 0 then return false, false end
        local to = tale.level or 0
        local from = tale.from or (to - 1)
        if math.floor(to / step) <= math.floor(from / step) then return false, false end
    elseif tale.kind == "join" then
        return true, false -- the game prints its own line in chat
    elseif tale.kind == "leave" then
        return false, false -- the game's chat line is enough
    end
    return true, true
end

---------------------------------------------------------------------------
-- Bundles: a quick run of one member's rare loot, shown as one
---------------------------------------------------------------------------

-- A bundle stands in for its tales wherever one is shown, and is never saved or sent. It
-- has a loot tale's fields, taken from its newest tale (so a cheer on it goes to that
-- one), plus:
--   bundle  its tales, newest first
--   key     the id of its oldest tale, which stays the same while more are added
--   cheers  everyone who cheered any of them

local opened = {} -- [key] = true for bundles the player opened to see each tale

-- What has to be the same for two tales to share a bundle, or nil for a tale that always
-- stands alone. Epics do: they are worth a line each.
local function BundleKey(tale)
    if tale.kind ~= "loot" or tale.sample or (tale.q or 0) >= 4 then return nil end
    return table.concat({ tale.who, tale.g or "", tale.crafted and "c" or "l", tale.test and "t" or "" }, "\t")
end

-- `tales` newest first.
local function NewBundle(tales)
    local newest = tales[1]
    local cheers, known = {}, {}
    for _, tale in ipairs(tales) do
        for _, name in ipairs(type(tale.cheers) == "table" and tale.cheers or {}) do
            if not known[name] then
                known[name] = true
                cheers[#cheers + 1] = name
            end
        end
    end
    return {
        bundle = tales, key = tales[#tales].id, cheers = cheers,
        id = newest.id, t = newest.t, who = newest.who, class = newest.class, g = newest.g,
        own = newest.own, test = newest.test, crafted = newest.crafted,
        kind = "loot", item = newest.item, name = newest.name, q = newest.q,
    }
end

-- Takes tales newest first and returns them with every quick run of loot replaced by a
-- bundle. With `withOpened`, the tales of a bundle the player opened follow it; the
-- second answer has [tale] = true for those.
function Feed.Bundle(tales, withOpened)
    local runs = {}  -- [key] = the run that older tales can still join
    local runOf = {} -- [tale] = its run
    for _, tale in ipairs(tales) do
        local key = BundleKey(tale)
        if key then
            local run = runs[key]
            local last = run and run[#run]
            -- A run stays within one day, as the feed lists days under their own headings.
            if not last or (last.t or 0) - (tale.t or 0) > BUNDLE_GAP
                or date("%Y%m%d", last.t or 0) ~= date("%Y%m%d", tale.t or 0) then
                run = {}
                runs[key] = run
            end
            run[#run + 1] = tale
            runOf[tale] = run
        end
    end
    local out, inside = {}, {}
    for _, tale in ipairs(tales) do
        local run = runOf[tale]
        if not run or #run < BUNDLE_MIN then
            out[#out + 1] = tale
        elseif run[1] == tale then
            local bundle = NewBundle(run)
            out[#out + 1] = bundle
            if withOpened and bundle.key and opened[bundle.key] then
                for _, each in ipairs(run) do
                    out[#out + 1] = each
                    inside[each] = true
                end
            end
        end
    end
    return out, inside
end

function Feed.IsOpened(bundle)
    return bundle.key ~= nil and opened[bundle.key] == true
end

function Feed.ToggleBundle(bundle)
    if bundle.key then opened[bundle.key] = not opened[bundle.key] or nil end
end

-- The different items in a bundle: { { tale =, count = }, ... }, newest first.
function Feed.BundleItems(bundle)
    local list, byItem = {}, {}
    for _, tale in ipairs(bundle.bundle) do
        local entry = byItem[tale.item]
        if entry then
            entry.count = entry.count + 1
        else
            entry = { tale = tale, count = 1 }
            byItem[tale.item] = entry
            list[#list + 1] = entry
        end
    end
    return list
end

-- "7 items: [A], [B] x2, [C] and 3 more", or "[A] x5" when they are all the same.
local function BundleText(bundle)
    local list = Feed.BundleItems(bundle)
    local total, named, parts = #bundle.bundle, 0, {}
    for i = 1, math.min(#list, BUNDLE_NAMES) do
        local entry = list[i]
        parts[i] = Feed.ItemLink(entry.tale) .. (entry.count > 1 and (" x" .. entry.count) or "")
        named = named + entry.count
    end
    if #list == 1 then return parts[1] end
    return total .. " items: " .. table.concat(parts, ", ") .. (named < total and (" and " .. (total - named) .. " more") or "")
end

---------------------------------------------------------------------------
-- Text and icons
---------------------------------------------------------------------------

function Feed.ItemLink(tale)
    local hex = QUALITY_HEX[tale.q or 1] or QUALITY_HEX[1]
    return "|cff" .. hex .. "|H" .. tale.item .. "|h[" .. (tale.name or "?") .. "]|h|r"
end

-- "landed [Arcanite Fishing Pole]"
function Feed.Describe(tale)
    if tale.kind == "loot" then
        return (tale.crafted and "crafted " or "landed ") .. (tale.bundle and BundleText(tale) or Feed.ItemLink(tale))
    elseif tale.kind == "level" then
        -- A seen tale can cover several levels: "reached level 40, up from 38".
        local from = tonumber(tale.from)
        return "reached " .. GOLD .. "level " .. tostring(tale.level) .. "|r" .. (from and (", up from " .. from) or "")
    elseif tale.kind == "prof" then
        return "hit " .. GOLD .. tostring(tale.skill) .. "|r in " .. tostring(tale.prof)
    elseif tale.kind == "legacy" then
        local pts = tale.pts or 0
        if pts > 0 then
            return "earned " .. GOLD .. pts .. " Legacy point" .. (pts == 1 and "" or "s") .. "|r: " .. tostring(tale.name)
        end
        return "completed a Legacy challenge: " .. GOLD .. tostring(tale.name) .. "|r"
    elseif tale.kind == "join" then
        return "joined the guild"
    elseif tale.kind == "leave" then
        return "left the guild"
    elseif tale.kind == "rank" then
        return "was promoted to " .. GOLD .. tostring(tale.rank):gsub("|", "||") .. "|r"
    elseif tale.kind == "back" then
        local days = tale.days or 30
        return "is back after " .. GOLD .. days .. " days|r away"
    end
    return "did something worth a tale"
end

-- The thing itself, for a cheer on it: "[Arcanite Fishing Pole]", "level 31".
function Feed.Subject(tale)
    if tale.kind == "loot" then
        return Feed.ItemLink(tale)
    elseif tale.kind == "level" then
        return "level " .. tostring(tale.level)
    elseif tale.kind == "prof" then
        return tostring(tale.skill) .. " " .. tostring(tale.prof)
    elseif tale.kind == "legacy" then
        return tostring(tale.name)
    elseif tale.kind == "rank" then
        return "the promotion"
    end
    return "that"
end

-- What a toast and the chat say when a guildmate cheers your tale, in the guild's own
-- words: 'Ann says "Grats!" on level 31'.
function Feed.CheerLine(name, tale)
    return name .. " says \"" .. ns.Members.CheerText() .. "\" on " .. Feed.Subject(tale)
end

function Feed.Line(tale)
    return "|c" .. ns.ClassHex(tale.class) .. tale.who .. "|r " .. Feed.Describe(tale)
end

function Feed.Icon(tale)
    if tale.kind == "loot" then
        local itemID = tonumber(tale.item and tale.item:match("^item:(%d+)"))
        local getIcon = C_Item and C_Item.GetItemIconByID
        if itemID and getIcon then
            local ok, icon = pcall(getIcon, itemID)
            if ok and icon then return icon end
        end
        return ICON_UNKNOWN
    elseif tale.kind == "level" then
        return ICON_LEVEL
    elseif tale.kind == "prof" then
        return tale.icon or ICON_PROF
    elseif tale.kind == "legacy" then
        if tale.ach and GetAchievementInfo then
            local ok, _, _, _, _, _, _, _, _, _, icon = pcall(GetAchievementInfo, tale.ach)
            if ok and icon and not ns.IsSecret(icon) then return icon end
        end
        return ICON_LEGACY
    elseif tale.kind == "join" then
        return ICON_JOIN
    elseif tale.kind == "leave" then
        return ICON_LEAVE
    elseif tale.kind == "rank" then
        return ICON_RANK
    elseif tale.kind == "back" then
        return ICON_BACK
    end
    return ICON_UNKNOWN
end

function Feed.Ago(t)
    local s = time() - (t or 0)
    if s < 60 then return "just now" end
    if s < 3600 then return math.floor(s / 60) .. "m ago" end
    if s < 86400 then return math.floor(s / 3600) .. "h ago" end
    return math.floor(s / 86400) .. "d ago"
end

---------------------------------------------------------------------------
-- Sample tales for /gt test
---------------------------------------------------------------------------

-- Returns how many sample tales were removed.
function Feed.RemoveSamples()
    return Feed.RemoveWhere(function(tale) return tale.sample end)
end

-- Replaces any earlier samples, so running /gt test twice doesn't pile them up.
function Feed.AddSamples()
    Feed.RemoveSamples()
    local g = ns.GuildName()
    local now = time()
    local samples = {
        { who = "Nat", class = "SHAMAN", kind = "legacy", name = "Reach level 45 as a Shaman", pts = 1, t = now - 9000 },
        { who = "Gilly", class = "MAGE", kind = "prof", prof = "Fishing", skill = 225, t = now - 5400 },
        { who = "Marlin", class = "WARRIOR", kind = "loot", item = "item:19972", name = "Lucky Fishing Hat", q = 3, t = now - 1500 },
        { who = "Coral", class = "PRIEST", kind = "level", level = 40, t = now - 420 },
        { who = "Finn", class = "HUNTER", kind = "loot", item = "item:19970", name = "Arcanite Fishing Pole", q = 4, t = now - 30 },
    }
    for _, tale in ipairs(samples) do
        tale.id = ns.NewId()
        tale.g = g
        tale.sample = true
        Feed.Add(tale, true)
    end
    -- One toast, so the popup can be seen without waiting for a guildmate.
    local last = samples[#samples]
    ns.Toast.Show(Feed.Icon(last), Feed.Line(last))
    ns.Print("showing 5 sample tales. /gt test off removes them.")
end

---------------------------------------------------------------------------
-- Alerts
---------------------------------------------------------------------------

local alertListeners = {}
local runs = {} -- [bundle key] = { last = when its newest tale came, held = tales to tell together }

-- fn(tale) is called for each guildmate's tale to alert the player to. A quick run of
-- loot is two calls: its first tale at once, then one for all the rest (a bundle, or the
-- tale itself when there was only one more) when the run is over.
function Feed.OnAlert(fn)
    alertListeners[#alertListeners + 1] = fn
end

local function Alert(tale)
    for i = 1, #alertListeners do alertListeners[i](tale) end
end

local function Settle(run)
    local left = run.last + SETTLE_SECONDS - time()
    if left > 0 then
        ns.After(left, function() Settle(run) end)
        return
    end
    -- Newest first, without any that were removed or filtered out meanwhile.
    local tales = {}
    for i = #run.held, 1, -1 do
        local tale = run.held[i]
        if byId[tale.id] == tale and Feed.Visible(tale, nil) then tales[#tales + 1] = tale end
    end
    run.held = {}
    if #tales > 0 then Alert(#tales == 1 and tales[1] or NewBundle(tales)) end
end

Feed.OnChange(function(tale, reason, quiet)
    if reason ~= "add" or not tale or quiet or tale.sample or tale.own or not Feed.Visible(tale, nil) then return end
    local key = tale.id and BundleKey(tale)
    if not key then return Alert(tale) end
    local now = time()
    local run = runs[key]
    if not run or now - run.last > BUNDLE_GAP then
        runs[key] = { last = now, held = {} }
        return Alert(tale)
    end
    run.last = now
    run.held[#run.held + 1] = tale
    if #run.held == 1 then ns.After(SETTLE_SECONDS, function() Settle(run) end) end
end)

-- In chat.
Feed.OnAlert(function(tale)
    local _, inChat = Feed.Alerts(tale)
    if inChat and ns.settings.chat then ns.Print(Feed.Line(tale)) end
end)

Feed.OnChange(function(tale, reason, quiet, name)
    if reason ~= "cheer" or not tale or quiet or tale.sample or not ns.settings.chat then return end
    if not tale.own or name == ns.player.name then return end
    ns.Print(Feed.CheerLine(name, tale))
end)
