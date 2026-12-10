-- The crafting directory: who has which profession, how far along they are, and who
-- knows which recipe.
--
-- It is worked out from the member records, so it covers the whole guild:
--   professions and skill   a member's own crew card (Crew.lua) or their sheet from
--                           Blizzard's site (Companion.lua), whichever says more
--   known recipes           both: what the member's own addon read from the game
--                           (Recipes.lua, on their card) and what their sheet lists
-- The two number recipes differently. A card has the game's spell numbers, which this
-- client can name; a sheet has the web API's own ids, with the names sent alongside.
-- So a recipe here is a name within a profession, and a member who is on both lists
-- for it is counted once.
-- Nothing here is saved or sent. CraftUI.lua shows it, and Tooltips.lua asks it who
-- can make the item under the mouse.
local ADDON, ns = ...

local Crafts = {}
ns.Crafts = Crafts

local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
-- The secondary skills, which the page lists apart: by the game's number for them
-- (the site's too), or by name where a card gave none.
local SECONDARY = { [185] = true, [129] = true, [356] = true }
local SECONDARY_NAMES = { cooking = true, ["first aid"] = true, fishing = true }

local built -- { list = { profession, ... }, byKey = {}, byName = {}, byItem = {}, recipeCount =, crafterCount = }

-- What the game calls a recipe, the item it makes and what it takes, by its spell
-- number. The game's own tables don't change during a session, so each is asked once.
-- false: no answer.
local gameNames, gameItems, gameDetails = {}, {}, {}

local function GameName(id)
    local cached = gameNames[id]
    if cached ~= nil then return cached or nil end
    local name
    local get = C_Spell and C_Spell.GetSpellName
    if get then
        local ok, found = pcall(get, id)
        if ok and not ns.IsSecret(found) and type(found) == "string" and found ~= "" then name = found end
    end
    if not name and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
        local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, id)
        if ok and not ns.IsSecret(info) and type(info) == "table" and not ns.IsSecret(info.name)
            and type(info.name) == "string" and info.name ~= "" then
            name = info.name
        end
    end
    gameNames[id] = name or false
    return name
end

local function GameItem(id)
    local cached = gameItems[id]
    if cached ~= nil then return cached or nil end
    local item
    local get = C_TradeSkillUI and C_TradeSkillUI.GetRecipeOutputItemData
    if get then
        local ok, made = pcall(get, id)
        if ok and not ns.IsSecret(made) and type(made) == "table" and not ns.IsSecret(made.itemID)
            and type(made.itemID) == "number" and made.itemID > 0 then
            item = made.itemID
        end
    end
    gameItems[id] = item or false
    return item
end

local function Number(value)
    if ns.IsSecret(value) or type(value) ~= "number" then return nil end
    return value
end

-- What a recipe takes and gives, from the game's schematic of it, which any client can
-- read for any recipe:
--   { reagents = { { item =, count = }, ... }, min =, max = }   (how many it makes)
-- or nil when the game has nothing to say. Optional reagents are left out.
local function GameDetails(id)
    local cached = gameDetails[id]
    if cached ~= nil then return cached or nil end
    local details
    local get = C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic
    if get then
        local ok, schematic = pcall(get, id, false)
        if ok and not ns.IsSecret(schematic) and type(schematic) == "table" then
            details = { reagents = {}, min = Number(schematic.quantityMin), max = Number(schematic.quantityMax) }
            local slots = schematic.reagentSlotSchematics
            if not ns.IsSecret(slots) and type(slots) == "table" then
                for _, slot in ipairs(slots) do
                    if type(slot) == "table" and slot.required ~= false and type(slot.reagents) == "table" then
                        local first = slot.reagents[1]
                        local item = type(first) == "table" and Number(first.itemID)
                        local count = Number(slot.quantityRequired)
                        if item and item > 0 and count and count > 0 then
                            details.reagents[#details.reagents + 1] = { item = item, count = count }
                        end
                    end
                end
            end
        end
    end
    gameDetails[id] = details or false
    return details
end

-- The recipes of this character's own professions, learned or not, by name: { [lower
-- name] = spell number }. Recipes.lua keeps their numbers when a profession's window
-- opens. A recipe known only from Blizzard's site has no number the game knows, so a
-- name found here is how it gets one.
local function MySpells()
    local spells = {}
    local saved = ns.char and ns.char.recipes
    if type(saved) ~= "table" then return spells end
    for _, entry in pairs(saved) do
        local list = type(entry) == "table" and (type(entry.all) == "table" and entry.all or entry.ids)
        if type(list) == "table" then
            for _, id in ipairs(list) do
                local name = type(id) == "number" and GameName(id)
                if name then spells[name:lower()] = spells[name:lower()] or id end
            end
        end
    end
    return spells
end

-- Professions are matched by name: a crew card has no id for them.
local function Key(name)
    return name:lower()
end

local function BySkill(a, b)
    if a.skill ~= b.skill then return a.skill > b.skill end
    if a.max ~= b.max then return a.max > b.max end
    return a.name < b.name
end

local function ByOnlineThenSkill(a, b)
    if a.member.online ~= b.member.online then return a.member.online end
    return BySkill(a, b)
end

local function ByName(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.prof.name < b.prof.name
end

local function Build()
    local data = { list = {}, byKey = {}, byName = {}, byItem = {}, recipes = {}, recipeCount = 0, crafterCount = 0 }

    local function Profession(name, icon, id)
        local key = Key(name)
        local prof = data.byKey[key]
        if not prof then
            prof = { key = key, name = name, entries = {}, byMember = {}, recipes = {}, byRecipe = {}, recipeCount = 0 }
            data.byKey[key] = prof
            data.list[#data.list + 1] = prof
        end
        if icon and (not prof.icon or type(prof.icon) == "number") then prof.icon = icon end -- a file path if there is one
        prof.id = prof.id or id
        return prof
    end

    -- One member's line in a profession; the higher skill wins when two sources differ.
    local function Entry(prof, member, skill, max)
        local entry = prof.byMember[member.key]
        if not entry then
            entry = { member = member, name = member.name, skill = 0, max = 0 }
            prof.byMember[member.key] = entry
            prof.entries[#prof.entries + 1] = entry
        end
        if skill and (skill > entry.skill or (skill == entry.skill and (max or 0) > entry.max)) then
            entry.skill, entry.max = skill, max or 0
        end
        return entry
    end

    -- Lists a member under a recipe of a profession, once however many sources say so.
    local function Knows(prof, entry, name, spell, item)
        local lower = name:lower()
        local recipe = prof.byRecipe[lower]
        if not recipe then
            recipe = { name = name, lower = lower, prof = prof, crafters = {}, has = {} }
            prof.byRecipe[lower] = recipe
            prof.recipes[#prof.recipes + 1] = recipe
            prof.recipeCount = prof.recipeCount + 1
            data.recipes[#data.recipes + 1] = recipe
            data.recipeCount = data.recipeCount + 1
        end
        recipe.spell = recipe.spell or spell
        recipe.item = recipe.item or item
        if not recipe.has[entry] then
            recipe.has[entry] = true
            recipe.crafters[#recipe.crafters + 1] = entry
            entry.recipes = (entry.recipes or 0) + 1
        end
    end

    for _, member in ipairs(ns.Members.List()) do
        local has = false
        local function AddProfs(profs)
            if type(profs) ~= "table" then return end
            for _, p in ipairs(profs) do
                if type(p) == "table" and type(p.name) == "string" and p.name ~= "" then
                    Entry(Profession(p.name, p.icon, p.id), member, tonumber(p.skill) or 0, tonumber(p.max) or 0)
                    has = true
                end
            end
        end
        AddProfs(member.card and member.card.profs)

        -- From Blizzard's site.
        local sheet = ns.Companion.Get(member.name)
        if sheet then
            if sheet ~= member.card then AddProfs(sheet.profs) end
            for profId, ids in pairs(sheet.recipes or {}) do
                -- Which profession the list belongs to: the sheet's own line for that id.
                local name
                for _, p in ipairs(sheet.profs or {}) do
                    if p.id == profId then name = p.name end
                end
                name = name or ns.Companion.ProfessionName(profId) or ("Profession " .. profId)
                local prof = Profession(name, ns.Companion.ProfessionIcon(profId), profId)
                local entry = Entry(prof, member)
                entry.recipes = entry.recipes or 0
                has = true
                for _, id in ipairs(ids) do
                    Knows(prof, entry, ns.Companion.RecipeName(id) or ("Recipe " .. id))
                end
            end
        end

        -- From the member's own addon.
        local card = ns.Crew.Get(member.name)
        if type(card) == "table" and type(card.recipes) == "table" and not (ns.Mod and ns.Mod.IsBlocked(member.name)) then
            for line, known in pairs(card.recipes) do
                if type(line) == "number" and type(known) == "table" and type(known.ids) == "table" then
                    local name = ns.Companion.ProfessionName(line) or (type(known.name) == "string" and known.name ~= "" and known.name)
                        or ("Profession " .. line)
                    local prof = Profession(name, ns.Companion.ProfessionIcon(line), line)
                    local entry = Entry(prof, member)
                    entry.recipes = entry.recipes or 0
                    has = true
                    for _, id in ipairs(known.ids) do
                        if type(id) == "number" then
                            Knows(prof, entry, GameName(id) or ("Recipe #" .. id), id, GameItem(id))
                        end
                    end
                end
            end
        end
        if has then data.crafterCount = data.crafterCount + 1 end
    end

    -- The main professions by name, then the secondary skills by name.
    for _, prof in ipairs(data.list) do
        prof.secondary = (SECONDARY[prof.id] or SECONDARY_NAMES[prof.key]) == true
    end
    table.sort(data.list, function(a, b)
        if a.secondary ~= b.secondary then return b.secondary end
        return a.name < b.name
    end)
    for _, prof in ipairs(data.list) do
        prof.icon = prof.icon or QUESTION
        table.sort(prof.entries, BySkill)
        table.sort(prof.recipes, ByName)
    end
    local mySpells = MySpells()
    for _, recipe in ipairs(data.recipes) do
        recipe.has = nil
        if not recipe.spell and mySpells[recipe.lower] then
            -- Only on the site, but in one of my own professions: the game knows it by name.
            recipe.spell = mySpells[recipe.lower]
            recipe.item = recipe.item or GameItem(recipe.spell)
        end
        table.sort(recipe.crafters, ByOnlineThenSkill)
        local same = data.byName[recipe.lower]
        if not same then
            same = {}
            data.byName[recipe.lower] = same
        end
        same[#same + 1] = recipe
        if recipe.item then
            local makers = data.byItem[recipe.item]
            if not makers then
                makers = {}
                data.byItem[recipe.item] = makers
            end
            makers[#makers + 1] = recipe
        end
    end
    return data
end

local function Data()
    if not built then built = Build() end
    return built
end

-- The crafters of several recipes together, each member once: online first, then by
-- skill. nil for none.
local function Everyone(recipes)
    if not recipes then return nil end
    if #recipes == 1 then return recipes[1].crafters end
    local list, listed = {}, {}
    for _, recipe in ipairs(recipes) do
        for _, entry in ipairs(recipe.crafters) do
            if not listed[entry.member.key] then
                listed[entry.member.key] = true
                list[#list + 1] = entry
            end
        end
    end
    table.sort(list, ByOnlineThenSkill)
    return list
end

---------------------------------------------------------------------------
-- Questions the page asks
---------------------------------------------------------------------------

-- Every profession someone in the guild has, the main ones by name and then the
-- secondary skills (Cooking, First Aid, Fishing) by name:
--   { key =, name =, icon =, id =, recipeCount =, secondary = true or false,
--     entries = { { member =, name =, skill =, max =, recipes = } ... highest skill first },
--     recipes = { recipe, ... by name } }
-- member is the record from Members.lua; recipes is how many of the profession's
-- recipes they know, nil when that isn't known.
function Crafts.Professions()
    return Data().list
end

-- Whether one of a card's professions ({ name =, id = }) is a secondary skill.
function Crafts.IsSecondary(prof)
    return SECONDARY[prof.id] == true or (type(prof.name) == "string" and SECONDARY_NAMES[Key(prof.name)] == true)
end

function Crafts.Profession(key)
    return key and Data().byKey[key] or nil
end

-- Where a member stands in a profession: their place (members level on skill share
-- one) and how many members have it. nil when they don't, or nobody does.
function Crafts.Place(key, memberKey)
    local prof = key and Data().byKey[key]
    if not prof then return nil end
    local place, lastSkill
    for i, entry in ipairs(prof.entries) do
        if entry.skill ~= lastSkill then place, lastSkill = i, entry.skill end
        if entry.member.key == memberKey then return place, #prof.entries, i end
    end
    return nil
end

-- Recipes, by name: every one the guild knows, or one profession's. `needle` (lower
-- case) keeps those whose name contains it, or that a member whose name contains it
-- knows, so typing a guildmate's name lists what they can make.
--   { name =, prof = profession, crafters = { entry, ... online first, then by skill },
--     spell = the game's number for it, item = the item it makes (both only when a
--     member's own addon reported it, or the recipe is in one of my own professions) }
function Crafts.Recipes(key, needle)
    local data = Data()
    local from
    if key then
        local prof = data.byKey[key]
        from = prof and prof.recipes or {}
    else
        from = {}
        for i, recipe in ipairs(data.recipes) do from[i] = recipe end
        table.sort(from, ByName)
    end
    if not needle or needle == "" then return from end
    local list = {}
    for _, recipe in ipairs(from) do
        local keep = recipe.lower:find(needle, 1, true) ~= nil
        if not keep then
            for _, entry in ipairs(recipe.crafters) do
                if entry.member.key:find(needle, 1, true) then
                    keep = true
                    break
                end
            end
        end
        if keep then list[#list + 1] = recipe end
    end
    return list
end

-- What a recipe from Crafts.Recipes makes and takes:
--   { item = the item it makes, or nil (an enchant makes none),
--     min =, max = how many one craft makes,
--     reagents = { { item =, count = }, ... } (empty when the game didn't say),
--     text = the recipe's own description, for one that makes no item }
-- or nil for a recipe the game can't be asked about: one known only from Blizzard's
-- site, in a profession this character doesn't have.
function Crafts.Details(recipe)
    if type(recipe) ~= "table" or type(recipe.spell) ~= "number" then return nil end
    local game = GameDetails(recipe.spell)
    local details = { item = recipe.item, reagents = game and game.reagents or {}, min = game and game.min, max = game and game.max }
    if not details.item then
        local get = C_Spell and C_Spell.GetSpellDescription
        if get then
            local ok, text = pcall(get, recipe.spell)
            if ok and not ns.IsSecret(text) and type(text) == "string" and text ~= "" then details.text = text end
        end
    end
    return details
end

-- Who knows a recipe called `name` (capitals don't matter): its crafters, online first,
-- then by skill, or nil when the guild knows no recipe of that name. A recipe is named
-- after what it makes, which ties it to an item when nothing better does.
function Crafts.WhoKnows(name)
    return Everyone(Data().byName[name:lower()])
end

-- Who can make the item with this number, the same way, or nil. Only recipes that a
-- member's own addon reported are known by the item they make.
function Crafts.WhoMakes(itemId)
    return Everyone(Data().byItem[itemId])
end

-- How many professions, members with at least one, and recipes are known.
function Crafts.Counts()
    local data = Data()
    return #data.list, data.crafterCount, data.recipeCount
end

ns.Members.OnChange(function() built = nil end)
