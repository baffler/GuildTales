-- From the addon directory: lua5.1 tests/ProfileModel.lua
-- Drive ProfileUI.Show and its one-second watch with the Forever unit/model API.
-- SetModelByUnit inherits sex from the unit. GetPlayerActor only frames the model.
local function noop() end
local units = { player = { name = "Me", race = 95, sex = 2 } }
local members, events = {}, {}
local secret = {}
local tick, window, scene
local loads = 0
local function player(name, race, sex, guild)
    return { name = name, race = race, sex = sex, guild = guild }
end
function UnitExists(u) return units[u] ~= nil end
function UnitIsVisible(u) return not units[u].hidden end
function UnitIsPlayer(u) return not units[u].npc end
function UnitSex(u) return units[u].sex end
function UnitRace(u) return "", tostring(units[u].race), units[u].race end
function UnitFactionGroup() return units.player.faction or "Alliance" end
function UnitIsInMyGuild(u)
    if units[u].guild == secret then return secret end
    return units.player.guild ~= nil and units[u].guild == units.player.guild
end
C_CreatureInfo = { GetRaceInfo = function(id) return { clientFileString = tostring(id) } end }
C_Secrets = { ShouldUnitIdentityBeSecret = function(u) return units[u].restricted end }
C_NamePlate = { GetNamePlates = function() return { { GetUnit = function() return "nameplate1" end } } end }
C_Timer = { NewTicker = function(_, fn) tick = fn return { Cancel = noop } end }

local actor = {}
function actor:ClearModel() self.sex, self.gear = nil, nil end
function actor:SetModelByUnit(unit, _, autoDress, _, _, _, race)
    local body = assert(units[unit])
    loads = loads + 1
    if body.failed then return false end
    self.name, self.race, self.sex = body.name, race or body.race, body.sex
    self.autoDress, self.guild = autoDress, body.guild
    self.gear = autoDress and "original" or nil
    self.tabard = autoDress and body.tabard or nil
    return true
end
function actor:SetOnModelLoadedCallback(fn) self.onLoaded = fn end
function actor:Undress() self.gear, self.tabard = nil, nil end
function actor:UndressSlot(slot)
    if slot == 19 then self.tabard = nil end
end
function actor:GetItemTransmogInfo(slot)
    if slot == 19 and self.tabard then
        return { appearanceID = type(self.tabard) == "number" and self.tabard or 158293 }
    end
end
function actor:TryOn(item)
    local id = item:match("^item:(%d+)")
    if id == "5976" or id == "282294" then self.tabard = self.guild or "gray"
    else self.gear = item end
end
ItemUtil = { CreateItemTransmogInfo = function(id) return { appearanceID = id } end }
function actor:SetItemTransmogInfo(info, slot)
    if slot == 5 then self.gear = info.appearanceID end
    if slot == 19 then
        local guildTabard = info.appearanceID == 158293 or info.appearanceID == 313087
        self.tabard = guildTabard and (self.guild or "gray") or info.appearanceID
    end
end
function actor:Show() self.shown = true end
function actor:Hide() self.shown = false end
function actor:SetShown(show) self.shown = show end
function actor:ApplyFromModelSceneActorInfo(info) self.tag = info.scriptTag end

-- On Forever build 71346, Humans, Night Elves and Skyborne use the same
-- "player" actor. Male Dwarves have a separate one. Gnomes share both sexes.
local function tag(race, sex)
    if race == 3 and sex == 2 then return "dwarf-male" end
    if race == 7 then return "gnome" end
    return "player"
end
C_ModelInfo = {
    GetModelSceneInfoByID = function() return 1, {}, { "player", "gnome", "dwarf-male" } end,
    GetModelSceneActorInfoByID = function(id) return { scriptTag = id } end,
}

local widget = setmetatable({}, { __index = function() return noop end })
local function frame() return setmetatable({ shown = true }, { __index = widget }) end
widget.CreateTexture, widget.CreateFontString = frame, frame
function widget:IsVisible() return self.shown end
widget.IsShown = widget.IsVisible
function widget:Hide() self.shown = false end
function widget:SetShown(shown) self.shown = shown end
function widget:SetText(text) self.text = text end
function widget:SetWordWrap(enabled) self.wordWrap = enabled end
function widget:SetScript(script, fn) self[script] = fn end
function widget:Show() self.shown = true self:OnShow() end
function widget:GetActorByTag(key)
    if not self.actors[key] then
        self.actors[key] = setmetatable({ tag = key, shown = true }, { __index = actor })
    end
    return self.actors[key]
end
function widget:GetPlayerActor(_, _, race, sex)
    return self:GetActorByTag(tag(tonumber(race), sex))
end
function widget:CreateActor()
    local a = setmetatable({ shown = true }, { __index = actor })
    self.extras[#self.extras + 1] = a
    return a
end
function widget:EnumerateActiveActors()
    local key
    return function()
        key = next(self.actors, key)
        return key and self.actors[key]
    end
end
function widget:TransitionToModelSceneID()
    for a in self:EnumerateActiveActors() do a:Show() end
end
function widget:SetResetCallback(fn) self.reset = fn end
function CreateFrame(kind)
    if kind == "ModelScene" then
        scene = frame()
        scene.actors, scene.extras = {}, {}
        return scene
    end
    return frame()
end

local ns = {
    player = units.player, settings = {}, db = { feed = {} }, On = function(event, fn) events[event] = fn end,
    IsSecret = function(v) return v == secret end,
    UnitDisplayName = function(u) return units[u].name end,
    Members = { Get = function(n) return members[n] end, OnChange = noop },
    Stats = { BOARDS = {}, OnChange = noop },
    Feed = { OnChange = noop, Bundle = function(t) return t end, Ago = function() return "today" end },
    Skin = { Card = frame, Ground = frame, Button = frame, Window = function()
        window = frame()
        window.shown = false
        return window
    end },
    GuildName = function() return units.player.guild end, ClassHex = function() return "ffffffff" end, Crew = { Share = noop },
}
assert(loadfile("ProfileUI.lua"))("GuildTales", ns)
local function open(name, race, sex, gear)
    members[name] = { name = name, card = race and { race = race, sex = sex, gear = { [5] = gear } } }
    ns.ProfileUI.Show(name)
end
local function expect(race, sex, gear, hint)
    local visible
    local function check(a)
        if a.shown and a.sex then
            assert(not visible, "two bodies showing at once")
            visible = a
        end
    end
    for a in scene:EnumerateActiveActors() do check(a) end
    for _, a in ipairs(scene.extras) do check(a) end
    assert(scene.shown and visible, "no model")
    assert(visible.sex == sex, ("expected sex %d, got %d from %s"):format(sex, visible.sex, visible.name))
    assert(visible.tag == tag(race, sex) and visible.race == race, "wrong framing or race")
    assert(visible.gear == gear, "wrong outfit")
    assert(window.modelHint.shown == (hint or false), "misleading model hint")
    if hint and window.modelHint.text:find("\n") then
        assert(window.modelHint.wordWrap == true, "single-line mode cuts off the targeting instruction")
    end
    return visible
end

-- An unrelated player of the right sex can stand in for an offline member.
units.target = player("Other", 1, 3)
open("Away", 1, 3, "item:100")
expect(1, 3, "item:100")
assert(window.customizationNote.shown, "a borrowed model still has the wrong customization")
local before = loads
units.target = nil
tick()
assert(loads == before, "lost the preview when its source left")
expect(1, 3, "item:100")
open("Me")
expect(95, 2, "original")
assert(not window.customizationNote.shown, "showed the preview note on our own character")
open("Another", 1, 3, "item:101")
expect(1, 3, "item:101")
members.Another.card.looks = { [5] = 501 }
tick()
expect(1, 3, 501)
scene:TransitionToModelSceneID()
if scene.reset then scene:reset() end
expect(1, 3, 501)
-- A hidden chest in a complete outfit must not retain the previous appearance.
members.Another.card.looks = {}
tick()
expect(1, 3, nil)
members.Another.card.source = "api"
members.Another.card.gear[5] = "item:105"
tick()
expect(1, 3, "item:105")

-- Never borrow an NPC, invisible player, or a restricted identity.
assert(loadfile("ProfileUI.lua"))("GuildTales", ns)
units.target = player("NPC", 4, 3)
units.target.npc = true
units.focus = player("Hidden", 4, 3)
units.focus.hidden = true
units.mouseover = player("Secret", 4, secret)
units.party1 = player("Restricted", 4, 3)
units.party1.restricted = true
open("Far", 4, 3, "item:102")
expect(4, 2, "item:102", true)
assert(window.customizationNote.shown, "the targeting hint displaced the customization note")
assert(window.modelHint.text == "To show the correct character model,\ntarget any nearby female player of any race.")
before = loads
tick()
assert(loads == before, "reloaded an unchanged fallback")
units.nameplate1 = player("Nearby", 2, 3)
tick()
expect(4, 3, "item:102")

-- A real member always wins and remains visible when they leave.
units.party2 = player("Far", 4, 3)
tick()
assert(expect(4, 3, "original").name == "Far")
assert(not window.customizationNote.shown, "kept the preview note on the actual member")
units.party2 = nil
tick()
expect(4, 3, "original")
assert(not window.customizationNote.shown, "the actual model is still visible after the member leaves")
units.nameplate1 = nil
open("Unknown", 1, 0, "item:103")
expect(1, 2, "item:103")
open("NoCard")
assert(not scene.shown and window.modelNote.shown)
assert(not window.customizationNote.shown, "showed a customization note without a model")
units.player.sex = 3
units.focus = player("Man", 1, 2)
open("Offline", 3, 2, "item:104")
expect(3, 2, "item:104")

-- A brief mouseover before the roster arrives can supply every race. Clearing
-- it and opening our own profile must not evict another race sharing the camera.
units = { player = player("Me", 95, 3), mouseover = player("Other", 4, 2) }
ns.player = units.player
members = {}
assert(loadfile("ProfileUI.lua"))("GuildTales", ns)
before = loads
events.UPDATE_MOUSEOVER_UNIT()
assert(loads == before + 5 and not scene.shown, "prepare five hidden models")
units.mouseover = nil
before = loads
open("A", 1, 2, "item:201")
expect(1, 2, "item:201")
open("B", 3, 2, "item:202")
expect(3, 2, "item:202")
open("C", 1, 2, "item:203")
expect(1, 2, "item:203")
open("Me")
expect(95, 3, "original")
open("Night Elf", 4, 2, "item:205")
for i = 1, 20 do
    tick()
    if i == 15 then ns.ProfileUI.Refresh() end
end
expect(4, 2, "item:205")
ns.ProfileUI.Show("C")
expect(1, 2, "item:203")
assert(loads == before + 1, "only our own profile should have loaded another unit")
units.target = player("C", 1, 2)
tick()
expect(1, 2, "original")
units.target = nil
ns.ProfileUI.Show("A")
expect(1, 2, "item:201")

-- A failed load must not count as a cached body.
assert(loadfile("ProfileUI.lua"))("GuildTales", ns)
units.focus = player("Failed", 2, 2)
units.focus.failed = true
open("D", 95, 2, "item:204")
expect(95, 3, "item:204", true)
units.focus.failed = nil
tick()
expect(95, 2, "item:204")

-- On the Horde side, a single target supplies all races after deselection.
units = { player = player("Me", 6, 2), target = player("Other", 8, 3) }
units.player.faction = "Horde"
ns.player = units.player
assert(loadfile("ProfileUI.lua"))("GuildTales", ns)
events.PLAYER_TARGET_CHANGED()
units.target = nil
events.PLAYER_TARGET_CHANGED()
before = loads
for _, race in ipairs({ 2, 5, 6, 8, 96 }) do
    open("Away", race, 3, "item:" .. race)
    expect(race, 3, "item:" .. race)
end
assert(loads == before, "switching races reloaded the source")

-- Any race and guild work for the body. Only the tabard needs a guildmate.
local guild = "Lobster"
units = { player = player("Me", 95, 3, guild) }
ns.player = units.player
assert(loadfile("ProfileUI.lua"))("GuildTales", ns)
local card = { race = 1, sex = 2, gear = { [5] = "item:203", [19] = "item:5976:::::::::::14" },
    looks = { [19] = 158293 }, source = "api" }
members.Sol = { name = "Sol", card = card }
ns.ProfileUI.Show("Sol")
expect(1, 3, "item:203", true)
assert(window.modelHint.text == "To show the correct character model,\ntarget any nearby male player of any race.")
units.target = player("Other", 4, 2, "Mountain")
units.target.tabard = "Mountain"
events.PLAYER_TARGET_CHANGED()
units.target = nil
local stranger = expect(1, 2, "item:203", true)
assert(not stranger.tabard and window.modelHint.text:find("male guildmate of any race"), "showed a stranger's crest")
assert(stranger.autoDress == false, "requested the stranger's outfit when loading the body")
-- A borrowed outfit can finish loading after the card has already been dressed.
stranger.tabard = "Mountain"
if stranger.onLoaded then stranger:onLoaded() end
assert(not stranger.tabard, "borrowed tabard remained visible when the model loaded")
stranger.tabard = "Mountain"
scene:reset()
assert(not stranger.tabard, "camera reset restored the stranger's tabard")
stranger.tabard = "Mountain"
before = loads
tick()
assert(not expect(1, 2, "item:203", true).tabard, "stranger's tabard visible alongside the guildmate hint")
assert(loads == before, "reloaded the body to hide a tabard")
-- Even a client that silently ignores UndressSlot can apply Hidden Tabard.
stranger.UndressSlot, stranger.tabard = noop, "Mountain"
tick()
assert(stranger.tabard == 83203, "failed to mask a tabard the client would not remove")
stranger.UndressSlot = nil
units.mouseover = player("Unknown", 3, 2, secret)
events.UPDATE_MOUSEOVER_UNIT()
assert(expect(1, 2, "item:203", true) == stranger, "accepted a secret guild")
units.mouseover = player("Friend", 4, 2, guild)
units.mouseover.failed = true
events.UPDATE_MOUSEOVER_UNIT()
assert(expect(1, 2, "item:203", true) == stranger, "a failed upgrade cleared the working preview")
units.mouseover.failed = nil
events.UPDATE_MOUSEOVER_UNIT()
units.mouseover = nil
tick()
local friend = expect(1, 2, "item:203")
if friend.onLoaded then friend:onLoaded() end
if stranger.onLoaded then stranger:onLoaded() end
scene:reset()
assert(friend.tabard == guild, "lost the correct tabard after seeing a guildmate")
assert(window.customizationNote.shown, "a matching guild tabard does not guarantee accurate customization")
assert(#scene.extras == 6, "should need only one spare model during an upgrade")
before = loads
units.target = player("Other", 3, 2, "Mountain")
events.PLAYER_TARGET_CHANGED()
open("Me")
card.race, card.looks = 4, {}
ns.ProfileUI.Show("Sol")
assert(expect(4, 2, "item:203").tabard == guild, "item-only tabard on another race lost the crest")
for i = 1, 21 do tick() end
assert(loads == before + 1, "reloaded a guildmate or replaced them with a stranger")
card.looks[19] = 83203
tick()
assert(expect(4, 2, "item:203").tabard == 83203, "overrode the member's transmog")
units.target = player("Sol", 4, 2, guild)
units.target.tabard = "actual outfit"
tick()
assert(expect(4, 2, "original").tabard == "actual outfit", "overrode the actual member")
assert(not window.customizationNote.shown, "targeting the actual member should hide the preview note")

-- A same-sex preview uses our own crest immediately. For the other sex,
-- check the rest of the group even when the first matching player is guildless.
units = { player = player("Me", 95, 3, guild), target = player("Stranger", 4, 2) }
ns.player = units.player
assert(loadfile("ProfileUI.lua"))("GuildTales", ns)
card.sex, card.looks = 3, { [19] = 158293 }
ns.ProfileUI.Show("Sol")
assert(expect(4, 3, "item:203").tabard == guild)
card.sex, card.looks = 2, { [19] = 313087 }
tick()
assert(not expect(4, 2, "item:203", true).tabard, "rendered a gray guild tabard")
card.looks[19] = 83203
tick()
assert(expect(4, 2, "item:203").tabard == 83203, "suppressed a different look on a borrowed model")
card.gear[19], card.looks = "item:282294", {}
tick()
assert(not expect(4, 2, "item:203", true).tabard)
units.party1 = player("Friend", 7, 2, guild)
tick()
assert(expect(4, 2, "item:203").tabard == guild, "missed a party member behind a stranger")
units.party1 = nil
card.source, card.looks = nil, { [5] = 102 }
tick()
assert(not expect(4, 2, 102).tabard, "unhid the guild tabard on a complete outfit")
card.looks[19] = 158293
units.player.guild = "Another"
tick()
assert(not expect(4, 2, 102, true).tabard, "used a previous guild's crest")
units.nameplate1 = player("New guildmate", 7, 2)
events.NAME_PLATE_UNIT_ADDED("nameplate1")
units.nameplate1.guild = "Another"
events.PLAYER_GUILD_UPDATE("nameplate1")
units.nameplate1 = nil
assert(expect(4, 2, 102).tabard == "Another")

-- On clients without extra actors the live stand-in can still improve.
widget.CreateActor = function() return nil end
units = { player = player("Me", 95, 3, guild), target = player("Other", 7, 2, "Mountain") }
units.target.tabard = "Mountain"
ns.player = units.player
assert(loadfile("ProfileUI.lua"))("GuildTales", ns)
ns.ProfileUI.Show("Sol")
local direct = expect(4, 2, 102, true)
assert(not direct.tabard and direct.autoDress == false)
direct.tabard = "Mountain"
tick()
assert(not direct.tabard, "live stand-in kept a stranger's tabard")
units.target = player("Friend", 7, 2, guild)
events.PLAYER_TARGET_CHANGED()
tick()
assert(expect(4, 2, 102).tabard == guild, "did not upgrade a live stand-in")
before = loads
tick()
assert(loads == before, "reloaded an unchanged live stand-in")
print("Profile model checks passed")
