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
--
-- A card is shared at login, when gear, level or professions change, and again when
-- someone else logs in (so they get the cards of everyone online).
local ADDON, ns = ...

local Crew = {}
ns.Crew = Crew

local NUM_SLOTS = 19
local SHARE_DELAY = 8        -- seconds of quiet before a change is shared
local GREET_COOLDOWN = 300   -- at most one re-share for newcomers per five minutes
local MAX_ITEM = 120
local MAX_PROFS = 8

local listeners = {}
local lastSignature
local shareToken
local lastGreet = 0

function Crew.OnChange(fn)
    listeners[#listeners + 1] = fn
end

local function Notify()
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

function Crew.Get(name)
    local cards = Cards(false)
    return cards and cards[name] or nil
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
    return {
        class = ns.player.class,
        race = type(raceID) == "number" and raceID or 0,
        sex = type(sex) == "number" and sex or 0,
        level = (UnitLevel and UnitLevel("player")) or 0,
        gear = ReadGear(),
        looks = ReadLooks(),
        stats = ns.Stats.Snapshot(),
        profs = ReadProfessions(),
        seen = time(),
    }
end

local function Signature(card)
    local parts = { tostring(card.class), card.race, card.sex, card.level }
    for slot = 1, NUM_SLOTS do parts[#parts + 1] = card.gear[slot] or "" end
    for _, prof in ipairs(card.profs) do parts[#parts + 1] = prof.name .. prof.skill end
    for slot = 1, NUM_SLOTS do parts[#parts + 1] = card.looks and card.looks[slot] or "" end
    return table.concat(parts, "|")
end

local function Broadcast(card)
    local Comms = ns.Comms
    local worn, profs = {}, {}
    for slot = 1, NUM_SLOTS do worn[slot] = card.gear[slot] and "1" or "0" end
    for _, prof in ipairs(card.profs) do
        local name = Comms.Clean(prof.name, 30):gsub("[:;]", "")
        profs[#profs + 1] = name .. ":" .. prof.skill .. ":" .. prof.max .. ":" .. (prof.icon or "")
    end
    Comms.Queue(Comms.Pack(Comms.PROTOCOL, "R", Comms.NewMessageId(), card.class, card.race, card.sex,
        card.level, table.concat(worn), table.concat(profs, ";")))

    -- Gear, then looks, each packed into as few messages as it fits.
    local fields, size, head, sentAny = {}, 0, nil, false
    local function Flush()
        if #fields == 0 then return end
        Comms.Queue(head(sentAny) .. "\t" .. table.concat(fields, "\t"))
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
end

-- Re-reads this character and shares the card if anything changed (or `force`).
function Crew.Share(force)
    if not ns.db then return end
    local card = BuildOwn()
    local cards = Cards(true)
    if cards then
        -- Earlier versions filed a character with a surname under its first name only.
        if ns.player.first ~= ns.player.name then cards[ns.player.first] = nil end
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

Crew.CardFor = CardFor -- for Stats.lua, which files its numbers on the same card

-- Drops a member's card (an officer removed everything from them).
function Crew.Forget(name)
    local cards = Cards(false)
    if not cards or name == ns.player.name or cards[name] == nil then return end
    cards[name] = nil
    Notify()
end

local function OnCard(f, sender)
    local Comms = ns.Comms
    -- A malformed card is dropped whole, so it can't blank a good one.
    local level = Comms.Number(f[7], 1, 200)
    local worn = f[8]
    if not level or type(worn) ~= "string" or #worn ~= NUM_SLOTS or not worn:match("^[01]+$") then return end
    local card = CardFor(sender)
    if not card then return end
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

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------

function Crew.Start()
    ns.Comms.Handle("R", OnCard)
    ns.Comms.Handle("E", OnGear)
    ns.Comms.Handle("V", OnLooks)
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
