-- From the addon directory: lua5.1 tests/FeedTime.lua
local function noop() end
local widget = setmetatable({}, { __index = function(_, key)
    if key:match("^%u") then return noop end
end })
function CreateFrame() return setmetatable({}, { __index = widget }) end
widget.CreateTexture, widget.CreateFontString = CreateFrame, CreateFrame
function widget:SetScript(name, fn) self[name] = fn end
function widget:SetText(text) self.label = text end
local lines = {}
GameTooltip = CreateFrame()
function GameTooltip:SetOwner() lines = {} end
function GameTooltip:AddLine(text) lines[text] = true end

date, time = os.date, os.time
SlashCmdList = {}
local ns = {
    Stats = { OnChange = noop }, Crew = { OnChange = noop }, Lookout = { OnChange = noop },
    Members = { CheerText = function() return "Grats!" end },
    Mod = { IsOfficer = function() return false end },
}
local events
function widget:RegisterEvent() events = self end
for _, file in ipairs({ "Core.lua", "Feed.lua", "Skin.lua", "FeedUI.lua" }) do
    assert(loadfile(file))("GuildTales", ns)
end
GuildTalesDB = { settings = { chat = false } }
events:OnEvent("ADDON_LOADED", "GuildTales")
assert(ns.settings.feedTimeFormat == 12 and not ns.settings.chat)

local row = ns.FeedUI.NewRow(nil, 1)
local function at(day, hour, minute)
    return time({ year = 2026, month = 1, day = day, hour = hour, min = minute })
end
local function check(t, expected)
    ns.FeedUI.FillRow(row, { who = "Coral", kind = "join", t = t }, true)
    assert(row.when.label == expected, "Expected " .. expected .. ", got " .. row.when.label)
    row:OnEnter()
    assert(lines[date("%A", t) .. " " .. expected], "Tooltip should match the row")
end

check(at(1, 0, 5), "12:05 AM")
check(at(1, 9, 7), "9:07 AM")
check(at(1, 12, 0), "12:00 PM")
check(at(1, 23, 59), "11:59 PM")
local away = { away = at(1, 23, 59), t = at(2, 0, 5) }
assert(ns.FeedUI.AwaySpan(away) == "Thursday 11:59 PM to Friday 12:05 AM")

ns.settings.feedTimeFormat = 24
events:OnEvent("ADDON_LOADED", "GuildTales")
check(at(1, 0, 5), "00:05")
check(at(1, 12, 0), "12:00")
check(at(1, 23, 59), "23:59")
assert(ns.FeedUI.AwaySpan(away, " and ") == "Thursday 23:59 and Friday 00:05")
away.t = at(9, 0, 5)
assert(ns.FeedUI.AwaySpan(away) == "01 January 23:59 to 09 January 00:05")
print("Feed time checks passed")
