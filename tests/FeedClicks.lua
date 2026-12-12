-- From the addon directory: lua5.1 tests/FeedClicks.lua
-- Exercise the same row the Guild News feed and the Guild Tales tab use.
local function noop() end
local widget = setmetatable({}, { __index = function(_, key)
    if key:match("^%u") then return noop end
end })
function CreateFrame() return setmetatable({}, { __index = widget }) end
widget.CreateTexture, widget.CreateFontString = CreateFrame, CreateFrame
function widget:SetScript(name, fn) self[name] = fn end
function widget:SetWidth(width) self.width = width end
function widget:GetWidth() return self.width end
GameTooltip = CreateFrame()
local hints = {}
local postItem
Enum = { TooltipDataType = { Item = 1 } }
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) postItem = fn end }
function GameTooltip:HookScript(name, fn) self[name] = fn end
function GameTooltip:SetOwner(owner) self.owner, hints = owner, {} end
function GameTooltip:GetOwner() return self.owner end
function GameTooltip:AddLine(text) hints[#hints + 1] = text end
function GameTooltip:SetHyperlink(link)
    self.link, hints = link, {}
    self:OnTooltipCleared()
    postItem(self, {})
end
date, time = os.date, os.time

local modifier, preview, profile, chat
local bindings = { CHATLINK = "SHIFT", DRESSUP = "CTRL" }
function GetModifiedClick(action) return bindings[action] end
function IsModifiedClick(action) return modifier == bindings[action] end
function IsControlKeyDown() return modifier == "CTRL" end
function IsShiftKeyDown() return modifier == "SHIFT" end
function HandleModifiedItemClick(link)
    if IsModifiedClick("DRESSUP") then preview = link end
    if IsModifiedClick("CHATLINK") and chat then chat = chat .. link end
end

local ns = {
    ICON = "test", IsSecret = function() return false end, settings = { craftTips = false },
    player = { name = "Me" }, On = noop, ClassHex = function() return "ffffffff" end,
    Members = { CheerText = function() return "Grats!" end },
    Mod = { IsOfficer = function() return false end },
    Stats = { OnChange = noop }, Crew = { OnChange = noop }, Lookout = { OnChange = noop },
    ProfileUI = { Show = function(name) profile = name end }, GuildTab = { Refresh = noop },
}
for _, file in ipairs({ "Feed.lua", "Tooltips.lua", "Skin.lua", "FeedUI.lua" }) do
    assert(loadfile(file))("GuildTales", ns)
end
ns.Tooltips.Start()

local row = ns.FeedUI.NewRow(nil, 1)
local hat = { id = "1", who = "Marlin", kind = "loot", item = "item:19972:100", name = "Lucky Fishing Hat", q = 3 }
ns.FeedUI.FillRow(row, hat)
row:OnEnter()
local function hasShortcuts()
    local text = table.concat(hints, " ")
    return text:find("Shift-click", 1, true) and text:find("Ctrl-click", 1, true)
end
assert(GameTooltip.link == hat.item, "The tooltip must keep the full item string")
assert(hasShortcuts(), "Show feed shortcuts even with guild crafting tips off")
-- WoW refills the item tooltip when the data arrives, without another OnEnter.
GameTooltip:SetHyperlink(GameTooltip.link)
assert(hasShortcuts(), "Missing Shift-click and Ctrl-click after the item tooltip refresh")
local lineCount = #hints
postItem(GameTooltip, {})
assert(#hints == lineCount, "A repeated item callback duplicated the feed lines")
row:OnLeave()
GameTooltip:SetHyperlink("item:100")
assert(#hints == 0, "Feed lines leaked onto a different item")

local getBinding = GetModifiedClick
function GetModifiedClick(action) return getBinding(action) .. "-BUTTON1" end
row:OnEnter()
assert(hasShortcuts(), "A mouse button suffix hid the shortcut labels")
row:OnLeave()
GetModifiedClick = getBinding
modifier = "CTRL"
row:OnClick("LeftButton")
assert(preview == ns.Feed.ItemLink(hat) and not profile, "Ctrl-click should try on the item without opening a profile")
modifier, preview, chat = "SHIFT", nil, "Look! "
row:OnClick("LeftButton")
assert(chat == "Look! " .. ns.Feed.ItemLink(hat) and not preview and not profile, "Shift-click should insert one item link")

-- A folded bundle shows the newest item. Its other items have their own rows once open.
local boots = { id = "2", who = "Marlin", kind = "loot", item = "item:19969", name = "Boots", q = 3 }
local ring = { id = "3", who = "Marlin", kind = "loot", item = "item:19979", name = "Ring", q = 3 }
local loot = { hat, boots, ring }
local bundle = ns.Feed.Bundle(loot, true)[1]
ns.FeedUI.FillRow(row, bundle)
row:OnEnter()
assert(table.concat(hints, " "):find("newest item"), "The folded hint should identify the shortcut target")
modifier, chat = "SHIFT", ""
row:OnClick("LeftButton")
assert(chat == ns.Feed.ItemLink(hat) and not ns.Feed.IsOpened(bundle), "Shift-click should link the visible item without unfolding")
modifier = "CTRL"
row:OnClick("LeftButton")
assert(preview == ns.Feed.ItemLink(hat) and not ns.Feed.IsOpened(bundle), "Ctrl-click should preview the folded item")
modifier, preview = nil, nil
row:OnClick("LeftButton")
assert(ns.Feed.IsOpened(bundle), "A plain click should still unfold the bundle")
assert(not table.concat(hints, " "):find("Shift-click", 1, true), "An open header has no item shortcut")
local shown, inside = ns.Feed.Bundle(loot, true)
ns.FeedUI.FillRow(row, shown[3], nil, inside[shown[3]])
bindings.DRESSUP, modifier = "ALT", "ALT"
row:OnEnter()
local tip = table.concat(hints, " ")
assert(tip:find("Shift-click", 1, true) and tip:find("Alt-click", 1, true), "Show the player's item shortcuts")
row:OnClick("LeftButton")
assert(preview == ns.Feed.ItemLink(boots) and not profile, "The game's dress-up binding should preview the selected item")

modifier, preview, chat = "SHIFT", nil, nil
row:OnClick("LeftButton")
assert(not profile and not preview, "A closed chat box should not turn Shift-click into a profile click")
modifier = nil
row:OnClick("LeftButton")
assert(profile == boots.who, "A plain click should still open the member's profile")

local remove
StaticPopupDialogs = {}
function StaticPopup_Show(_, _, _, id) remove = id end
modifier, profile, chat = "SHIFT", nil, ""
row:OnClick("RightButton")
assert(remove == boots.id and not profile and chat == "", "Right-click should still ask to remove the selected tale")

-- Without the native handler, use the direct chat and dressing room functions.
GetModifiedClick, IsModifiedClick, HandleModifiedItemClick = nil, nil, nil
ChatFrameUtil = { InsertLink = function(link) chat = chat .. link end }
function DressUpLink(link) preview = link end
row:OnClick("LeftButton")
assert(chat == ns.Feed.ItemLink(boots) and not profile, "Shift-click fallback failed")
modifier = "CTRL"
row:OnClick("LeftButton")
assert(preview == ns.Feed.ItemLink(boots) and not profile, "Ctrl-click fallback failed")
modifier, chat = "SHIFT", ""
ChatEdit_InsertLink, ChatFrameUtil = ChatFrameUtil.InsertLink, nil
function HandleModifiedItemClick() error("unavailable") end
row:OnClick("LeftButton")
assert(chat == ns.Feed.ItemLink(boots), "The legacy chat shortcut should survive an unavailable native handler")

-- A row recycled for a level-up must no longer act on its previous item.
ns.FeedUI.FillRow(row, { who = "Coral", kind = "level", level = 40 })
preview, chat = nil, ""
row:OnClick("LeftButton")
assert(profile == "Coral" and chat == "" and not preview, "Item shortcuts should only apply to loot")
print("Feed click checks passed")
