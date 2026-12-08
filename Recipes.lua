-- This character's own recipes: read from the game, kept between sessions, and sent
-- to the guild with the crew card. Crafts.lua puts everyone's together.
--
-- What the game allows (found with /gt probe recipes on client 1.60.1):
--   * The list of a profession's recipes exists only while that profession's window is
--     open, or has been open this session; at login there is none. So a profession is
--     read when its window opens, and what was read is saved.
--   * The spellbook says whether a recipe is known (IsPlayerSpell) without the window,
--     so at login the saved lists are checked against it: that catches a recipe
--     learned or a profession dropped while the addon wasn't looking.
--   * NEW_RECIPE_LEARNED names a recipe the moment it is learned.
-- A recipe is the game's spell number. Any client can name one, whatever its own
-- professions, so only numbers are sent.
--
--   ns.char.recipes[line] = { name = "Engineering", ids = { known, in order },
--                             all = { every recipe the profession lists }, at = time }
-- `line` is the profession's number (202 for Engineering), the same one Blizzard's
-- site uses.
--
-- On the wire (kind B), one profession per message, more when it doesn't fit:
--   1  B  id  flag  line  name  steps
-- flag 2 starts the whole set (the receiver forgets what it held for this member),
-- 0 starts a profession, 1 carries on with one. steps are the recipe numbers in order,
-- each as its distance from the one before in base 36, joined by commas.
local ADDON, ns = ...

local Recipes = {}
ns.Recipes = Recipes

local MAX_LINES = 12        -- professions kept for one member
local MAX_PER_LINE = 800    -- recipes kept for one profession
local MAX_ID = 99999999
local READ_DELAY = 0.5      -- after the window's events settle
local CHECK_DELAY = 12      -- after login, before the spellbook is asked
-- Professions with nothing to make: no need to ask for their window to be opened.
local GATHERING = { [182] = true, [393] = true, [356] = true }

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"

local readToken
local hinted = false

---------------------------------------------------------------------------
-- Numbers as text
---------------------------------------------------------------------------

local function Base36(n)
    if n == 0 then return "0" end
    local out = ""
    while n > 0 do
        local digit = n % 36
        out = DIGITS:sub(digit + 1, digit + 1) .. out
        n = math.floor(n / 36)
    end
    return out
end

-- "2x,4,1a" -> { 105, 109, 155 }, or nil if it isn't that. `from` carries on after
-- the last number of the message before.
local function Decode(steps, from)
    local ids, last = {}, from or 0
    if steps == "" then return ids end
    for step in (steps .. ","):gmatch("([^,]*),") do
        if not step:match("^[0-9a-z]+$") or #step > 6 then return nil end
        local jump = tonumber(step, 36)
        if not jump or jump < 1 then return nil end
        last = last + jump
        if last > MAX_ID then return nil end
        ids[#ids + 1] = last
    end
    return ids
end

---------------------------------------------------------------------------
-- Asking the game
---------------------------------------------------------------------------

-- Calls a game function that may not be there, and drops an answer the game hides.
local function Ask(path, ...)
    local fn = ns.Resolve(path)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if not ok or ns.IsSecret(a) or ns.IsSecret(b) or ns.IsSecret(c) then return nil end
    return a, b, c
end

-- Does the spellbook hold this recipe? nil when this client can't say.
local function SpellKnown(id)
    if type(ns.Resolve("IsPlayerSpell")) == "function" then return Ask("IsPlayerSpell", id) == true end
    if type(ns.Resolve("C_SpellBook.IsSpellKnown")) == "function" then return Ask("C_SpellBook.IsSpellKnown", id) == true end
    return nil
end

-- The profession a recipe belongs to: its number and name.
local function LineOf(id)
    local line, name, parent = Ask("C_TradeSkillUI.GetTradeSkillLineForRecipe", id)
    if type(line) ~= "number" then return nil end
    if type(parent) == "number" and parent > 0 then line = parent end
    return line, type(name) == "string" and name or nil
end

-- { [line] = name } for this character's professions, or nil when the game won't say.
local function MyLines()
    if not (GetProfessions and GetProfessionInfo) then return nil end
    local lines, any = {}, false
    local slots = { GetProfessions() }
    for slot = 1, 6 do
        if slots[slot] then
            local ok, name, _, _, _, _, _, line = pcall(GetProfessionInfo, slots[slot])
            if ok and not ns.IsSecret(line) and type(line) == "number" and not ns.IsSecret(name) then
                lines[line] = type(name) == "string" and name or true
                any = true
            end
        end
    end
    return any and lines or nil
end

---------------------------------------------------------------------------
-- What is saved
---------------------------------------------------------------------------

local function Saved(create)
    if not ns.char then return nil end
    if type(ns.char.recipes) ~= "table" then
        if not create then return nil end
        ns.char.recipes = {}
    end
    return ns.char.recipes
end

local function Same(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do
        if a[i] ~= b[i] then return false end
    end
    return true
end

-- This character's recipes, for its crew card: { [line] = { name =, ids = { ... } } },
-- or nil when none has been read yet.
function Recipes.Mine()
    local saved = Saved(false)
    if not saved then return nil end
    local mine = {}
    for line, entry in pairs(saved) do
        if type(line) == "number" and type(entry) == "table" and type(entry.ids) == "table" then
            local ids = {}
            for i = 1, math.min(#entry.ids, MAX_PER_LINE) do ids[i] = entry.ids[i] end
            mine[line] = { name = type(entry.name) == "string" and entry.name or nil, ids = ids }
        end
    end
    return mine
end

-- Files one profession's recipes. true when that changed what is known.
local function Keep(line, name, known, all)
    local saved = Saved(true)
    if not saved then return false end
    table.sort(known)
    table.sort(all)
    local entry = saved[line]
    local changed = type(entry) ~= "table" or type(entry.ids) ~= "table" or not Same(entry.ids, known)
    saved[line] = { name = name or (type(entry) == "table" and entry.name) or nil, ids = known, all = all, at = time() }
    return changed
end

---------------------------------------------------------------------------
-- Reading
---------------------------------------------------------------------------

-- Reads the profession whose window is open. Someone else's recipes can be on show
-- there too (a link in chat), so a recipe counts only if the spellbook agrees.
local function ReadOpen()
    if Ask("C_TradeSkillUI.IsTradeSkillReady") ~= true then return end
    if Ask("C_TradeSkillUI.IsTradeSkillLinked") == true or Ask("C_TradeSkillUI.IsTradeSkillGuild") == true then return end
    local ids = Ask("C_TradeSkillUI.GetAllRecipeIDs")
    if type(ids) ~= "table" or #ids == 0 then return end
    local saved = Saved(true)
    if not saved then return end
    local mine = MyLines()
    local found = {} -- [line] = { name =, known = {}, all = {} }
    for i = 1, #ids do
        local id = ids[i]
        if not ns.IsSecret(id) and type(id) == "number" and id >= 1 and id <= MAX_ID and id == math.floor(id) then
            local info = Ask("C_TradeSkillUI.GetRecipeInfo", id)
            local line, name = LineOf(id)
            if type(info) == "table" and line and (not mine or mine[line]) then
                local group = found[line]
                if not group then
                    -- The character's own name for the profession, where the game gives one.
                    group = { name = (mine and type(mine[line]) == "string" and mine[line]) or name, known = {}, all = {} }
                    found[line] = group
                end
                group.all[#group.all + 1] = id
                local learned = not ns.IsSecret(info.learned) and info.learned == true
                if learned and SpellKnown(id) ~= false then group.known[#group.known + 1] = id end
            end
        end
    end
    local changed = false
    for line, group in pairs(found) do
        local first = type(saved[line]) ~= "table"
        if Keep(line, group.name, group.known, group.all) then
            changed = true
            if first and #group.known > 0 then
                ns.Print((group.name or "Profession") .. ": " .. #group.known .. (#group.known == 1 and " recipe" or " recipes")
                    .. " noted. The guild's Crafting page will list you for them.")
            end
        end
    end
    if changed then ns.Crew.ShareSoon(false) end
end

local function ReadSoon()
    local token = {}
    readToken = token
    ns.After(READ_DELAY, function()
        if readToken == token then ReadOpen() end
    end)
end

-- A recipe just learned.
local function OnLearned(id)
    if ns.IsSecret(id) or type(id) ~= "number" or id < 1 or id > MAX_ID then return end
    local line, name = LineOf(id)
    local saved = Saved(true)
    if not line or not saved then return end
    local entry = saved[line]
    if type(entry) ~= "table" or type(entry.ids) ~= "table" then
        -- A profession whose window hasn't been opened yet: this one recipe is a start.
        entry = { name = name, ids = {}, all = {}, at = time() }
        saved[line] = entry
    end
    if type(entry.all) ~= "table" then entry.all = {} end
    local function Add(list)
        for i = 1, #list do
            if list[i] == id then return false end
        end
        list[#list + 1] = id
        table.sort(list)
        return true
    end
    Add(entry.all)
    if Add(entry.ids) then
        entry.at = time()
        ns.Crew.ShareSoon(false)
    end
end

-- Without a window: the saved lists against the spellbook and the character's
-- professions. Returns true when something changed.
function Recipes.Check()
    local saved = Saved(false)
    if not saved then return false end
    local changed = false
    -- A profession the character no longer has.
    local mine = MyLines()
    if mine then
        for line in pairs(saved) do
            if not mine[line] then
                saved[line] = nil
                changed = true
            end
        end
    end
    -- The spellbook only counts once it has confirmed something that was known: on a
    -- client where it can't see recipes, it would otherwise empty every list.
    local works = false
    for _, entry in pairs(saved) do
        if type(entry) == "table" and type(entry.ids) == "table" then
            for i = 1, #entry.ids do
                if SpellKnown(entry.ids[i]) == true then
                    works = true
                    break
                end
            end
        end
        if works then break end
    end
    if works then
        for _, entry in pairs(saved) do
            if type(entry) == "table" and type(entry.ids) == "table" then
                local from = type(entry.all) == "table" and #entry.all > 0 and entry.all or entry.ids
                local known = {}
                for i = 1, #from do
                    if SpellKnown(from[i]) == true then known[#known + 1] = from[i] end
                end
                table.sort(known)
                if not Same(known, entry.ids) then
                    entry.ids, entry.at = known, time()
                    changed = true
                end
            end
        end
    end
    return changed
end

-- Says once, ever, that crafting professions are read when their window opens.
local function Hint()
    if hinted or not ns.char or ns.char.recipeHint then return end
    hinted = true
    local mine = MyLines()
    if not mine then return end
    local saved = Saved(false) or {}
    local unread = {}
    for line, name in pairs(mine) do
        if not GATHERING[line] and type(saved[line]) ~= "table" and type(name) == "string" then unread[#unread + 1] = name end
    end
    if #unread == 0 then return end
    table.sort(unread)
    ns.char.recipeHint = true
    ns.Print("open your " .. table.concat(unread, ", ") .. (#unread == 1 and " window" or " windows")
        .. " once, and the guild's Crafting page will list what you can make. /gt recipes shows what has been noted.")
end

---------------------------------------------------------------------------
-- Sending and receiving
---------------------------------------------------------------------------

-- Queues this character's recipes behind its card. Nothing goes out for a character
-- whose professions were never read. Crew.lua passes `send` to write down what goes.
function Recipes.Broadcast(send)
    local saved = Saved(false)
    if not saved then return end
    local Comms = ns.Comms
    send = send or function(text) Comms.Queue(text) end
    local lines = {}
    for line, entry in pairs(saved) do
        if type(line) == "number" and type(entry) == "table" and type(entry.ids) == "table" then lines[#lines + 1] = line end
    end
    table.sort(lines)
    local first = true
    local function Send(flag, line, name, steps)
        send(Comms.Pack(Comms.PROTOCOL, "B", Comms.NewMessageId(), first and 2 or flag, line, name, table.concat(steps, ",")))
        first = false
    end
    for i = 1, math.min(#lines, MAX_LINES) do
        local line, entry = lines[i], saved[lines[i]]
        local name = Comms.Clean(type(entry.name) == "string" and entry.name or "", 30):gsub("[%^~]", "")
        local room = Comms.MAX_BYTES - 60 - #name
        local steps, size, last, flag = {}, 0, 0, 0
        for n = 1, math.min(#entry.ids, MAX_PER_LINE) do
            local id = entry.ids[n]
            if type(id) == "number" and id > last and id <= MAX_ID then
                local step = Base36(id - last)
                if size + #step + 1 > room then
                    Send(flag, line, name, steps)
                    steps, size, flag = {}, 0, 1
                end
                steps[#steps + 1] = step
                size = size + #step + 1
                last = id
            end
        end
        Send(flag, line, name, steps) -- also when it is empty: the profession is known, with nothing learned
    end
    if first then Send(0, 0, "", {}) end -- every profession gone: guildmates forget what they held
end

local function OnRecipes(f, sender)
    ns.Crew.Note(f, sender) -- part of the card: see Crew.lua
    local Comms = ns.Comms
    local flag = Comms.Number(f[4], 0, 2)
    local line = Comms.Number(f[5], 0, 999999)
    if not flag or not line then return end
    local card = ns.Crew.CardFor(sender)
    if not card then return end
    if flag == 2 or type(card.recipes) ~= "table" then card.recipes = {} end
    if line > 0 then
        local entry = card.recipes[line]
        if flag ~= 1 or type(entry) ~= "table" or type(entry.ids) ~= "table" then
            local count = 0
            for _ in pairs(card.recipes) do count = count + 1 end
            if card.recipes[line] == nil and count >= MAX_LINES then return end
            entry = { ids = {} }
            card.recipes[line] = entry
        end
        local name = Comms.Clean(f[6] or "", 30)
        entry.name = name ~= "" and name or entry.name
        local ids = Decode(f[7] or "", entry.ids[#entry.ids])
        if ids then
            for i = 1, #ids do
                if #entry.ids >= MAX_PER_LINE then break end
                entry.ids[#entry.ids + 1] = ids[i]
            end
        end
    end
    ns.Crew.Changed()
end

Recipes.Receive = OnRecipes -- Crew.lua reads a passed-on card through it

---------------------------------------------------------------------------
-- /gt recipes
---------------------------------------------------------------------------

function Recipes.Print()
    local saved = Saved(false) or {}
    local mine = MyLines() or {}
    local lines, listed = {}, {}
    for line in pairs(saved) do lines[#lines + 1], listed[line] = line, true end
    for line in pairs(mine) do
        if not listed[line] and not GATHERING[line] then lines[#lines + 1] = line end
    end
    table.sort(lines)
    if #lines == 0 then
        ns.Print("no crafting professions on this character.")
        return
    end
    for _, line in ipairs(lines) do
        local entry = saved[line]
        local name = (type(entry) == "table" and entry.name) or (type(mine[line]) == "string" and mine[line]) or ("Profession " .. line)
        if type(entry) == "table" and type(entry.ids) == "table" then
            ns.Print(name .. ": " .. #entry.ids .. (#entry.ids == 1 and " recipe" or " recipes") .. " noted, " .. ns.Feed.Ago(entry.at or 0) .. ".")
        else
            ns.Print(name .. ": not read yet. Open its window once.")
        end
    end
    ns.Print("They go to guildmates with your Guild Tales card. A recipe you learn is added as you learn it.")
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------

function Recipes.Start()
    ns.Comms.Handle("B", OnRecipes)
    for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED" }) do
        ns.On(event, ReadSoon)
    end
    ns.On("NEW_RECIPE_LEARNED", OnLearned)
    -- Not straight after logging in: the spellbook fills in over the first seconds.
    local settled = false
    ns.On("SKILL_LINES_CHANGED", function()
        if settled and Recipes.Check() then ns.Crew.ShareSoon(false) end
    end)
    ns.After(CHECK_DELAY, function()
        settled = true
        if Recipes.Check() then ns.Crew.ShareSoon(false) end
        Hint()
    end)
end
