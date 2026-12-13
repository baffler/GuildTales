-- Guild Tales: shared setup. Everything else hangs off `ns`.
local ADDON, ns = ...

ns.VERSION = "0.8.2"
ns.PREFIX = "GuildTales" -- addon-message prefix (16 characters at most)
-- The addon's own icon: windows, the minimap button, the guild window's tab, tooltip
-- lines. GuildTales.toc names the same one for the game's addon list.
ns.ICON = "Interface\\Icons\\INV_Scroll_03"
ns.BRAND = "|cff4fc3f7Guild Tales|r"

function ns.Print(msg)
    local chat = DEFAULT_CHAT_FRAME or ChatFrame1
    if chat then chat:AddMessage(ns.BRAND .. ": " .. tostring(msg)) end
end

-- Forever hides some values from addons in instances and fights ("secret values").
-- A secret can't be compared or indexed, so anything from an event is checked first.
local issecretvalue = _G.issecretvalue
function ns.IsSecret(value)
    if not issecretvalue then return false end
    return issecretvalue(value) and true or false
end

-- "C_ChatInfo.SendAddonMessage" -> the function, or nil if any step is missing.
function ns.Resolve(path)
    local node = _G
    for part in path:gmatch("[^%.]+") do
        if type(node) ~= "table" then return nil end
        node = node[part]
    end
    return node
end

function ns.After(seconds, fn)
    if C_Timer and C_Timer.After then C_Timer.After(seconds, fn) end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
local handlers = {}
ns.missingEvents = {}

-- Registering an event the client doesn't know throws and would abort the file, so
-- every registration is guarded. Returns false when the event doesn't exist here.
function ns.On(event, fn)
    if not handlers[event] then
        if not pcall(events.RegisterEvent, events, event) then
            ns.missingEvents[event] = true
            return false
        end
        handlers[event] = {}
    end
    table.insert(handlers[event], fn)
    return true
end

events:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then geterrorhandler()(err) end
    end
end)

---------------------------------------------------------------------------
-- Player and guild
---------------------------------------------------------------------------

ns.player = { name = "?", class = nil, guid = nil }

function ns.ClassHex(class)
    if class and C_ClassColor and C_ClassColor.GetClassColor then
        local ok, color = pcall(C_ClassColor.GetClassColor, class)
        if ok and color and color.GenerateHexColor then return color:GenerateHexColor() end
    end
    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if color and color.colorStr then return color.colorStr end
    return "ffffffff"
end

-- "Name-Realm" -> "Name" for display. Names can contain spaces, so only the realm is cut.
function ns.ShortName(fullName)
    if Ambiguate then
        local ok, short = pcall(Ambiguate, fullName, "short")
        if ok and type(short) == "string" and short ~= "" then return short end
    end
    return fullName:match("^([^%-]+)") or fullName
end

-- A unit's name the way guildmates see it. Forever characters can have a surname,
-- which UnitName gives as its second value ("Puppy", "Rock" -> "Puppy Rock").
function ns.UnitDisplayName(unit)
    local ok, first, second = pcall(UnitName, unit)
    if not ok or type(first) ~= "string" or ns.IsSecret(first) then return nil end
    if type(second) == "string" and not ns.IsSecret(second) and second ~= "" then
        local realm = GetRealmName and GetRealmName()
        local normalized = GetNormalizedRealmName and GetNormalizedRealmName()
        if second ~= realm and second ~= normalized then return first .. " " .. second end
    end
    return first
end

-- "|Hitem:19970::::|h" or "item:19970::::" -> a clean item string that is safe to
-- share. Anything unusual or very long is cut down to the bare item id.
function ns.ItemString(text)
    if type(text) ~= "string" then return nil end
    local item = text:match("|H(item:[^|]+)|h") or text:match("^(item:[^|]+)$")
    if not item then return nil end
    -- Crafted items carry their maker's player id; nobody else needs that.
    item = item:gsub("Player%-[%w%-]+", "")
    item = item:gsub(":+$", "")
    if #item > 120 or not item:match("^item:%d[%d:%-]*$") then item = item:match("^item:%d+") end
    return item
end

function ns.InGuild()
    if IsInGuild then return IsInGuild() and true or false end
    return ns.GuildName() ~= nil
end

-- The guild's name isn't known for the first moments after login, so the last name
-- seen for this character is kept and used until the game answers.
function ns.GuildName()
    local name = GetGuildInfo and GetGuildInfo("player")
    if type(name) == "string" and not ns.IsSecret(name) and name ~= "" then
        if ns.char then ns.char.guild = name end
        return name
    end
    if IsInGuild and not IsInGuild() then
        if ns.char then ns.char.guild = nil end
        return nil
    end
    return ns.char and ns.char.guild or nil
end

-- Ids are the time plus a counter that starts somewhere random, so one client never
-- repeats an id and two clients are very unlikely to collide.
local idCounter = math.random(0, 65535)
function ns.NewId()
    idCounter = (idCounter + 1) % 65536
    return string.format("%08x%04x", time() % 4294967295, idCounter)
end

---------------------------------------------------------------------------
-- Saved settings
---------------------------------------------------------------------------

local DEFAULTS = {
    chat = true,        -- print guildmates' tales in the chat window
    toasts = true,      -- pop up guildmates' tales near the top of the screen
    scale = 1,          -- size of the main window
    toastScale = 1.15,  -- size of the toasts
    minLoot = 3,       -- lowest item quality shown in the feed (3 rare, 4 epic)
    feedTimeFormat = 12, -- local time in the feed, on a 12- or 24-hour clock
    minimap = true,     -- show the minimap button
    minimapAngle = 215, -- where the button sits around the minimap, in degrees
    nearLevels = 5,     -- the roster's "Near my level" filter: how many levels either way
    levelAlerts = 1,    -- toast and chat line for guildmates' level-ups: every level (1), every 5th, 10th, or none (0)
    awaySummary = true, -- the "While you were away" summary after logging in
    groupAlts = false,  -- the roster's "Alts" switch: list each alt under its main
    craftTips = true,   -- item tooltips say which guildmates can make the item
}

local function InitSaved()
    -- The addon was called Fish Tales until 0.6. A saved-data file copied over from that
    -- name (README, "Renamed from Fish Tales") still sets the old tables: carry on with them.
    if type(GuildTalesDB) ~= "table" and type(FishTalesDB) == "table" then GuildTalesDB = FishTalesDB end
    if type(GuildTalesCharDB) ~= "table" and type(FishTalesCharDB) == "table" then GuildTalesCharDB = FishTalesCharDB end
    FishTalesDB, FishTalesCharDB = nil, nil
    if type(GuildTalesDB) ~= "table" then GuildTalesDB = {} end
    if type(GuildTalesCharDB) ~= "table" then GuildTalesCharDB = {} end
    local db = GuildTalesDB
    if type(db.feed) ~= "table" then db.feed = {} end
    if type(db.settings) ~= "table" then db.settings = {} end
    for key, value in pairs(DEFAULTS) do
        if db.settings[key] == nil then db.settings[key] = value end
    end
    -- The window roughly doubled in size with the second look, so a size and position
    -- saved for the first one would put it half off the screen. Start both afresh, once.
    if (db.look or 1) < 2 then
        db.look = 2
        db.settings.scale = DEFAULTS.scale
        db.window = nil
    end
    ns.db = db
    ns.settings = db.settings
    ns.char = GuildTalesCharDB
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------

ns.On("ADDON_LOADED", function(name)
    if name ~= ADDON then return end
    InitSaved()
    ns.Feed.Init()
end)

ns.On("PLAYER_LOGIN", function()
    if not ns.db then InitSaved(); ns.Feed.Init() end
    ns.player.first = UnitName("player") or "?"
    ns.player.name = ns.UnitDisplayName("player") or ns.player.first
    ns.player.class = select(2, UnitClass("player"))
    ns.player.guid = UnitGUID("player")
    ns.Comms.Start()
    ns.Trackers.Start()
    ns.Crew.Start()
    ns.Recipes.Start()
    ns.Stats.Start()
    ns.Lookout.Start() -- before Members: after a /reload its very first read is already complete
    ns.Companion.Start() -- before Members too: it drops the sheet of a member that read finds gone
    ns.Members.Start() -- before Moderation, which asks it for ranks
    ns.Mod.Start()
    ns.Relay.Start() -- after Moderation: it asks who the officers are
    ns.Events.Start()
    ns.MemberMenu.Start()
    ns.Tooltips.Start()
    ns.Minimap.Start()
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

local function Help()
    ns.Print("version " .. ns.VERSION .. " - commands:")
    ns.Print("  /gt - open or close " .. ns.Members.FeedName())
    ns.Print("  /gt roster, /gt trophies, /gt events, /gt settings - open that page")
    ns.Print("  /gt crafting - who has which profession and recipe (/gt crafting fishing opens one)")
    ns.Print("  /gt profile Name - open a member's profile (your own if you leave the name out)")
    ns.Print("  /gt scale 130 - window size in percent (80 to 200)")
    ns.Print("  /gt chat - turn chat alerts on or off")
    ns.Print("  /gt toasts - turn popup toasts on or off")
    ns.Print("  /gt tooltips - turn \"Can be crafted in guild by\" on item tooltips on or off")
    ns.Print("  /gt away - show the \"While you were away\" summary again")
    ns.Print("  /gt recipes - which of your professions' recipes have been noted for the guild")
    ns.Print("  /gt companion - what the companion app's data covers, if it is loaded")
    ns.Print("  /gt sync - ask guildmates with Guild Tales for the last week of tales")
    ns.Print("  /gt loot rare || epic - lowest loot quality to show")
    ns.Print("  /gt who - guildmates online with Guild Tales")
    ns.Print("  /gt minimap - show or hide the minimap button")
    ns.Print("  /gt clear - empty your copy of the feed (sync won't bring it back)")
    ns.Print("  /gt mod - moderation: officers, blocklist and officer commands")
    if not ns.Debug() then return end
    ns.Print("debug commands (/gt debug turns them off):")
    ns.Print("  /gt test - show sample tales to try the window (/gt test off removes them)")
    ns.Print("  /gt test send - share a made-up tale with the guild, to test sync")
    ns.Print("  /gt remove tests - take test tales out of your feed")
    -- The probes and the icon browser are left out of the release zip (package.ps1).
    if ns.Probe then
        ns.Print("  /gt probe - check what this game client supports")
        ns.Print("  /gt probe models - try drawing other races and gear")
        ns.Print("  /gt probe recipes - what the game says about your recipes")
        ns.Print("  /gt probe tabard - how the guild window draws the guild's emblem")
        ns.Print("  /gt probe calendar - what the game's calendar says about guild events")
    end
    if ns.Icons then
        ns.Print("  /gt icons - browse and search the game's icons")
    end
end

-- The commands for working on the addon (test tales, probes, the icon browser) only
-- run, and only show in /gt help, once /gt debug has switched them on. The switch is
-- account-wide and kept between sessions.
function ns.Debug()
    return ns.db ~= nil and ns.db.debug == true
end

local DEBUG_COMMANDS = { test = true, remove = true, probe = true, icons = true }

SLASH_GUILDTALES1 = "/guildtales"
SLASH_GUILDTALES2 = "/gt"
SlashCmdList["GUILDTALES"] = function(input)
    if not ns.db then return end
    local cmd, rest = (input or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    if DEBUG_COMMANDS[cmd] and not ns.Debug() then cmd = "help" end -- as if it weren't there
    if (cmd == "probe" and not ns.Probe) or (cmd == "icons" and not ns.Icons) then
        ns.Print("/gt " .. cmd .. " isn't in this release. It comes with the addon's source on GitHub.")
        return
    end
    if cmd == "" then
        ns.UI.Toggle()
    elseif cmd == "roster" or cmd == "crew" or cmd == "trophies" or cmd == "events" or cmd == "settings" then
        ns.UI.Show()
        ns.UI.SetView(cmd) -- "crew" still opens the roster, which replaced it
    elseif cmd == "crafting" or cmd == "craft" or cmd == "crafts" then
        ns.UI.Show()
        ns.UI.SetView("crafting")
        if rest ~= "" and not ns.CraftUI.Pick(rest) then
            ns.Print("Nobody in the guild has a profession called \"" .. rest .. "\".")
        end
    elseif cmd == "profile" then
        -- Names keep their capitals, so take the words from the input as typed.
        local name = (input or ""):match("^%s*%S+%s+(.-)%s*$")
        if not name or name == "" then
            ns.ProfileUI.Show()
        else
            local member = ns.Members.Get(name)
            if member or ns.Crew.Get(name) then
                ns.ProfileUI.Show(member and member.name or name)
            else
                ns.Print("no guildmate called " .. name .. " found. Check the spelling.")
            end
        end
    elseif cmd == "away" then
        if not ns.settings.awaySummary then
            ns.Print("the \"While you were away\" summary is switched off in Settings.")
        elseif ns.Lookout.ShowAway() then
            ns.FeedUI.Open()
        else
            ns.Print("nothing to report from while you were away.")
        end
    elseif cmd == "recipes" or cmd == "recipe" then
        ns.Recipes.Print()
    elseif cmd == "companion" then
        ns.Companion.Print()
    elseif cmd == "scale" then
        local percent = tonumber(rest)
        if not percent then
            ns.Print("use /gt scale 80 to 200, for example /gt scale 130.")
            return
        end
        ns.SettingsUI.SetScale("scale", percent / 100)
        ns.Print("window size " .. math.floor(ns.settings.scale * 100 + 0.5) .. "%.")
    elseif cmd == "chat" then
        ns.settings.chat = not ns.settings.chat
        ns.Print("chat alerts " .. (ns.settings.chat and "on" or "off") .. ".")
        ns.UI.Refresh()
    elseif cmd == "toasts" then
        ns.settings.toasts = not ns.settings.toasts
        ns.Print("toasts " .. (ns.settings.toasts and "on" or "off") .. ".")
        ns.UI.Refresh()
    elseif cmd == "tooltips" or cmd == "tooltip" then
        ns.Print("item tooltips " .. (ns.Tooltips.Toggle() and "say who in the guild can make the item." or "are left alone."))
        ns.UI.Refresh()
        ns.SettingsUI.Refresh()
    elseif cmd == "sync" then
        if ns.Comms.CatchUp(true) then
            ns.Print("asking guildmates for the last week of tales...")
        else
            ns.Print("nobody else is online with Guild Tales 0.2 or newer to sync with.")
        end
    elseif cmd == "loot" then
        if rest == "epic" then
            ns.settings.minLoot = 4
        elseif rest == "rare" then
            ns.settings.minLoot = 3
        else
            ns.Print("use /gt loot rare or /gt loot epic.")
            return
        end
        ns.Print("showing " .. rest .. " loot and better.")
        ns.UI.Refresh()
    elseif cmd == "who" then
        ns.Comms.PrintPeers()
    elseif cmd == "minimap" then
        ns.settings.minimap = not ns.settings.minimap
        ns.Minimap.Update()
        ns.Print("minimap button " .. (ns.settings.minimap and "shown" or "hidden") .. ".")
    elseif cmd == "test" then
        if rest == "off" then
            ns.Print("removed " .. ns.Feed.RemoveSamples() .. " sample tales.")
        elseif rest:match("^send") then
            local kind = ns.Trackers.TestTale(rest:match("^send%s+(%a+)"))
            ns.Print("sent a made-up " .. kind .. " tale to everyone online with Guild Tales.")
        else
            ns.Feed.AddSamples()
            ns.UI.Show()
        end
    elseif cmd == "remove" then
        if rest == "tests" or rest == "test" then
            local n = ns.Feed.RemoveWhere(function(tale) return tale.test end)
            ns.Print("removed " .. n .. " test " .. (n == 1 and "tale" or "tales") .. ". Older ones from guildmates aren't marked as tests: right-click them to remove.")
        else
            ns.Print("use /gt remove tests, or right-click a tale in the window to remove it.")
        end
    elseif cmd == "clear" then
        ns.Feed.Clear()
        ns.Print("feed cleared.")
    elseif cmd == "mod" then
        -- Names keep their capitals, so take the words from the input as typed.
        ns.Mod.Command((input or ""):match("^%s*%S+%s*(.-)%s*$"))
    elseif cmd == "debug" then
        ns.db.debug = not ns.Debug() or nil
        ns.Print("debug commands " .. (ns.Debug() and "on: /gt help lists them." or "off."))
    elseif cmd == "icons" then
        ns.Icons.Toggle()
    elseif cmd == "probe" and rest == "models" then
        ns.Probe.Models()
    elseif cmd == "probe" and (rest == "recipes" or rest == "recipe") then
        ns.Probe.Recipes()
    elseif cmd == "probe" and (rest == "tabard" or rest == "emblem") then
        ns.Probe.Tabard()
    elseif cmd == "probe" and (rest == "calendar" or rest == "events") then
        ns.Probe.Calendar()
    elseif cmd == "probe" then
        ns.Probe.Run()
    else
        Help()
    end
end

function GuildTales_OnAddonCompartmentClick()
    if ns.db then ns.UI.Toggle() end
end

-- The key binding (Bindings.xml): no key by default. It can be set in the game's Key
-- Bindings, under AddOns, or in Settings here (SettingsUI.lua).
ns.BINDING = "GUILDTALES_TOGGLE"
BINDING_HEADER_GUILDTALES = "Guild Tales"
BINDING_NAME_GUILDTALES_TOGGLE = "Open or close Guild Tales"
function GuildTales_Toggle()
    if ns.db then ns.UI.Toggle() end
end
