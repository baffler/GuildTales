-- Item tooltips: a heading and, indented under it, which guildmates can make the item
-- under the mouse, or, on a recipe, which of them already know it.
--
--   Can be crafted in guild by:     on something a guildmate can make
--       Annie, Bo +3
--   Known in guild by:              on "Pattern: ...", "Recipe: ..." and the like
--       Annie, Bo +3
-- "in guild" says the names are guildmates, not anyone who could make it.
--
-- Members who are online come first, in green; the rest are grey. Crafts.lua knows who
-- knows what. A recipe that a guildmate's own addon reported is tied to the item it
-- makes; one known only from Blizzard's site is tied by name (a recipe is named after
-- what it makes), so there an item whose recipe is called something else gets no line.
-- Nothing is added in a fight, and the setting "Item tooltips" (or /gt tooltips) switches it off.
--
-- The Crafting page shows the item a recipe makes through Tooltips.ShowItem, which
-- puts the page's own lines (reagents, crafters) under it in place of this one.
-- Guild News keeps the usual crafters and adds the tale's details and shortcuts.
local ADDON, ns = ...

local Tooltips = {}
ns.Tooltips = Tooltips

local MAX_NAMES = 3 -- crafters named before "+2"
local MARK = "|T" .. ns.ICON .. ":0|t "
local INDENT = "    " -- the names sit under the heading's text, past its icon
local GOLD, GREEN, GREY = "|cffffd100", "|cff40e659", "|cff8c8c8c"

local hooked = false
local broken = false -- an error here would come back on every item the mouse crosses
local resets = {}    -- [tooltip] = true where the line's mark is cleared with the tooltip
local done = {}      -- [tooltip] = true once the line is on what it shows now
local extras = {}    -- [tooltip] = the page's lines to restore on every item refresh

-- "Annie, Bo +3" from a recipe's crafters.
local function Names(crafters)
    local parts = {}
    for i = 1, math.min(MAX_NAMES, #crafters) do
        local member = crafters[i].member
        parts[i] = (member.online and GREEN or GREY) .. (member.isMe and "you" or member.name:match("^(%S+)") or member.name) .. "|r"
    end
    local text = table.concat(parts, GREY .. ", |r")
    if #crafters > MAX_NAMES then text = text .. GREY .. " +" .. (#crafters - MAX_NAMES) .. "|r" end
    return text
end

-- The two lines for an item called `name`: the heading and the names under it,
-- indented. nil when no guildmate's recipe matches it.
-- With the item's number, a recipe that a guildmate's own addon reported is found by
-- what it makes, whatever it is called; the name covers the rest.
function Tooltips.LineFor(name, itemId)
    if type(name) ~= "string" or name == "" then return nil end
    local Crafts = ns.Crafts
    local crafters = (type(itemId) == "number" and Crafts.WhoMakes(itemId)) or Crafts.WhoKnows(name)
    local label = "Can be crafted in guild by"
    if not crafters then
        -- Smelting is the one craft named after the work, not the result: "Smelt Copper".
        local metal = name:match("^(.+) Bar$")
        crafters = metal and Crafts.WhoKnows("Smelt " .. metal)
    end
    if not crafters then
        -- A recipe to learn: "Pattern: Wicked Leather Gauntlets", "Formula: Enchant ...".
        local makes = name:match("^%a+: (.+)$")
        crafters = makes and Crafts.WhoKnows(makes)
        label = "Known in guild by"
    end
    if not crafters or #crafters == 0 then return nil end
    return MARK .. GOLD .. label .. ":|r", INDENT .. Names(crafters)
end

-- The name and number of the item a tooltip shows. `data` is what newer clients hand
-- over with it.
local function ItemOf(tooltip, data)
    local name, link
    if tooltip.GetItem then
        local ok, found, itsLink = pcall(tooltip.GetItem, tooltip)
        if ok then name, link = found, itsLink end
    elseif TooltipUtil and TooltipUtil.GetDisplayedItem then
        local ok, found, itsLink = pcall(TooltipUtil.GetDisplayedItem, tooltip)
        if ok then name, link = found, itsLink end
    end
    if ns.IsSecret(name) then return nil end -- hidden from addons here: it can't even be compared
    local id
    if type(data) == "table" and not ns.IsSecret(data.id) and type(data.id) == "number" then
        id = data.id
    elseif not ns.IsSecret(link) and type(link) == "string" then
        id = tonumber(link:match("item:(%d+)"))
    end
    if name == nil and id then
        local read = (C_Item and (C_Item.GetItemNameByID or C_Item.GetItemInfo)) or GetItemInfo
        if read then
            local ok, found = pcall(read, id)
            if ok then name = found end
        end
    end
    if ns.IsSecret(name) or type(name) ~= "string" or name == "" then return nil end
    return name, id
end

-- The lines a page asked for under the item a tooltip shows, while it still shows
-- that page's item: nil once something else has the tooltip.
local function ExtraFor(tooltip)
    local extra = extras[tooltip]
    if not extra then return nil end
    if tooltip.GetOwner then
        local ok, owner = pcall(tooltip.GetOwner, tooltip)
        if ok and (ns.IsSecret(owner) or owner ~= extra.owner) then
            extras[tooltip] = nil
            return nil
        end
    end
    return extra
end

local function AddCrafters(tooltip, data)
    if not ns.settings or not ns.settings.craftTips then return end
    if InCombatLockdown and InCombatLockdown() then return end
    if not ns.db or not ns.GuildName() then return end
    local name, id = ItemOf(tooltip, data)
    local heading, names
    if name then heading, names = Tooltips.LineFor(name, id) end
    if not heading then return end
    if resets[tooltip] then done[tooltip] = true end
    tooltip:AddLine(heading, 1, 1, 1)
    tooltip:AddLine(names, 1, 1, 1)
end

local function OnItem(tooltip, data)
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
    if done[tooltip] then return end -- a recipe's tooltip is filled in twice
    local extra = ExtraFor(tooltip)
    if not extra or extra.keepCrafters then AddCrafters(tooltip, data) end
    if extra then
        if resets[tooltip] then done[tooltip] = true end
        extra.added = true
        extra.add(tooltip)
    end
end

local function Safely(tooltip, data)
    if broken then return end
    local ok, err = pcall(OnItem, tooltip, data)
    if not ok then
        broken = true
        geterrorhandler()(err)
    end
end

-- Shows an item by number or full item string on `tooltip`, which `owner` has taken with
-- SetOwner, and runs add(tooltip) to put lines of the page's own under it. The game
-- fills an item's tooltip in again once the item's data arrives, wiping what was added,
-- so add runs each time it does, until the tooltip is hidden or taken by something
-- else. Returns false when the tooltip can't show the item.
function Tooltips.ShowItem(tooltip, owner, item, add, keepCrafters)
    local setItem = tooltip.SetItemByID
    if type(item) == "string" then setItem = tooltip.SetHyperlink end
    if not setItem then return false end
    local extra = { owner = owner, add = add, added = false, keepCrafters = keepCrafters }
    extras[tooltip] = extra
    done[tooltip] = nil
    if not pcall(setItem, tooltip, item) then
        extras[tooltip] = nil
        return false
    end
    if not extra.added then add(tooltip) end -- the hook isn't in, or didn't run
    tooltip:Show()
    return true
end

-- Ends what ShowItem started: the page's mouse has left.
function Tooltips.Release(tooltip)
    extras[tooltip] = nil
end

-- Turns the lines on or off; says which it is now.
function Tooltips.Toggle()
    ns.settings.craftTips = not ns.settings.craftTips
    return ns.settings.craftTips
end

function Tooltips.Start()
    if hooked then return end
    hooked = true
    local tips = { GameTooltip, ItemRefTooltip }
    for i = 1, 2 do
        local tooltip = tips[i]
        if tooltip and tooltip.HookScript then
            local ok = pcall(tooltip.HookScript, tooltip, "OnTooltipCleared", function(self) done[self] = nil end)
            resets[tooltip] = ok or nil
        end
    end
    -- Newer clients hand every item tooltip to a list of callbacks; older ones run a
    -- script on the tooltip itself.
    local itemType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and itemType then
        local ok = pcall(TooltipDataProcessor.AddTooltipPostCall, itemType, Safely)
        if ok then return end
    end
    for i = 1, 2 do
        local tooltip = tips[i]
        if tooltip and tooltip.HookScript then
            pcall(tooltip.HookScript, tooltip, "OnTooltipSetItem", function(self) Safely(self) end)
        end
    end
end
