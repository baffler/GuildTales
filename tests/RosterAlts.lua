-- From the addon directory: lua5.1 tests/RosterAlts.lua
-- Click the roster controls and check the rows handed to the scrolling list.
local function noop() end
local widget = setmetatable({}, { __index = function(_, key)
    if key:match("^%u") then return noop end
end })
function CreateFrame() return setmetatable({}, { __index = widget }) end
widget.CreateTexture, widget.CreateFontString = CreateFrame, CreateFrame
local nameHeading
function widget:SetScript(name, fn)
    self[name] = fn
    if self.column and self.column.key == "name" then nameHeading = self end
end
function widget:IsVisible() return true end
function widget:GetHeight() return 400 end
function widget:SetShown(shown) self.shown = shown end
function wipe(t) for k in pairs(t) do t[k] = nil end end

local main = { name = "Pookie Pal", online = false }
local me = { name = "Pookie Pebbles", online = true, main = main.name, isMe = true, hasAddon = true }
local other = { name = "Pookie Pox", online = false, main = main.name }
local members = {
    { name = "Annie", online = false }, { name = "Ivy", online = true },
    main, me, other, { name = "Shamgod", online = true },
}
for _, member in ipairs(members) do member.key = member.name:lower() end
local ns = {
    settings = {}, On = noop, IsSecret = noop, GuildName = function() return "Guild" end,
    ClassHex = function() return "ffffffff" end,
    ProfileUI = { SeenText = function() return "Online" end },
    Members = { OnChange = noop, Refresh = noop, List = function() return members end,
        Counts = function() return #members, 3, 1 end, Motd = function() return "" end,
        LinkList = function() return {} end },
}
for _, file in ipairs({ "Skin.lua", "RosterUI.lua" }) do
    assert(loadfile(file))("GuildTales", ns)
end
local list
local newList = ns.Skin.List
function ns.Skin.List(...)
    list = newList(...)
    return list
end
local page = ns.RosterUI.Build(nil)
local function expect(order)
    local names = {}
    for i, member in ipairs(list.items) do names[i] = member.name end
    local actual = table.concat(names, ", ")
    assert(actual == order, "Expected " .. order .. ", got " .. actual)
end

page:OnShow()
expect("Ivy, Pookie Pebbles, Shamgod, Annie, Pookie Pal, Pookie Pox")
page.alts:OnClick()
expect("Ivy, Pookie Pal, Pookie Pebbles, Pookie Pox, Shamgod, Annie")
assert(not main.online and me.online, "Sorting must preserve each character's status")
assert(list.rows[3].branch.shown and list.rows[3].me.shown, "Keep the online alt indented and highlighted")

page.online:OnClick()
expect("Ivy, Pookie Pebbles, Shamgod")
assert(not list.rows[2].branch.shown, "An alt stands alone when its main is filtered out")
page.online:OnClick()
page.addons.cells[3]:OnClick() -- Without Guild Tales hides the online alt.
expect("Ivy, Shamgod, Annie, Pookie Pal, Pookie Pox")
page.addons.cells[1]:OnClick()

-- When the last online character logs out, the group goes back among the offline players.
me.online = false
ns.RosterUI.Refresh()
expect("Ivy, Shamgod, Annie, Pookie Pal, Pookie Pebbles, Pookie Pox")
other.online = true
ns.RosterUI.Refresh()
expect("Ivy, Pookie Pal, Pookie Pox, Pookie Pebbles, Shamgod, Annie")
nameHeading:OnClick()
expect("Annie, Ivy, Pookie Pal, Pookie Pebbles, Pookie Pox, Shamgod")
print("Roster alt checks passed")
