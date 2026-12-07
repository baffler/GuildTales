-- Trackers: notice this character's own moments and turn them into tales.
-- Each client only ever reports on itself; guildmates' tales arrive through Comms.
local ADDON, ns = ...

local Trackers = {}
ns.Trackers = Trackers

local SHARE_QUALITY = 3                      -- rare and better is shared; the window can filter further
local PROF_MILESTONES = { 75, 150, 225, 300 }
-- The trait currency Legacy challenges pay out in: the game's own constant, 4225 on build 70959.
local legacyConsts = Constants and Constants.LegacyConsts
local LEGACY_POINTS_CURRENCY = (legacyConsts and legacyConsts.LEGACY_POINTS_TRAIT_CURRENCY_ID) or 4225

local function Tell(tale)
    tale.id = ns.NewId()
    tale.t = time()
    tale.who = ns.player.name
    tale.class = ns.player.class
    tale.g = ns.GuildName()
    tale.own = true
    if ns.Feed.Add(tale) then ns.Comms.Broadcast(tale) end
end

---------------------------------------------------------------------------
-- Loot
---------------------------------------------------------------------------

local QUALITY_BY_HEX = {
    ["9d9d9d"] = 0, ["ffffff"] = 1, ["1eff00"] = 2, ["0070dd"] = 3,
    ["a335ee"] = 4, ["ff8000"] = 5, ["e6cc80"] = 6,
}

-- "You create: %s." -> a pattern, to tell crafted items from looted ones.
local function FormatPattern(fmt)
    if type(fmt) ~= "string" then return nil end
    local pattern = fmt:gsub("%%%d+%$", "%%"):gsub("%%s", "\1"):gsub("%%d", "\2")
    pattern = pattern:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    pattern = pattern:gsub("\1", "(.+)"):gsub("\2", "(%%d+)")
    return "^" .. pattern .. "$"
end

local createdPatterns

local function WasCrafted(message)
    if not createdPatterns then
        createdPatterns = {}
        for _, key in ipairs({ "LOOT_ITEM_CREATED_SELF", "LOOT_ITEM_CREATED_SELF_MULTIPLE" }) do
            local pattern = FormatPattern(_G[key])
            if pattern then createdPatterns[#createdPatterns + 1] = pattern end
        end
    end
    for _, pattern in ipairs(createdPatterns) do
        if message:match(pattern) then return true end
    end
    return false
end

local function ItemQuality(itemString, itemID, message)
    local getInfo = C_Item and C_Item.GetItemInfo
    if getInfo then
        local ok, _, _, quality = pcall(getInfo, itemString)
        if ok and type(quality) == "number" and not ns.IsSecret(quality) then return quality end
    end
    local getQuality = C_Item and C_Item.GetItemQualityByID
    if getQuality and itemID then
        local ok, quality = pcall(getQuality, itemID)
        if ok and type(quality) == "number" and not ns.IsSecret(quality) then return quality end
    end
    -- Last resort: the colour the game gave the link.
    local modern = message:match("|cnIQ(%d):")
    if modern then return tonumber(modern) end
    local hex = message:match("|cff(%x%x%x%x%x%x)|Hitem:")
    return hex and QUALITY_BY_HEX[hex:lower()] or nil
end

local function OnLoot(message, _, _, _, _, _, _, _, _, _, _, guid)
    if ns.IsSecret(message) or ns.IsSecret(guid) then return end
    if type(message) ~= "string" or guid ~= ns.player.guid then return end
    local itemString, name = message:match("|H(item:[^|]+)|h%[(.-)%]|h")
    if not itemString or name == "" then return end
    local itemID = tonumber(itemString:match("^item:(%d+)"))
    if not itemID then return end
    local quality = ItemQuality(itemString, itemID, message)
    if not quality or quality < SHARE_QUALITY then return end
    itemString = ns.ItemString(itemString) -- trimmed, and safe for the other side to accept
    if not itemString then return end
    Tell({ kind = "loot", item = itemString, name = name, q = quality, crafted = WasCrafted(message) or nil })
end

---------------------------------------------------------------------------
-- Level-ups
---------------------------------------------------------------------------

local function OnLevelUp(level)
    if ns.IsSecret(level) then level = nil end
    level = tonumber(level) or (UnitLevel and UnitLevel("player"))
    if type(level) ~= "number" or level < 2 then return end
    Tell({ kind = "level", level = level })
end

---------------------------------------------------------------------------
-- Professions (primary and secondary, so Fishing counts)
---------------------------------------------------------------------------

local profScanQueued = false

local function ScanProfessions()
    profScanQueued = false
    if not (GetProfessions and GetProfessionInfo) then return end
    local known = ns.char.profs
    if type(known) ~= "table" then
        known = {}
        ns.char.profs = known
    end
    local slots = { GetProfessions() }
    for slot = 1, 6 do
        local index = slots[slot]
        if index then
            local ok, name, icon, skill, _, _, _, line = pcall(GetProfessionInfo, index)
            if ok and type(name) == "string" and type(skill) == "number" then
                local key = tostring(line or name)
                local before = known[key]
                known[key] = skill
                -- The first sighting only sets the baseline: nothing was "just" reached.
                if before and skill > before then
                    local reached
                    for _, milestone in ipairs(PROF_MILESTONES) do
                        if before < milestone and skill >= milestone then reached = milestone end
                    end
                    if reached then
                        Tell({ kind = "prof", prof = name, skill = reached, icon = type(icon) == "number" and icon or nil })
                    end
                end
            end
        end
    end
end

-- Skill events arrive in bursts; one scan a second later covers them all.
local function QueueProfessionScan()
    if profScanQueued then return end
    profScanQueued = true
    ns.After(1, ScanProfessions)
end

---------------------------------------------------------------------------
-- Legacy challenges (the game implements them as achievements)
---------------------------------------------------------------------------

-- Returns points, known. `known` is false when the client can't tell us.
local function LegacyPoints(achievementID)
    local get = C_Traits and C_Traits.GetTraitCurrencyForAchievement
    if not get then return 0, false end
    local ok, points = pcall(get, LEGACY_POINTS_CURRENCY, achievementID)
    if not ok or ns.IsSecret(points) then return 0, false end
    return tonumber(points) or 0, true
end

local function OnAchievement(achievementID, alreadyEarned)
    if ns.IsSecret(achievementID) or type(achievementID) ~= "number" then return end
    -- Already earned on the account: no new point, so no tale.
    if not ns.IsSecret(alreadyEarned) and alreadyEarned == true then return end
    local points, known = LegacyPoints(achievementID)
    -- Achievements that pay no Legacy points are the game's hidden helper steps.
    if known and points <= 0 then return end
    if not GetAchievementInfo then return end
    local ok, _, name = pcall(GetAchievementInfo, achievementID)
    if not ok or type(name) ~= "string" or ns.IsSecret(name) or name == "" then return end
    Tell({ kind = "legacy", ach = achievementID, name = name, pts = points })
end

---------------------------------------------------------------------------
-- Test tales (/ft test send): made-up, but told and shared exactly like real ones
---------------------------------------------------------------------------

local TEST_KINDS = { "loot", "level", "prof", "legacy" }
local nextTest = 0

-- `kind` is one of TEST_KINDS; anything else takes the next one in turn.
function Trackers.TestTale(kind)
    local known = false
    for _, k in ipairs(TEST_KINDS) do known = known or k == kind end
    if not known then
        nextTest = nextTest % #TEST_KINDS + 1
        kind = TEST_KINDS[nextTest]
    end
    if kind == "loot" then
        Tell({ test = true, kind = "loot", item = "item:19970", name = "Arcanite Fishing Pole", q = 4 })
    elseif kind == "level" then
        Tell({ test = true, kind = "level", level = (UnitLevel and UnitLevel("player")) or 1 })
    elseif kind == "prof" then
        Tell({ test = true, kind = "prof", prof = "Fishing", skill = 225 })
    else
        Tell({ test = true, kind = "legacy", name = "Test challenge", pts = 1 })
    end
    return kind
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------

function Trackers.Start()
    ns.On("CHAT_MSG_LOOT", OnLoot)
    ns.On("PLAYER_LEVEL_UP", OnLevelUp)
    ns.On("SKILL_LINES_CHANGED", QueueProfessionScan)
    ns.On("CHAT_MSG_SKILL", QueueProfessionScan)
    ns.On("PLAYER_ENTERING_WORLD", QueueProfessionScan)
    ns.On("ACHIEVEMENT_EARNED", OnAchievement)
    QueueProfessionScan()
end
