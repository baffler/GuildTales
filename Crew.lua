-- Crew Manifest: each member's addon shares a card about its own character (class,
-- race, level, professions and what it's wearing) and remembers the cards it's shown.
--
-- Wire format (see Comms.lua for the basics):
--   1  R  id  class  raceID  sex  level  worn  professions
--        worn         19 characters, one per equipment slot: 1 worn, 0 empty
--        professions  name:skill:max:icon joined by ";"
--   1  E  id  slot=itemString  slot=itemString ...      as many messages as it takes
--   1  V  id  more  slot=appearanceID ...               what each slot looks like (transmog
--        included); more is 0 for the first message of a set, 1 for the rest
--   1  K  id  main  name  name ...                      for members who chose a main: its
--        name, then this account's characters in the guild (the main among them). An
--        empty main takes the choice back. Versions before 0.6 ignore it.
--
--   1  B  ...                                           its recipes: see Recipes.lua
--   1  F  id  revision  hash                            "that was all of it": closes a card
--
-- A card is shared at login, when gear, level or professions change, and again when
-- someone else logs in (so they get the cards of everyone online).
--
-- Cards for members who are offline. The messages of one card, from its R to its F, are
-- also kept as they were sent, as one line of text (the transcript):
--   Name~R^HUNTER^1^3^40^...~E^1=item:...^5=item:...~V^0^1=1234~B^2^202^Engineering^30u,1
-- The F says when the card last changed (its revision) and gives the hash of that text.
-- A guildmate who heard every message works out the same text and the same hash, and
-- from then on holds a copy that Relay.lua can pass on, exactly as it passes on the
-- companion's sheets, to members who were offline when the card went out. Whoever is
-- sent a transcript runs it through the very handlers that read a live card. A copy
-- that came that way remembers who passed it on (card.from), and the member's own
-- card replaces it the moment it is heard.
local ADDON, ns = ...

local Crew = {}
ns.Crew = Crew

local NUM_SLOTS = 19
local MAX_TEXT = 8000        -- a card's transcript, in bytes
local MAX_LINES = 60         -- ...and in messages
local MAX_TIME = 4294967295
local CLOCK_SLACK = 86400    -- a card dated further ahead than this is refused
local HEARD_SLACK = 120      -- a passed-on card this much older than what was heard live isn't wanted
local SHARE_DELAY = 8        -- seconds of quiet before a change is shared
local GREET_COOLDOWN = 300   -- at most one re-share for newcomers per five minutes
local MAX_ITEM = 120
local MAX_PROFS = 8
local MAX_KIN = 12           -- characters listed with a main
local MAX_KIN_BYTES = 250    -- one addon message holds 255

local listeners = {}
local lastSignature
local shareToken
local lastGreet = 0

function Crew.OnChange(fn)
    listeners[#listeners + 1] = fn
end

local replaying = false      -- a transcript is being read back: one change, told once at the end
local hearing = {}           -- [name] = { lines = {}, size = } a card being heard, from its R on
local cardNames              -- [id] = name, for the members a card may be passed on for

local function Notify()
    if replaying then return end
    for i = 1, #listeners do listeners[i]() end
end

-- The saved cards for the current guild: [name] = card.
local function Cards(create)
    local guild = ns.GuildName()
    if not guild then return nil end
    local all = ns.db.crew
    if type(all) ~= "table" then
        all = {}
        ns.db.crew = all
    end
    if type(all[guild]) ~= "table" then
        if not create then return nil end
        all[guild] = {}
    end
    return all[guild]
end

-- Sorted list of cards: you first, then by name. Blocked members are left out
-- unless `all` is set.
function Crew.List(all)
    local list = {}
    local cards = Cards(false)
    if cards then
        for name, card in pairs(cards) do
            if type(card) == "table" and (all or not (ns.Mod and ns.Mod.IsBlocked(name))) then
                card.name = name
                list[#list + 1] = card
            end
        end
    end
    local me = ns.player.name
    table.sort(list, function(a, b)
        if (a.name == me) ~= (b.name == me) then return a.name == me end
        return a.name < b.name
    end)
    return list
end

-- A member's card, or nil. One that was passed on by someone since blocked isn't shown.
function Crew.Get(name)
    local cards = Cards(false)
    local card = cards and cards[name] or nil
    if type(card) == "table" and card.from and ns.Mod and ns.Mod.IsBlocked(card.from) then return nil end
    return card
end

---------------------------------------------------------------------------
-- Your characters, and which is the main
---------------------------------------------------------------------------

-- The saved data is shared by every character on the account, so the addon knows
-- which characters in this guild are yours: each is noted when it logs in.
--   ns.db.chars[guild][name] = { class =, level =, at = }
--   ns.db.mains[guild] = the main's name, or false once the choice was taken back
local function Chars(create)
    local guild = ns.GuildName()
    if not guild or not ns.db then return nil end
    if type(ns.db.chars) ~= "table" then
        if not create then return nil end
        ns.db.chars = {}
    end
    if type(ns.db.chars[guild]) ~= "table" then
        if not create then return nil end
        ns.db.chars[guild] = {}
    end
    return ns.db.chars[guild]
end

-- Your characters in this guild that have logged in with this version or later,
-- sorted by name: { { name =, class =, level = }, ... }
function Crew.MyCharacters()
    local list = {}
    for name, c in pairs(Chars(false) or {}) do
        if type(name) == "string" and type(c) == "table" then
            list[#list + 1] = { name = name, class = c.class, level = c.level }
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

-- The main you chose for this guild, or nil. It has to be one of your characters.
function Crew.MyMain()
    local guild = ns.GuildName()
    local mains = ns.db and ns.db.mains
    local main = guild and type(mains) == "table" and mains[guild] or nil
    local chars = Chars(false)
    if type(main) ~= "string" or not chars or not chars[main] then return nil end
    return main
end

-- Picks the main (nil takes the choice back) and tells the guild.
function Crew.SetMain(name)
    local guild = ns.GuildName()
    if not guild or not ns.db then return end
    if type(ns.db.mains) ~= "table" then ns.db.mains = {} end
    local chars = Chars(false)
    ns.db.mains[guild] = (name and chars and chars[name]) and name or false
    Crew.Share(true)
end

---------------------------------------------------------------------------
-- This character's own card
---------------------------------------------------------------------------

local function ReadGear()
    local gear = {}
    if not GetInventoryItemLink then return gear end
    for slot = 1, NUM_SLOTS do
        local ok, link = pcall(GetInventoryItemLink, "player", slot)
        if ok and type(link) == "string" and not ns.IsSecret(link) then
            gear[slot] = ns.ItemString(link)
        end
    end
    return gear
end

-- A hidden model of this character. The game can tell us what each slot of a model
-- looks like, transmog included, which is what guildmates should see.
local mirror
local lastLooks

local function Mirror()
    if mirror == nil then
        local ok, frame = pcall(CreateFrame, "DressUpModel", nil, UIParent)
        mirror = (ok and frame) or false
        if mirror then
            mirror:SetSize(1, 1)
            mirror:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", -20, -20)
            mirror:SetAlpha(0)
        end
    end
    return mirror or nil
end

local function RefreshMirror()
    local frame = Mirror()
    if frame and frame.SetUnit then pcall(frame.SetUnit, frame, "player") end
end

-- [slot] = appearance id, or the last good answer if the model isn't ready.
local function ReadLooks()
    local frame = Mirror()
    if not frame or not frame.GetItemTransmogInfoList then return lastLooks end
    local ok, infos = pcall(frame.GetItemTransmogInfoList, frame)
    if not ok or type(infos) ~= "table" then return lastLooks end
    local looks, any = {}, false
    for slot = 1, NUM_SLOTS do
        local info = infos[slot]
        local id = type(info) == "table" and info.appearanceID
        if type(id) == "number" and not ns.IsSecret(id) and id > 0 then
            looks[slot] = id
            any = true
        end
    end
    if any then lastLooks = looks end
    return lastLooks
end

local function ReadProfessions()
    local profs = {}
    if not (GetProfessions and GetProfessionInfo) then return profs end
    local slots = { GetProfessions() }
    for slot = 1, 6 do
        if slots[slot] then
            local ok, name, icon, skill, maxSkill = pcall(GetProfessionInfo, slots[slot])
            if ok and type(name) == "string" and type(skill) == "number" then
                profs[#profs + 1] = {
                    name = name, skill = skill,
                    max = type(maxSkill) == "number" and maxSkill or 0,
                    icon = type(icon) == "number" and icon or nil,
                }
            end
        end
    end
    return profs
end

local function BuildOwn()
    local raceID, sex
    if UnitRace then raceID = select(3, UnitRace("player")) end
    if UnitSex then sex = UnitSex("player") end
    -- With a main chosen, the card names it and lists your characters, so guildmates
    -- can group them. Both ends have to agree: see Members.lua.
    local main, kin = Crew.MyMain(), nil
    if main then
        kin = {}
        for _, c in ipairs(Crew.MyCharacters()) do
            if #kin < MAX_KIN then kin[#kin + 1] = c.name end
        end
    end
    return {
        main = main,
        kin = kin,
        class = ns.player.class,
        race = type(raceID) == "number" and raceID or 0,
        sex = type(sex) == "number" and sex or 0,
        level = (UnitLevel and UnitLevel("player")) or 0,
        gear = ReadGear(),
        looks = ReadLooks(),
        stats = ns.Stats.Snapshot(),
        profs = ReadProfessions(),
        recipes = ns.Recipes and ns.Recipes.Mine() or nil, -- as last read: see Recipes.lua
        seen = time(),
    }
end

local function Signature(card)
    local parts = { tostring(card.class), card.race, card.sex, card.level }
    for slot = 1, NUM_SLOTS do parts[#parts + 1] = card.gear[slot] or "" end
    for _, prof in ipairs(card.profs) do parts[#parts + 1] = prof.name .. prof.skill .. "/" .. prof.max end
    for slot = 1, NUM_SLOTS do parts[#parts + 1] = card.looks and card.looks[slot] or "" end
    parts[#parts + 1] = card.main or ""
    parts[#parts + 1] = table.concat(card.kin or {}, ",")
    local lines = {}
    for line in pairs(card.recipes or {}) do lines[#lines + 1] = line end
    table.sort(lines)
    for _, line in ipairs(lines) do
        parts[#parts + 1] = line .. "=" .. table.concat(card.recipes[line].ids, ",")
    end
    return table.concat(parts, "|")
end

-- One message of a card as a line of its transcript: the kind, then its fields. nil when
-- a field holds one of the two characters the transcript is put together with.
local function Line(f)
    for i = 4, #f do
        if f[i]:find("[%^~]") then return nil end
    end
    if #f < 4 then return f[2] end
    return f[2] .. "^" .. table.concat(f, "^", 4)
end

local function Cut(text, separator)
    local list, from = {}, 1
    while true do
        local at = text:find(separator, from, true)
        if not at then
            list[#list + 1] = text:sub(from)
            return list
        end
        list[#list + 1] = text:sub(from, at - 1)
        from = at + 1
    end
end

local function Broadcast(card)
    local Comms = ns.Comms
    -- Everything that goes out is also written down, for the transcript.
    local lines, whole = {}, true
    local function Out(text)
        if #text > Comms.MAX_BYTES then -- Comms won't send it
            whole = false
            return
        end
        Comms.Queue(text)
        local line = Line(Comms.Split(text))
        if line then lines[#lines + 1] = line else whole = false end
    end

    local worn, profs = {}, {}
    for slot = 1, NUM_SLOTS do worn[slot] = card.gear[slot] and "1" or "0" end
    for _, prof in ipairs(card.profs) do
        local name = Comms.Clean(prof.name, 30):gsub("[:;%^~]", "")
        profs[#profs + 1] = name .. ":" .. prof.skill .. ":" .. prof.max .. ":" .. (prof.icon or "")
    end
    Out(Comms.Pack(Comms.PROTOCOL, "R", Comms.NewMessageId(), card.class, card.race, card.sex,
        card.level, table.concat(worn), table.concat(profs, ";")))

    -- The main, for members who chose one or took the choice back. Names are dropped
    -- from the end of the list until the message fits.
    local mains = ns.db.mains
    if card.main or (type(mains) == "table" and mains[ns.GuildName() or ""] == false) then
        local fields = { Comms.Pack(Comms.PROTOCOL, "K", Comms.NewMessageId(), Comms.Clean(card.main or "", 40)) }
        for _, name in ipairs(card.kin or {}) do fields[#fields + 1] = Comms.Clean(name, 40) end
        local text = table.concat(fields, "\t")
        while #text > MAX_KIN_BYTES and #fields > 1 do
            table.remove(fields)
            text = table.concat(fields, "\t")
        end
        Out(text)
    end

    -- Gear, then looks, each packed into as few messages as it fits.
    local fields, size, head, sentAny = {}, 0, nil, false
    local function Flush()
        if #fields == 0 then return end
        Out(head(sentAny) .. "\t" .. table.concat(fields, "\t"))
        fields, size, sentAny = {}, 0, true
    end
    local function Add(field)
        if size + #field + 1 > Comms.MAX_BYTES - 24 then Flush() end
        fields[#fields + 1] = field
        size = size + #field + 1
    end

    head = function() return Comms.Pack(Comms.PROTOCOL, "E", Comms.NewMessageId()) end
    for slot = 1, NUM_SLOTS do
        if card.gear[slot] then Add(slot .. "=" .. card.gear[slot]) end
    end
    Flush()

    if card.looks then
        sentAny = false
        head = function(more) return Comms.Pack(Comms.PROTOCOL, "V", Comms.NewMessageId(), more and 1 or 0) end
        for slot = 1, NUM_SLOTS do
            if card.looks[slot] then Add(slot .. "=" .. card.looks[slot]) end
        end
        Flush()
    end

    -- Then what this character can make.
    if ns.Recipes then ns.Recipes.Broadcast(Out) end

    -- Last, "that was all of it": the card's revision and the hash of what was sent. A
    -- card that says what the last one said keeps its revision, so logging in again
    -- doesn't make it news.
    card.text = nil
    if whole and #lines <= MAX_LINES then
        local text = ns.player.name .. "~" .. table.concat(lines, "~")
        if #text <= MAX_TEXT and not text:find("[|%c]") then
            local hash = ns.Companion.Hash(text)
            if card.hash ~= hash or type(card.rev) ~= "number" then card.rev = time() end
            card.hash, card.text = hash, text
            Comms.Queue(Comms.Pack(Comms.PROTOCOL, "F", Comms.NewMessageId(), card.rev, hash))
        end
    end
    if not card.text then card.rev, card.hash = nil, nil end
end

-- Re-reads this character and shares the card if anything changed (or `force`).
function Crew.Share(force)
    if not ns.db then return end
    -- Note this character as one of yours in this guild.
    local chars = Chars(true)
    if chars then
        chars[ns.player.name] = { class = ns.player.class, level = (UnitLevel and UnitLevel("player")) or nil, at = time() }
    end
    local card = BuildOwn()
    local cards = Cards(true)
    if cards then
        -- Earlier versions filed a character with a surname under its first name only.
        if ns.player.first ~= ns.player.name then cards[ns.player.first] = nil end
        -- The revision stays with the card until it is sent again and says otherwise.
        local old = cards[ns.player.name]
        if type(old) == "table" then card.rev, card.hash, card.text = old.rev, old.hash, old.text end
        cards[ns.player.name] = card
        Notify()
    end
    local signature = Signature(card)
    -- Not in a guild: nothing can go out, so don't count this as shared.
    if not cards then return end
    if not force and signature == lastSignature then return end
    lastSignature = signature
    Broadcast(card)
end

-- Several changes in a row become one share. A forced share stays forced even if a
-- plain change resets the timer.
local pendingForce = false
local function ShareSoon(force, delay)
    pendingForce = pendingForce or force
    local token = {}
    shareToken = token
    ns.After(delay or SHARE_DELAY, function()
        if shareToken ~= token then return end
        -- Point the hidden model at the character now, and read it a moment later.
        RefreshMirror()
        ns.After(1.5, function()
            if shareToken ~= token then return end
            local forced = pendingForce
            pendingForce = false
            Crew.Share(forced)
        end)
    end)
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------

local function CardFor(sender)
    local cards = Cards(true)
    if not cards then return nil end
    local name = ns.ShortName(sender)
    if name == ns.player.name then return nil end
    local card = cards[name]
    if type(card) ~= "table" then
        card = { gear = {}, profs = {} }
        cards[name] = card
    end
    if type(card.gear) ~= "table" then card.gear = {} end
    if type(card.profs) ~= "table" then card.profs = {} end
    card.seen = time()
    return card
end

-- Writes down one message of a card as it is heard: an R starts the transcript, the F
-- (OnFiled) closes it. A message that can't be written down ends it early.
local function Note(f, sender)
    if replaying then return end
    local name = ns.ShortName(sender)
    if name == ns.player.name then return end
    local h = hearing[name]
    if f[2] == "R" then
        h = { lines = {}, size = 0 }
        hearing[name] = h
    elseif not h then
        return
    end
    local line = Line(f)
    if not line or #h.lines >= MAX_LINES or h.size + #line > MAX_TEXT then
        hearing[name] = nil
        return
    end
    h.lines[#h.lines + 1] = line
    h.size = h.size + #line + 1
end

Crew.CardFor = CardFor -- for Stats.lua and Recipes.lua, which file what they hear on the same card
Crew.Changed = Notify
Crew.ShareSoon = ShareSoon -- (force): something on this character's card changed
Crew.Note = Note -- for Recipes.lua, whose messages are part of the card

-- Drops a member's card (an officer removed everything from them).
function Crew.Forget(name)
    local cards = Cards(false)
    if not cards or name == ns.player.name or cards[name] == nil then return end
    cards[name] = nil
    Notify()
end

local function OnCard(f, sender)
    Note(f, sender) -- before any check: the transcript is what was sent
    local Comms = ns.Comms
    -- A malformed card is dropped whole, so it can't blank a good one.
    local level = Comms.Number(f[7], 1, 200)
    local worn = f[8]
    if not level or type(worn) ~= "string" or #worn ~= NUM_SLOTS or not worn:match("^[01]+$") then return end
    local card = CardFor(sender)
    if not card then return end
    if not replaying then card.from = nil end -- heard from the member themself: no longer a passed-on copy
    local class = f[4]
    card.class = (type(class) == "string" and #class <= 20 and class:match("^%u+$")) and class or nil
    card.race = Comms.Number(f[5], 0, 9999) or 0
    card.sex = Comms.Number(f[6], 0, 3) or 0
    card.level = level
    for slot = 1, NUM_SLOTS do
        if worn:sub(slot, slot) ~= "1" then card.gear[slot] = nil end
    end

    local profs = {}
    for _, entry in ipairs(Comms.Split(f[9] or "", ";")) do
        local name, skill, maxSkill, icon = entry:match("^([^:]+):(%d+):(%d+):(%d*)$")
        name = name and Comms.Clean(name, 30)
        if name and name ~= "" and #profs < MAX_PROFS then
            profs[#profs + 1] = {
                name = name,
                skill = Comms.Number(skill, 0, 2000) or 0,
                max = Comms.Number(maxSkill, 0, 2000) or 0,
                icon = Comms.Number(icon, 1, 99999999),
            }
        end
    end
    card.profs = profs
    Notify()
end

local function OnGear(f, sender)
    Note(f, sender)
    local Comms = ns.Comms
    local card = CardFor(sender)
    if not card then return end
    for i = 4, #f do
        local slot, item = f[i]:match("^(%d+)=(item:%d[%d:%-]*)$")
        slot = Comms.Number(slot, 1, NUM_SLOTS)
        if slot and #item <= MAX_ITEM then card.gear[slot] = item end
    end
    Notify()
end

local function OnLooks(f, sender)
    Note(f, sender)
    local Comms = ns.Comms
    local card = CardFor(sender)
    if not card then return end
    if f[4] ~= "1" or type(card.looks) ~= "table" then card.looks = {} end
    for i = 5, #f do
        local slot, id = f[i]:match("^(%d+)=(%d+)$")
        slot = Comms.Number(slot, 1, NUM_SLOTS)
        id = Comms.Number(id, 1, 2147483647)
        if slot and id then card.looks[slot] = id end
    end
    Notify()
end

-- Their main and their characters, as they tell it. Members.lua only groups two
-- characters when each one's card names the other.
local function OnKin(f, sender)
    Note(f, sender)
    local Comms = ns.Comms
    local card = CardFor(sender)
    if not card then return end
    local main = Comms.Clean(f[4] or "", 40)
    if main == "" then
        card.main, card.kin = nil, nil
    else
        card.main, card.kin = main, {}
        for i = 5, math.min(#f, 4 + MAX_KIN) do
            local name = Comms.Clean(f[i], 40)
            if name ~= "" then card.kin[#card.kin + 1] = name end
        end
    end
    Notify()
end

---------------------------------------------------------------------------
-- Whole cards: from a transcript, and for Relay.lua to pass on
---------------------------------------------------------------------------

-- The handlers a transcript's lines are run through, by kind.
local READ = {
    R = OnCard, K = OnKin, E = OnGear, V = OnLooks,
    B = function(f, sender) if ns.Recipes then ns.Recipes.Receive(f, sender) end end,
}

-- Makes a member's card from a transcript, in place of the one held. `from` names the
-- guildmate who passed it on, nil when the member's own addon was heard sending it.
-- false, with the old card left alone, when the transcript doesn't start with a card.
local function Install(name, text, rev, hash, from)
    local cards = Cards(true)
    if not cards or name == ns.player.name then return false end
    local lines = Cut(text, "~")
    if lines[1] ~= name or #lines < 2 or #lines > MAX_LINES + 1 then return false end
    local old = cards[name]
    -- Trophy counts are filed on the card too (Stats.lua) and aren't part of it.
    local fresh = { gear = {}, profs = {}, stats = type(old) == "table" and old.stats or nil }
    cards[name] = fresh
    replaying = true
    for i = 2, #lines do
        local parts = Cut(lines[i], "^")
        local kind = parts[1]
        local read = ((i == 2) == (kind == "R")) and READ[kind] -- an R first, and only first
        if not read then
            fresh.level = nil
            break
        end
        local f = { ns.Comms.PROTOCOL, kind, "" }
        for n = 2, #parts do f[#f + 1] = parts[n] end
        local ok = pcall(read, f, name)
        if not ok or not fresh.level then
            fresh.level = nil
            break
        end
    end
    replaying = false
    if not fresh.level then
        cards[name] = old
        return false
    end
    fresh.rev, fresh.hash, fresh.text, fresh.from = rev, hash, text, from
    -- How old the picture is: heard just now, or last changed at its revision.
    fresh.seen = from and math.min(rev, time()) or time()
    Notify()
    return true
end

-- "That was all of it", from the member themself: if every message since their R was
-- heard, the card now has a revision and can be passed on.
local function OnFiled(f, sender)
    local name = ns.ShortName(sender)
    local h = hearing[name]
    hearing[name] = nil
    local rev, hash = ns.Comms.Number(f[4], 1, MAX_TIME), f[5]
    if not rev or rev > time() + CLOCK_SLACK then return end
    if type(hash) ~= "string" or not hash:match("^%x%x%x%x%x%x$") then return end
    if h then
        local text = name .. "~" .. table.concat(h.lines, "~")
        if not text:find("[|%c]") and ns.Companion.Hash(text) == hash and Install(name, text, rev, hash, nil) then return end
    end
    -- A message was missed (or this client logged in halfway through). What is held
    -- may be a mix of old and new.
    local cards = Cards(false)
    local card = cards and cards[name]
    if type(card) ~= "table" then return end
    if card.hash == hash and type(card.text) == "string" then
        -- The whole card is here from before, and the member says it still stands.
        Install(name, card.text, rev, hash, nil)
    else
        -- Remember which card is the right one: Wants takes it from whoever has it whole.
        card.wantRev, card.wantHash = rev, hash
    end
end

-- Six hex digits standing for a member's card in the relay's lists. "@" keeps them
-- apart from the member's sheet from Blizzard's site.
local function CardId(name)
    return ns.Companion.Id("@" .. name)
end

-- { [id] = name } for every roster member. An id that Companion.lua uses for something
-- else (one chance in thousands) is left out: that member's card just isn't passed on.
local function CardNames()
    if not cardNames then
        cardNames = {}
        for _, member in ipairs(ns.Members.List()) do
            local id = CardId(member.name)
            if not ns.Companion.Knows(id) then cardNames[id] = member.name end
        end
    end
    return cardNames
end

-- A card that may be passed on: whole, with its revision, and neither its member nor
-- whoever passed it on has been blocked.
local function Passable(name, card)
    if type(card) ~= "table" or type(card.rev) ~= "number" or type(card.hash) ~= "string" or type(card.text) ~= "string" then return false end
    if ns.Mod and (ns.Mod.IsBlocked(name) or (card.from and ns.Mod.IsBlocked(card.from))) then return false end
    return true
end

-- The cards this client could pass on, its own among them, for Relay.lua:
-- { { id =, rev =, hash =, text =, name = }, ... }
function Crew.Docs()
    local list = {}
    local cards = Cards(false)
    if not cards then return list end
    for id, name in pairs(CardNames()) do
        local card = cards[name]
        if Passable(name, card) then
            list[#list + 1] = { id = id, rev = card.rev, hash = card.hash, text = card.text, name = name }
        end
    end
    return list
end

function Crew.Doc(id)
    local name = CardNames()[id]
    local cards = name and Cards(false)
    local card = cards and cards[name]
    if not Passable(name, card) then return nil end
    return { id = id, rev = card.rev, hash = card.hash, text = card.text, name = name }
end

-- Would the card a guildmate offers (by id, revision and hash) be news here? Never
-- this character's own, one for someone off the roster or blocked, one from before an
-- officer wiped that member, or one dated in the future.
function Crew.Wants(id, rev, hash)
    local name = CardNames()[id]
    if not name or name == ns.player.name then return false end
    if rev > time() + CLOCK_SLACK then return false end
    if ns.Mod and ns.Mod.Rejects({ who = name, t = rev }) then return false end
    local cards = Cards(false)
    local card = cards and cards[name]
    if type(card) ~= "table" then return true end
    if card.hash ~= hash and card.wantHash == hash and card.wantRev == rev then return true end -- the very card the member said they sent
    if card.from then
        -- Passed on by someone since blocked: anything else is better.
        if ns.Mod and ns.Mod.IsBlocked(card.from) then return true end
    elseif (card.seen or 0) > rev + HEARD_SLACK then
        return false -- the member has been heard since that card was made
    end
    if card.hash == hash then return false end
    if type(card.rev) ~= "number" or type(card.hash) ~= "string" then return true end
    return rev > card.rev or (rev == card.rev and hash > card.hash)
end

-- A card a guildmate passed on, whole. Relay.lua has already checked the sender's rank;
-- the text is checked here like anything else from outside. true when it was kept.
function Crew.Accept(text, rev, hash, from)
    if type(text) ~= "string" or #text > MAX_TEXT or text:find("[|%c]") then return false end
    if type(rev) ~= "number" or rev < 1 or rev > time() + CLOCK_SLACK then return false end
    if type(hash) ~= "string" or ns.Companion.Hash(text) ~= hash then return false end
    local name = text:match("^([^~]+)~")
    if not name then return false end
    local id = CardId(name)
    if CardNames()[id] ~= name or not Crew.Wants(id, rev, hash) then return false end
    -- An officer answering for their own card is the member themself speaking.
    if from == name then from = nil end
    return Install(name, text, rev, hash, from)
end

-- How many cards are held with a revision, and how many of those were passed on by a
-- guildmate: for /gt companion.
function Crew.Held()
    local whole, passedOn = 0, 0
    for _, doc in ipairs(Crew.Docs()) do
        whole = whole + 1
        local card = Crew.Get(doc.name)
        if card and card.from then passedOn = passedOn + 1 end
    end
    return whole, passedOn
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------

function Crew.Start()
    ns.Comms.Handle("R", OnCard)
    ns.Comms.Handle("E", OnGear)
    ns.Comms.Handle("V", OnLooks)
    ns.Comms.Handle("K", OnKin)
    ns.Comms.Handle("F", OnFiled)
    ns.Members.OnChange(function() cardNames = nil end)
    RefreshMirror()

    -- Someone just logged in: let them have this card too, a little after they settle.
    ns.Comms.OnHello(function(_, isReply)
        if isReply or time() - lastGreet < GREET_COOLDOWN then return end
        lastGreet = time()
        ShareSoon(true, 25 + math.random() * 30)
    end)

    ns.On("PLAYER_EQUIPMENT_CHANGED", function() ShareSoon(false) end)
    ns.On("PLAYER_LEVEL_UP", function() ShareSoon(false) end)
    ns.On("SKILL_LINES_CHANGED", function() ShareSoon(false) end)
    ns.On("PLAYER_GUILD_UPDATE", function() ShareSoon(false) end)
    -- Joined a guild after logging in: the login share went nowhere.
    ns.Comms.OnJoinedGuild(function() ShareSoon(true, 10) end)
    ShareSoon(true, 15)
end
