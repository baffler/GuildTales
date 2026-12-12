-- From the addon directory: lua5.1 tests/ProfileModel.lua
-- Drive ProfileUI.Show and its one-second watch with the Forever unit/model API.
-- SetModelByUnit inherits sex from the unit. GetPlayerActor only frames the model.
local function noop() end
local units = { player = { name = "Me", race = 95, sex = 2 } }
local members, events = {}, {}
local secret = {}
local tick, window, scene
local loads = 0
local function player(name, race, sex)
    return { name = name, race = race, sex = sex }
end
function UnitExists(u) return units[u] ~= nil end
function UnitIsVisible(u) return not units[u].hidden end
function UnitIsPlayer(u) return not units[u].npc end
function UnitSex(u) return units[u].sex end
function UnitRace(u) return "", tostring(units[u].race), units[u].race end
function UnitFactionGroup() return units.player.faction or "Alliance" end
C_CreatureInfo = { GetRaceInfo = function(id) return { clientFileString = tostring(id) } end }
C_Secrets = { ShouldUnitIdentityBeSecret = function(u) return units[u].restricted end }
C_NamePlate = { GetNamePlates = function() return { { GetUnit = function() return "nameplate1" end } } end }
C_Timer = { NewTicker = function(_, fn) tick = fn return { Cancel = noop } end }

local actor = {}
function actor:ClearModel() self.sex, self.gear = nil, nil end
function actor:SetModelByUnit(unit, _, _, _, _, _, race)
    local body = assert(units[unit])
    loads = loads + 1
    if body.failed then return false end
    self.name, self.race, self.sex = body.name, race or body.race, body.sex
    self.gear = "original"
    return true
end
function actor:Undress() self.gear = nil end
function actor:TryOn(item) self.gear = item end
ItemUtil = { CreateItemTransmogInfo = function(id) return { appearanceID = id } end }
function actor:SetItemTransmogInfo(info, slot)
    if slot == 5 then self.gear = info.appearanceID end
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
    Feed = { OnChange = noop, Bundle = function(t) return t end },
    Skin = { Card = frame, Ground = frame, Button = frame, Window = function()
        window = frame()
        window.shown = false
        return window
    end },
    GuildName = noop, ClassHex = function() return "ffffffff" end, Crew = { Share = noop },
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
    assert(window.modelHint.shown == (hint or false), "misleading gender hint")
    return visible
end

-- An unrelated player of the right sex can stand in for an offline member.
units.target = player("Other", 1, 3)
open("Away", 1, 3, "item:100")
expect(1, 3, "item:100")
local before = loads
units.target = nil
tick()
assert(loads == before, "lost the preview when its source left")
expect(1, 3, "item:100")
open("Me")
expect(95, 2, "original")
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
units.party2 = nil
tick()
expect(4, 3, "original")
units.nameplate1 = nil
open("Unknown", 1, 0, "item:103")
expect(1, 2, "item:103")
open("NoCard")
assert(not scene.shown and window.modelNote.shown)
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
print("Profile model checks passed")
