-- The companion app's data: what Blizzard's website knows about each guild member.
--
-- Guild Tales Companion is a separate Windows app. It asks Blizzard's web API about the
-- guild and writes the answers into an addon folder, GuildTales_Data, as one table:
-- GuildTalesCompanionData (the format is in that project's docs/data-format.md). The
-- game loads that folder before this addon (OptionalDeps in the TOC). An app from
-- before the rename writes FishTales_Data and FishTalesCompanionData; both are read.
--
-- This file checks the table the way Comms.lua checks a message from a stranger and
-- keeps one sheet per member in the saved data, so the roster and the profile window
-- can show gear and professions for members who don't run Guild Tales. Relay.lua passes
-- the same sheets between guildmates, so the store holds sheets from two places: the
-- app on this computer, and members of a trusted rank who shared theirs.
--   GuildTalesDB.sheets[guild][key] = { name =, rev =, hash =, text =, from =, got = }
--     key   the name in lower case       rev   when this picture was first fetched
--     hash  of the text, last login left out: two fetches of an unchanged character
--           are the same sheet and are never sent twice
--     text  the sheet as one line (see Encode); this is what travels
--     from  who shared it; nil when this computer's app wrote it     got  when
--
-- Guild Tales works the same when the folder, the table or any field in it is missing.
-- A member named in the guild info's "GT private:" line is never shown, sent or kept
-- from a guildmate, nor is one whose profile Blizzard won't show (sharing switched off,
-- or below level 10).
local ADDON, ns = ...

local Companion = {}
ns.Companion = Companion

local FORMAT = 1
local NUM_SLOTS = 19
local MAX_ITEM = 120
local MAX_PROFS = 8
local MAX_TIME = 4294967295
local MAX_NAME = 60
local MAX_TEXT = 8000      -- one member's sheet as text, in bytes
local MAX_DOCS = 6000      -- sheets and recipe name lists kept per guild
local MAX_RECIPE = 999999  -- the highest recipe id taken
local MAX_RECIPES = 600    -- recipes kept per profession of one member
local MAX_RECIPE_PROFS = 14
local NAME_BUCKET = 250    -- recipe names travel in lists of ids 0-249, 250-499, ...
local CLOCK_SLACK = 86400  -- a sheet dated further ahead than this is refused

-- The API names a profession by its skill line; the game's icon for each.
local PROF_ICONS = {
    [129] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",   -- First Aid
    [164] = "Interface\\Icons\\Trade_BlackSmithing",
    [165] = "Interface\\Icons\\INV_Misc_ArmorKit_17",         -- Leatherworking
    [171] = "Interface\\Icons\\Trade_Alchemy",
    [182] = "Interface\\Icons\\Trade_Herbalism",
    [185] = "Interface\\Icons\\INV_Misc_Food_15",             -- Cooking
    [186] = "Interface\\Icons\\Trade_Mining",
    [197] = "Interface\\Icons\\Trade_Tailoring",
    [202] = "Interface\\Icons\\Trade_Engineering",
    [333] = "Interface\\Icons\\Trade_Engraving",              -- Enchanting
    [356] = "Interface\\Icons\\Trade_Fishing",
    [393] = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",        -- Skinning
    [755] = "Interface\\Icons\\INV_Misc_Gem_01",              -- Jewelcrafting
    [773] = "Interface\\Icons\\INV_Inscription_Tradeskill01", -- Inscription
}

-- Their names in English, for a recipe list whose owner's profession line is missing.
local PROF_NAMES = {
    [129] = "First Aid", [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy",
    [182] = "Herbalism", [185] = "Cooking", [186] = "Mining", [197] = "Tailoring",
    [202] = "Engineering", [333] = "Enchanting", [356] = "Fishing", [393] = "Skinning",
    [755] = "Jewelcrafting", [773] = "Inscription",
}

local merged                -- what the app's table held, once it has been merged into the store
local listeners = {}        -- fn() when a sheet arrives or goes
local parsed = setmetatable({}, { __mode = "k" }) -- [doc] = { text =, sheet = }
local rosterIds             -- [id] = name, for members sheets may be kept for
local bookIds               -- [id] = "#n", for every recipe name list there can be

local function Key(name)
    return type(name) == "string" and name:lower() or ""
end

---------------------------------------------------------------------------
-- Checking a sheet, wherever it came from
---------------------------------------------------------------------------

local function Int(value, low, high)
    if type(value) ~= "number" or value ~= value then return nil end
    value = math.floor(value)
    if value < low or value > high then return nil end
    return value
end

-- Text that is safe to show: no escape codes, no control characters, not too long.
local function Text(value, max)
    if type(value) ~= "string" then return nil end
    value = value:gsub("[|%c]", ""):sub(1, max)
    if value == "" then return nil end
    return value
end

-- One member as a sheet, or nil when the entry makes no sense. A field that was left
-- out stays out: absent means "not known", never "none".
--   { source = "api", at =, lastLogin =, seen =, hidden =, level =, class =, race =,
--     sex =, spec =, gear = { [slot] = item }, looks = { [slot] = id },
--     profs = { { name =, skill =, max =, icon =, id = }, ... },
--     recipes = { [professionId] = { recipeId, ... sorted } } }
local function Sheet(m)
    if type(m) ~= "table" then return nil end
    local at = Int(m.at, 1, MAX_TIME)
    if not at then return nil end
    local sheet = { source = "api", at = at }
    sheet.lastLogin = Int(m.lastLogin, 1, MAX_TIME)
    sheet.seen = sheet.lastLogin or at -- how old the picture is
    sheet.level = Int(m.level, 1, 200)
    if type(m.class) == "string" and #m.class <= 20 and m.class:match("^%u+$") then sheet.class = m.class end
    sheet.race = Int(m.race, 0, 9999) or 0
    sheet.sex = Int(m.sex, 0, 3) or 0
    if m.hidden == true then
        sheet.hidden = true
        return sheet
    end
    sheet.spec = Text(m.spec, 40)

    sheet.gear = {}
    if type(m.gear) == "table" then
        for slot, item in pairs(m.gear) do
            slot = Int(slot, 1, NUM_SLOTS)
            if slot and type(item) == "string" and #item <= MAX_ITEM and item:match("^item:%d[%d:%-]*$") then
                sheet.gear[slot] = item
            end
        end
    end
    if type(m.looks) == "table" then
        sheet.looks = {}
        for slot, id in pairs(m.looks) do
            slot, id = Int(slot, 1, NUM_SLOTS), Int(id, 1, 2147483647)
            if slot and id then sheet.looks[slot] = id end
        end
    end
    sheet.profs = {}
    if type(m.profs) == "table" then
        for i = 1, #m.profs do
            local prof = m.profs[i]
            local name = type(prof) == "table" and Text(prof.name, 30)
            if name and #sheet.profs < MAX_PROFS then
                local id = Int(prof.id, 1, 99999)
                sheet.profs[#sheet.profs + 1] = {
                    name = name, id = id, icon = id and PROF_ICONS[id] or nil,
                    skill = Int(prof.skill, 0, 2000) or 0,
                    max = Int(prof.max, 0, 2000) or 0,
                }
            end
        end
    end
    -- Known recipes by profession id. These are the API's own recipe ids, which the
    -- game can't look up: their names come separately (see Book below).
    if type(m.recipes) == "table" then
        local profCount = 0
        for profId, ids in pairs(m.recipes) do
            profId = Int(profId, 1, 99999)
            if profId and type(ids) == "table" and profCount < MAX_RECIPE_PROFS then
                local list = {}
                for i = 1, math.min(#ids, MAX_RECIPES) do
                    local id = Int(ids[i], 1, MAX_RECIPE)
                    if id then list[#list + 1] = id end
                end
                if #list > 0 then
                    table.sort(list)
                    sheet.recipes = sheet.recipes or {}
                    sheet.recipes[profId] = list
                    profCount = profCount + 1
                end
            end
        end
    end
    return sheet
end

-- One list of recipe names (ids n * 250 to n * 250 + 249), checked:
--   { book = n, names = { [recipeId] = name } }
local function Book(m, bucket)
    if type(m) ~= "table" or type(m.names) ~= "table" or not Int(m.at, 1, MAX_TIME) then return nil end
    local book = { book = bucket, names = {}, at = m.at }
    local count = 0
    for id, name in pairs(m.names) do
        id, name = Int(id, 1, MAX_RECIPE), Text(name, 60)
        if id and name and math.floor(id / NAME_BUCKET) == bucket and count < NAME_BUCKET then
            book.names[id] = name
            count = count + 1
        end
    end
    if count == 0 then return nil end
    return book
end

-- A stored line is a member's sheet, or a list of recipe names when its name is "#n".
local function Check(name, m)
    local bucket = name:match("^#(%d+)$")
    if bucket then return Book(m, tonumber(bucket)) end
    if name:sub(1, 1) == "#" then return nil end
    return Sheet(m)
end

---------------------------------------------------------------------------
-- A sheet as one line of text
---------------------------------------------------------------------------

-- name ^ level ^ class ^ race ^ sex ^ spec ^ professions ^ gear ^ looks ^ recipes ^ lastLogin
--   professions  id:name:skill:max joined by ";"
--   gear         slot=itemString joined by ";"      looks  slot=appearanceID, the same
--   recipes      professionId:id,id,id joined by ";", the ids sorted and each written
--                in base 36 as its distance from the one before
-- A member whose profile Blizzard won't show is just:  name ^ !
-- (so a guildmate holding an older sheet of theirs drops it).
-- A list of recipe names is:  #n ^ id=name;id=name ^

-- The characters the line is built with can't appear inside a name.
local function Plain(text)
    return (text:gsub("[%^;:=]", ""))
end

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"

local function Base36(n)
    local text = ""
    repeat
        local digit = n % 36
        text = DIGITS:sub(digit + 1, digit + 1) .. text
        n = math.floor(n / 36)
    until n == 0
    return text
end

local function EncodeRecipes(recipes)
    local parts, profIds = {}, {}
    for profId in pairs(recipes or {}) do profIds[#profIds + 1] = profId end
    table.sort(profIds)
    for _, profId in ipairs(profIds) do
        local steps, last = {}, 0
        for i, id in ipairs(recipes[profId]) do
            steps[i] = Base36(id - last)
            last = id
        end
        parts[#parts + 1] = profId .. ":" .. table.concat(steps, ",")
    end
    return table.concat(parts, ";")
end

local function EncodeBook(bucket, names)
    local ids, parts = {}, {}
    for id in pairs(names) do ids[#ids + 1] = id end
    table.sort(ids)
    for i, id in ipairs(ids) do parts[i] = id .. "=" .. names[id]:gsub("[%^;]", "") end
    return "#" .. bucket .. "^" .. table.concat(parts, ";") .. "^"
end

local function Encode(name, sheet)
    if sheet.hidden then return name .. "^!" end
    local profs, gear, looks = {}, {}, {}
    for _, prof in ipairs(sheet.profs) do
        local profName = Plain(prof.name)
        if profName ~= "" then
            profs[#profs + 1] = (prof.id or "") .. ":" .. profName .. ":" .. prof.skill .. ":" .. prof.max
        end
    end
    for slot = 1, NUM_SLOTS do
        if sheet.gear[slot] then gear[#gear + 1] = slot .. "=" .. sheet.gear[slot] end
        if sheet.looks and sheet.looks[slot] then looks[#looks + 1] = slot .. "=" .. sheet.looks[slot] end
    end
    return table.concat({
        name, sheet.level or "", sheet.class or "", sheet.race, sheet.sex, sheet.spec and Plain(sheet.spec) or "",
        table.concat(profs, ";"), table.concat(gear, ";"), table.concat(looks, ";"),
        EncodeRecipes(sheet.recipes), sheet.lastLogin or "",
    }, "^")
end

-- The name and the fields of a line, as the table Sheet() checks. nil for nonsense.
local function Decode(text, rev)
    local f, n = {}, 0
    for field in (text .. "^"):gmatch("([^%^]*)%^") do
        n = n + 1
        f[n] = field
    end
    local name = f[1]
    if not name or name == "" or #name > MAX_NAME or name ~= Plain(name) then return nil end
    if name:sub(1, 1) == "#" then
        -- A list of recipe names.
        if n ~= 3 or f[3] ~= "" then return nil end
        local names = {}
        for entry in f[2]:gmatch("[^;]+") do
            local id, recipe = entry:match("^(%d+)=(.+)$")
            if id then names[tonumber(id)] = recipe end
        end
        return name, { at = rev, names = names }
    end
    if n == 2 and f[2] == "!" then return name, { at = rev, hidden = true } end
    if n ~= 11 then return nil end
    local m = {
        at = rev, level = tonumber(f[2]), class = f[3], race = tonumber(f[4]), sex = tonumber(f[5]),
        spec = f[6], lastLogin = tonumber(f[11]), profs = {}, gear = {}, looks = {}, recipes = {},
    }
    for entry in f[10]:gmatch("[^;]+") do
        local profId, steps = entry:match("^(%d+):([0-9a-z,]+)$")
        if profId then
            local ids, last = {}, 0
            for step in steps:gmatch("[^,]+") do
                last = last + (tonumber(step, 36) or 0)
                ids[#ids + 1] = last
            end
            m.recipes[tonumber(profId)] = ids
        end
    end
    for entry in f[7]:gmatch("[^;]+") do
        local id, profName, skill, max = entry:match("^(%d*):([^:]+):(%d+):(%d+)$")
        if profName then
            m.profs[#m.profs + 1] = { id = tonumber(id), name = profName, skill = tonumber(skill), max = tonumber(max) }
        end
    end
    for entry in f[8]:gmatch("[^;]+") do
        local slot, item = entry:match("^(%d+)=(.+)$")
        if slot then m.gear[tonumber(slot)] = item end
    end
    for entry in f[9]:gmatch("[^;]+") do
        local slot, id = entry:match("^(%d+)=(%d+)$")
        if slot then m.looks[tonumber(slot)] = tonumber(id) end
    end
    return name, m
end

-- Plain arithmetic, so every client and every Lua gets the same answer.
local function Hash(text, multiplier, modulus)
    local h = 7
    for i = 1, #text do h = (h * multiplier + text:byte(i)) % modulus end
    return h
end

local function Hex(text)
    return string.format("%06x", Hash(text, 31, 16777213))
end

-- A sheet's hash covers everything but the last field (the last login), which moves
-- every time the member plays whether or not anything else did.
local function HashOf(text)
    return Hex(text:match("^(.*)%^[^%^]*$") or text)
end

-- Six hex digits standing for a member's name in the relay's lists. Only A to Z are
-- folded, so the answer doesn't depend on how a client lower-cases other letters.
function Companion.Id(name)
    local folded = name:gsub("[A-Z]", function(c) return string.char(c:byte() + 32) end)
    return string.format("%06x", Hash(folded, 131, 16777199))
end

-- Six hex digits for any text: Crew.lua hashes a card's transcript with it.
Companion.Hash = Hex

-- Twelve hex digits for a whole list.
function Companion.Digest(text)
    return Hex(text) .. string.format("%06x", Hash(text, 131, 16777199))
end

---------------------------------------------------------------------------
-- The store
---------------------------------------------------------------------------

local function Store(create)
    local guild = ns.GuildName()
    if not guild or not ns.db then return nil end
    if type(ns.db.sheets) ~= "table" then
        if not create then return nil end
        ns.db.sheets = {}
    end
    if type(ns.db.sheets[guild]) ~= "table" then
        if not create then return nil end
        ns.db.sheets[guild] = {}
    end
    return ns.db.sheets[guild]
end

local function Changed()
    for i = 1, #listeners do listeners[i]() end
end

function Companion.OnChange(fn)
    listeners[#listeners + 1] = fn
end

local function LastLogin(text)
    return tonumber(text:match("%^(%d*)$")) or 0
end

-- Why the app's table can't be used, or nil when it can: for /gt companion.
local function Problem(data, guild)
    if data == nil then return "none" end
    if type(data) ~= "table" then return "broken" end
    if data.format ~= FORMAT then return "format" end
    if type(data.guilds) ~= "table" then return "broken" end
    if not guild then return "noguild" end
    local g = data.guilds[guild]
    if type(g) ~= "table" or type(g.members) ~= "table" then return "otherguild" end
    return nil
end

-- What a stored line holds, checked: a sheet, a list of recipe names (see Check), or
-- false for one that makes no sense (kept from an older version, say).
local function Parsed(doc)
    local cached = parsed[doc]
    if cached and cached.text == doc.text then return cached.sheet end
    local sheet
    if type(doc.text) == "string" and type(doc.rev) == "number" then
        local name, m = Decode(doc.text, doc.rev)
        sheet = name and Check(name, m) or nil
        if sheet then sheet.from = doc.from end
    end
    parsed[doc] = { text = doc.text, sheet = sheet or false }
    return sheet or false
end

-- Files one line from the app. A line that says the same as the one already held keeps
-- that one's revision, so a daily sync of a guild where little changed makes little to
-- send.
local function Put(store, name, text, rev)
    local hash, key = HashOf(text), Key(name)
    local doc = store[key]
    if type(doc) == "table" and doc.hash == hash and Parsed(doc) then
        -- The same picture. It counts as this computer's own from now on.
        doc.from = nil
        if LastLogin(text) > LastLogin(doc.text) then doc.text = text end
    elseif type(doc) ~= "table" or (doc.rev or 0) < rev or not Parsed(doc) then
        store[key] = { name = name, rev = rev, hash = hash, text = text, got = time() }
    end
end

-- Puts what the app wrote for this guild into the store, once.
local function MergeApp()
    local guild = ns.GuildName()
    local data = _G.GuildTalesCompanionData or _G.FishTalesCompanionData
    if merged and merged.guild == guild and merged.data == data then return end
    merged = { guild = guild, data = data, total = 0, sheets = 0, hidden = 0, recipes = 0 }
    merged.problem = Problem(data, guild)
    if merged.problem then return end
    local store = Store(true)
    if not store then
        merged = nil -- the saved data isn't loaded yet: try again when asked next
        return
    end
    merged.generated = Int(data.generated, 1, MAX_TIME)
    merged.app = Text(data.app, 20)
    for name, m in pairs(data.guilds[guild].members) do
        local sheet = type(name) == "string" and #name <= MAX_NAME and name:sub(1, 1) ~= "#" and Sheet(m) or nil
        name = sheet and Text(name, MAX_NAME)
        name = name and Plain(name)
        if name and name ~= "" then
            merged.total = merged.total + 1
            if sheet.hidden then merged.hidden = merged.hidden + 1 else merged.sheets = merged.sheets + 1 end
            Put(store, name, Encode(name, sheet), sheet.at)
        end
    end
    -- The names of the recipes, in lists of neighbouring ids so that one new recipe in
    -- the guild means one short list to send again.
    if type(data.recipeNames) == "table" then
        local buckets = {}
        for id, name in pairs(data.recipeNames) do
            id, name = Int(id, 1, MAX_RECIPE), Text(name, 60)
            if id and name then
                local bucket = math.floor(id / NAME_BUCKET)
                buckets[bucket] = buckets[bucket] or {}
                buckets[bucket][id] = name
                merged.recipes = merged.recipes + 1
            end
        end
        local rev = merged.generated or time()
        for bucket, names in pairs(buckets) do
            Put(store, "#" .. bucket, EncodeBook(bucket, names), rev)
        end
    end
    rosterIds = nil
end

-- A stored line that may be shown and passed on: its member isn't on the private line,
-- and whoever shared it hasn't been blocked since.
local function Usable(doc)
    if type(doc) ~= "table" or type(doc.name) ~= "string" or type(doc.text) ~= "string" then return false end
    if ns.Members.InfoPrivate(doc.name) then return false end
    if doc.from and ns.Mod and ns.Mod.IsBlocked(doc.from) then return false end
    return true
end

---------------------------------------------------------------------------
-- Questions other files ask
---------------------------------------------------------------------------

-- The member's sheet, or nil: no data, a private or hidden member, or nothing on them.
-- sheet.from names the guildmate who shared it; nil when this computer's app wrote it.
function Companion.Get(name)
    MergeApp()
    if type(name) ~= "string" or name:sub(1, 1) == "#" then return nil end
    local store = Store(false)
    local doc = store and store[Key(name)]
    if not doc or not Usable(doc) then return nil end
    local sheet = Parsed(doc)
    if not sheet or sheet.hidden then return nil end
    return sheet
end

-- A recipe's name, or nil when no list this client holds has it.
function Companion.RecipeName(id)
    MergeApp()
    local store = Store(false)
    local doc = store and store["#" .. math.floor(id / NAME_BUCKET)]
    if not doc or not Usable(doc) then return nil end
    local book = Parsed(doc)
    return book and book.names and book.names[id] or nil
end

-- A profession's English name and icon by the API's id, for when no sheet names it.
function Companion.ProfessionName(id)
    return PROF_NAMES[id]
end

function Companion.ProfessionIcon(id)
    return PROF_ICONS[id]
end

-- { [id] = name } for every roster member a sheet may be kept for.
local function RosterIds()
    if not rosterIds then
        rosterIds = {}
        for _, member in ipairs(ns.Members.List()) do
            if not ns.Members.InfoPrivate(member.name) then rosterIds[Companion.Id(member.name)] = member.name end
        end
    end
    return rosterIds
end

-- { [id] = "#n" } for every list of recipe names there can be.
local function BookIds()
    if not bookIds then
        bookIds = {}
        for bucket = 0, math.floor(MAX_RECIPE / NAME_BUCKET) do
            bookIds[Companion.Id("#" .. bucket)] = "#" .. bucket
        end
    end
    return bookIds
end

-- The name a relay id stands for: a roster member, or a list of recipe names.
local function NameFor(id)
    return RosterIds()[id] or BookIds()[id]
end

-- Does a relay id stand for one of this file's lines? (Crew.lua's cards use the rest.)
function Companion.Knows(id)
    return NameFor(id) ~= nil
end

-- The lines this client could pass on, for Relay.lua:
-- { { id =, rev =, hash =, text =, name = }, ... }
function Companion.Docs()
    MergeApp()
    local list = {}
    local store = Store(false)
    if not store then return list end
    local function Add(id, doc)
        if doc and Usable(doc) and type(doc.rev) == "number" and type(doc.hash) == "string" then
            list[#list + 1] = { id = id, rev = doc.rev, hash = doc.hash, text = doc.text, name = doc.name }
        end
    end
    for id, name in pairs(RosterIds()) do Add(id, store[Key(name)]) end
    for key, doc in pairs(store) do
        if type(key) == "string" and key:match("^#%d+$") then
            local id = Companion.Id(key)
            if BookIds()[id] == key and not RosterIds()[id] then Add(id, doc) end
        end
    end
    return list
end

function Companion.Doc(id)
    local name = NameFor(id)
    local store = name and Store(false)
    local doc = store and store[Key(name)]
    if not doc or not Usable(doc) then return nil end
    return { id = id, rev = doc.rev, hash = doc.hash, text = doc.text, name = doc.name }
end

-- Would the line a guildmate offers (by id, revision and hash) be news here? Never for
-- someone off the roster or on the private line, nor one dated in the future.
function Companion.Wants(id, rev, hash)
    MergeApp()
    if rev > time() + CLOCK_SLACK then return false end -- dated ahead of this computer's clock
    local name = NameFor(id)
    if not name then return false end
    local store = Store(false)
    local doc = store and store[Key(name)]
    if type(doc) ~= "table" or not Parsed(doc) then return true end
    if doc.hash == hash then return false end
    return rev > (doc.rev or 0) or (rev == doc.rev and hash > doc.hash)
end

-- A line a guildmate sent, whole. Relay.lua has already checked the sender's rank;
-- the text is checked here like anything else from outside. true when it was kept.
function Companion.Accept(text, rev, hash, from)
    MergeApp()
    if type(text) ~= "string" or #text > MAX_TEXT or text:find("[|%c]") then return false end
    if type(rev) ~= "number" or rev < 1 or rev > time() + CLOCK_SLACK then return false end
    if type(hash) ~= "string" or HashOf(text) ~= hash then return false end
    local name, m = Decode(text, rev)
    if not name or not Check(name, m) then return false end
    if not Companion.Wants(Companion.Id(name), rev, hash) then return false end
    local store = Store(true)
    if not store then return false end
    local key = Key(name)
    if store[key] == nil then
        local count = 0
        for _ in pairs(store) do count = count + 1 end
        if count >= MAX_DOCS then return false end
    end
    store[key] = { name = name, rev = rev, hash = hash, text = text, from = from, got = time() }
    Changed()
    return true
end

-- { problem =, guilds =, app =, generated =, total =, sheets =, hidden =,
--   held =, mine =, sharedBy = { [name] = count }, recipes =, books = }
-- The first seven describe the app's own table: problem is nil when it is in use, else
-- "none" (no data folder loaded), "format" (written by a newer app), "broken",
-- "noguild" or "otherguild". held counts every member's sheet in the store for this guild,
-- books the lists of recipe names; recipes is how many recipes the app named.
function Companion.Status()
    MergeApp()
    local app = merged or { problem = "none", total = 0, sheets = 0, hidden = 0 }
    local status = {
        problem = app.problem, app = app.app, generated = app.generated,
        total = app.total, sheets = app.sheets, hidden = app.hidden, guilds = {},
        held = 0, mine = 0, sharedBy = {}, recipes = app.recipes or 0, books = 0,
    }
    local data = app.data
    if type(data) == "table" and type(data.guilds) == "table" then
        for name in pairs(data.guilds) do
            if type(name) == "string" then status.guilds[#status.guilds + 1] = name:gsub("[|%c]", ""):sub(1, 60) end
        end
        table.sort(status.guilds)
        if app.problem == "format" then status.format = tostring(data.format):sub(1, 10) end
    end
    for key, doc in pairs(Store(false) or {}) do
        if type(key) == "string" and key:sub(1, 1) == "#" then
            status.books = status.books + 1 -- a list of recipe names, not a member
        elseif type(doc) == "table" then
            status.held = status.held + 1
            if type(doc.from) == "string" then
                status.sharedBy[doc.from] = (status.sharedBy[doc.from] or 0) + 1
            else
                status.mine = status.mine + 1
            end
        end
    end
    return status
end

-- /gt companion: what the app wrote, what is held, and who shares with whom.
function Companion.Print()
    local s = Companion.Status()
    if s.problem == "none" and s.held == 0 then
        ns.Print("no companion data is loaded, and no guildmate has shared any. The Guild Tales Companion app writes it (an addon folder called GuildTales_Data, or FishTales_Data from an older app); after its first sync, type /reload. Check that \"Guild Tales Data\" (or \"Fish Tales Data\") is ticked in the game's addon list.")
    elseif s.problem == "none" then
        ns.Print("no companion app data on this computer.")
    elseif s.problem == "format" then
        ns.Print("the companion data is in a format this version of Guild Tales doesn't know (" .. (s.format or "?") .. "). Update Guild Tales.")
    elseif s.problem == "broken" then
        ns.Print("the companion data can't be read. Sync again from the companion app, then /reload.")
    elseif s.problem == "noguild" then
        ns.Print("the companion data is loaded, but this character isn't in a guild.")
    elseif s.problem == "otherguild" then
        ns.Print("the companion data is for " .. (#s.guilds > 0 and table.concat(s.guilds, ", ") or "no guild")
            .. ", not " .. tostring(ns.GuildName()) .. ". Set this guild in the companion app, sync, then /reload.")
    else
        local when = s.generated and (date("%A %d %B %H:%M", s.generated) .. " (" .. ns.Feed.Ago(s.generated) .. ")") or "an unknown time"
        ns.Print("companion data from " .. when .. (s.app and (", app " .. s.app) or "") .. ": "
            .. s.total .. (s.total == 1 and " member, " or " members, ") .. s.sheets .. " with gear and professions, "
            .. s.hidden .. " that Blizzard's site won't show.")
    end
    if s.held > 0 then
        local parts, names = {}, {}
        if s.mine > 0 then parts[#parts + 1] = s.mine .. " from your own app" end
        for name in pairs(s.sharedBy) do names[#names + 1] = name end
        table.sort(names)
        for _, name in ipairs(names) do
            parts[#parts + 1] = s.sharedBy[name] .. " shared by " .. name:gsub("[|%c]", "")
        end
        ns.Print("holding " .. s.held .. (s.held == 1 and " sheet: " or " sheets: ") .. table.concat(parts, ", ") .. ".")
        local private = 0
        for _, member in ipairs(ns.Members.List()) do
            if ns.Members.InfoPrivate(member.name) then private = private + 1 end
        end
        if private > 0 then ns.Print(private .. " left out by the guild info's GT private line.") end
    end
    if ns.GuildName() then ns.Relay.Print(s) end
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------

function Companion.Start()
    MergeApp()
    ns.Members.OnChange(function() rosterIds = nil end)
    -- Someone left the guild: their sheet goes.
    ns.Members.OnRoster(function(changes)
        local store = Store(false)
        if not store then return end
        local dropped = false
        for _, change in ipairs(changes) do
            if change.kind == "leave" and store[Key(change.name)] ~= nil then
                store[Key(change.name)] = nil
                dropped = true
            end
        end
        if dropped then Changed() end
    end)
end
