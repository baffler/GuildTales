-- The crafting directory: who has which profession, how far along they are, and who
-- knows which recipe.
--
-- It is worked out from the member records, so it covers the whole guild:
--   professions and skill   a member's own crew card (Crew.lua) or their sheet from
--                           Blizzard's site (Companion.lua), whichever says more
--   known recipes           the sheet only: the game has no way to read another
--                           character's recipes, and the sheet lists them by the web
--                           API's own recipe ids, with their names sent alongside
-- Nothing here is saved or sent. CraftUI.lua shows it, and Tooltips.lua asks it who
-- can make the item under the mouse.
local ADDON, ns = ...

local Crafts = {}
ns.Crafts = Crafts

local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local built -- { list = { profession, ... }, byKey = {}, recipes = { [id] = recipe }, recipeCount =, crafterCount = }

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

local function Build()
    local data = { list = {}, byKey = {}, recipes = {}, byName = {}, recipeCount = 0, crafterCount = 0 }

    local function Profession(name, icon, id)
        local key = Key(name)
        local prof = data.byKey[key]
        if not prof then
            prof = { key = key, name = name, entries = {}, byMember = {}, recipes = {}, recipeCount = 0 }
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
                entry.recipes = #ids
                has = true
                for _, id in ipairs(ids) do
                    local recipe = data.recipes[id]
                    if not recipe then
                        recipe = { id = id, name = ns.Companion.RecipeName(id) or ("Recipe " .. id), prof = prof, crafters = {} }
                        data.recipes[id] = recipe
                        data.recipeCount = data.recipeCount + 1
                        prof.recipes[#prof.recipes + 1] = recipe
                        prof.recipeCount = prof.recipeCount + 1
                    end
                    recipe.crafters[#recipe.crafters + 1] = entry
                end
            end
        end
        if has then data.crafterCount = data.crafterCount + 1 end
    end

    table.sort(data.list, function(a, b) return a.name < b.name end)
    for _, prof in ipairs(data.list) do
        prof.icon = prof.icon or QUESTION
        table.sort(prof.entries, BySkill)
        table.sort(prof.recipes, function(a, b)
            if a.name ~= b.name then return a.name < b.name end
            return a.id < b.id
        end)
    end
    for _, recipe in pairs(data.recipes) do
        recipe.lower = recipe.name:lower()
        table.sort(recipe.crafters, ByOnlineThenSkill)
        local same = data.byName[recipe.lower]
        if not same then
            same = {}
            data.byName[recipe.lower] = same
        end
        same[#same + 1] = recipe
    end
    return data
end

local function Data()
    if not built then built = Build() end
    return built
end

---------------------------------------------------------------------------
-- Questions the page asks
---------------------------------------------------------------------------

-- Every profession someone in the guild has, by name:
--   { key =, name =, icon =, id =, recipeCount =,
--     entries = { { member =, name =, skill =, max =, recipes = } ... highest skill first },
--     recipes = { recipe, ... by name } }
-- member is the record from Members.lua; recipes is how many of the profession's
-- recipes they know, nil when that isn't known.
function Crafts.Professions()
    return Data().list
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
--   { id =, name =, prof = profession, crafters = { entry, ... online first, then by skill } }
function Crafts.Recipes(key, needle)
    local data = Data()
    local from
    if key then
        local prof = data.byKey[key]
        from = prof and prof.recipes or {}
    else
        from = {}
        for _, prof in ipairs(data.list) do
            for _, recipe in ipairs(prof.recipes) do from[#from + 1] = recipe end
        end
        table.sort(from, function(a, b)
            if a.name ~= b.name then return a.name < b.name end
            return a.id < b.id
        end)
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

-- Who knows a recipe called `name` (capitals don't matter): its crafters, online first,
-- then by skill, or nil when the guild knows no recipe of that name. The sheets list
-- recipes by the web API's ids, which the game doesn't use, so the name is the only
-- way to tie one to an item in the game: a recipe is named after what it makes.
function Crafts.WhoKnows(name)
    local same = Data().byName[name:lower()]
    if not same then return nil end
    if #same == 1 then return same[1].crafters end
    -- The same name in two professions, or under two ids: everyone, each member once.
    local list, listed = {}, {}
    for _, recipe in ipairs(same) do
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

-- How many professions, members with at least one, and recipes are known.
function Crafts.Counts()
    local data = Data()
    return #data.list, data.crafterCount, data.recipeCount
end

ns.Members.OnChange(function() built = nil end)
