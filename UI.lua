-- The Guild Tales window: the frame, its header and the tabs along the bottom. Each
-- page builds itself into the window's content area (FeedUI, RosterUI, CraftUI,
-- TrophyUI and SettingsUI).
local ADDON, ns = ...

local UI = {}
ns.UI = UI

local Skin = ns.Skin

local WIDTH, HEIGHT = 900, 620
local CONTENT_TOP = -60 -- where the content area starts, under the title bar and header
local ICON = "Interface\\Icons\\Trade_Fishing"
local COG = "Interface\\Buttons\\UI-OptionsButton"

-- The pages with a tab along the bottom, in order. Settings has no tab: the cog in
-- the header opens it.
local TABS = {
    { key = "feed", label = "Daily Catch" },
    { key = "roster", label = "Roster" },
    { key = "crafting", label = "Crafting" },
    { key = "trophies", label = "Trophies" },
}
local TITLES = { feed = "Daily Catch", roster = "Roster", crafting = "Crafting", trophies = "Trophies", settings = "Settings" }

local frame
local currentView = "feed"
local lastPage = "feed" -- the page the cog goes back to

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

function UI.Refresh()
    if not frame or not frame:IsShown() then return end

    frame.heading:SetText(TITLES[currentView] or "")
    local guild = ns.GuildName()
    frame.guild:SetText(guild or "No guild")

    local crew = #ns.Comms.Peers()
    if not guild then
        frame.crewText:SetText("Join a guild to share tales")
    elseif crew == 0 then
        frame.crewText:SetText("Crew online: just you")
    else
        frame.crewText:SetText("Crew online: " .. (crew + 1))
    end
    frame.crew:SetWidth(math.max(60, frame.crewText:GetStringWidth() or 0))

    ns.FeedUI.Refresh() -- settings such as the loot filter change what it shows
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------

local function SavePosition()
    local point, _, relativePoint, x, y = frame:GetPoint(1)
    if point then
        ns.db.window = { point = point, relativePoint = relativePoint, x = x, y = y }
    end
end

local function CrewTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText("Crew with Guild Tales", 1, 0.82, 0)
    local peers = ns.Comms.Peers()
    if #peers == 0 then
        GameTooltip:AddLine("Nobody else yet. Only guildmates running the addon show up in the feed.", 1, 1, 1, true)
    end
    for i = 1, math.min(#peers, 25) do
        GameTooltip:AddDoubleLine(peers[i].name, "v" .. peers[i].version, 1, 1, 1, 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local function Build()
    frame = Skin.Window("GuildTalesFrame", "Guild Tales  |cffa0a0a0v" .. ns.VERSION .. "|r", WIDTH, HEIGHT, ICON)
    frame:SetScale(ns.settings.scale or 1)
    frame.onMoved = SavePosition

    local saved = ns.db.window
    if type(saved) == "table" and saved.point then
        frame:SetPoint(saved.point, UIParent, saved.relativePoint or saved.point, saved.x or 0, saved.y or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
    end

    -- Header: the page's name and the guild on the left; crew online and the cog on the right.
    local heading = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", frame, "TOPLEFT", 64, -32)
    frame.heading = heading

    local guild = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    guild:SetPoint("LEFT", heading, "RIGHT", 10, -1)
    guild:SetTextColor(0.8, 0.8, 0.8)
    frame.guild = guild

    local cog = Skin.IconButton(frame, 20, COG, function()
        Skin.Sound()
        UI.SetView(currentView == "settings" and lastPage or "settings")
    end)
    cog:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -30)
    Skin.Tip(cog, "Settings", "Click again to go back to the page you were on.", "ANCHOR_BOTTOMLEFT")
    frame.cog = cog

    local crew = CreateFrame("Button", nil, frame)
    crew:SetSize(150, 20)
    crew:SetPoint("RIGHT", cog, "LEFT", -12, 0)
    local crewText = crew:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    crewText:SetPoint("RIGHT", crew, "RIGHT", 0, 0)
    crewText:SetJustifyH("RIGHT")
    crewText:SetTextColor(0.8, 0.8, 0.8)
    frame.crew = crew
    frame.crewText = crewText
    crew:SetScript("OnEnter", CrewTooltip)
    crew:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Content area: every page fills `body`.
    local ground = Skin.Ground(frame)
    ground:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, CONTENT_TOP)
    ground:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)

    local body = CreateFrame("Frame", nil, frame)
    body:SetPoint("TOPLEFT", ground, "TOPLEFT", 14, -10)
    body:SetPoint("BOTTOMRIGHT", ground, "BOTTOMRIGHT", -14, 10)

    frame.views = {
        feed = ns.FeedUI.Build(body),
        roster = ns.RosterUI.Build(body),
        crafting = ns.CraftUI.Build(body),
        trophies = ns.TrophyUI.Build(body, 0, 0),
        settings = ns.SettingsUI.Build(body, 0, 0),
    }

    frame.tabs = Skin.BottomTabs(frame, TABS, function(key) UI.SetView(key) end)

    frame:SetScript("OnShow", function() UI.SetView(currentView) end)
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------

function UI.ApplyScale()
    if frame then frame:SetScale(ns.settings.scale or 1) end
    ns.ProfileUI.ApplyScale() -- the profile window is the same size as this one
end

-- "feed", "roster", "crafting", "trophies" or "settings". ("crew" was the roster's name
-- until 0.6.)
function UI.SetView(name)
    if name == "crew" then name = "roster" end
    if name == "craft" then name = "crafting" end
    if not frame or not frame.views[name] then return end
    currentView = name
    if name ~= "settings" then lastPage = name end
    for key, view in pairs(frame.views) do view:SetShown(key == name) end
    frame.tabs:Select(name)
    if name == "settings" then frame.cog:LockHighlight() else frame.cog:UnlockHighlight() end
    UI.Refresh()
    if name == "roster" then ns.RosterUI.Refresh() end
    if name == "crafting" then ns.CraftUI.Refresh() end
    if name == "trophies" then ns.TrophyUI.Refresh() end
    if name == "settings" then ns.SettingsUI.Refresh() end
end

-- Only tales on screen count as read: this window's feed, or the guild window's tab.
function UI.IsFeedShown()
    if ns.GuildTab and ns.GuildTab.IsShown() then return true end
    return frame ~= nil and frame:IsShown() and currentView == "feed"
end

function UI.IsShown()
    return frame ~= nil and frame:IsShown()
end

function UI.Show()
    if not frame then Build() end
    if frame:IsShown() then UI.Refresh() else frame:Show() end
end

-- Shows the window in front of the others (the profile window, say, which sent for it).
function UI.Front()
    UI.Show()
    if frame.Raise then frame:Raise() end
end

function UI.Toggle()
    if not frame then Build() end
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

ns.Comms.OnPeersChanged(function() UI.Refresh() end)
ns.On("PLAYER_GUILD_UPDATE", function() UI.Refresh() end)
ns.On("GUILD_ROSTER_UPDATE", function() UI.Refresh() end)
