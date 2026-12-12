-- A Guild Tales tab on the Guild & Communities window, near the bottom of its right edge
-- (apart from Blizzard's tabs). It shows the latest tales and the crew online, with a button that opens
-- the full Daily Catch.
--
-- Blizzard_Communities loads the first time that window opens, so the tab is attached
-- then. The panel lies over the chat area rather than swapping Blizzard's views, and
-- steps aside whenever Blizzard changes view, club or closes the window.
local ADDON, ns = ...

local GuildTab = {}
ns.GuildTab = GuildTab

local Skin = ns.Skin

-- Where the panel sits on the Guild & Communities window. Tweak these if it overlaps
-- the window's border or leaves a gap.
local LEFT_GAP = 6       -- from the community list (its scroll bar included)
local RIGHT_INSET = 6    -- from the window's right edge
local BOTTOM_INSET = 5   -- from the window's bottom edge
local TAB_BOTTOM = 24    -- the tab's bottom edge above the window's bottom edge

local PAD = 10
local HEADER_H = 34

local BLIZZARD_TABS = { "ChatTab", "RosterTab", "GuildBenefitsTab", "GuildInfoTab" }
-- Which Blizzard tab is lit for each COMMUNITIES_FRAME_DISPLAY_MODES entry.
local MODE_TABS = {
    CHAT = "ChatTab",
    ROSTER = "RosterTab",
    GUILD_BENEFITS = "GuildBenefitsTab",
    GUILD_INFO = "GuildInfoTab",
}

-- Blizzard's own content under the panel (chat, its scroll bar and input box, member
-- list...) draws above any frame level the panel can take, so it is hidden while the
-- panel is up. These names back up COMMUNITIES_FRAME_DISPLAY_MODES on clients that
-- lack it or name things differently.
local CONTENT_KEYS = {
    "Chat", "ChatEditBox", "MemberList", "StreamDropdown", "StreamDropDownMenu",
    "AddToChatButton", "CommunitiesControlFrame", "GuildMemberListDropdown",
    "GuildMemberListDropDownMenu", "VoiceChatHeadset", "InviteButton",
    "GuildBenefitsFrame", "GuildDetailsFrame", "GuildMemberDetailFrame",
}

local tab, panel
local hidden = {} -- [frame] = its key on CommunitiesFrame, while the panel hides it
local visible = {}
local inside = {} -- [tale] = true for a tale listed under its opened bundle
local ticker

local function Communities()
    return _G.CommunitiesFrame
end

-- True when the club picked on the left is the player's guild.
local function GuildSelected(cf)
    local getInfo = C_Club and C_Club.GetClubInfo
    local guildType = Enum and Enum.ClubType and Enum.ClubType.Guild
    if not (getInfo and guildType and cf.GetSelectedClubId) then return ns.InGuild() end
    local okId, clubId = pcall(cf.GetSelectedClubId, cf)
    if not okId or not clubId then return false end
    local ok, info = pcall(getInfo, clubId)
    return ok and type(info) == "table" and info.clubType == guildType
end

---------------------------------------------------------------------------
-- Selecting and deselecting
---------------------------------------------------------------------------

local function UncheckBlizzardTabs(cf)
    for _, key in ipairs(BLIZZARD_TABS) do
        if cf[key] and cf[key].SetChecked then cf[key]:SetChecked(false) end
    end
end

-- Lights the Blizzard tab for the view Blizzard is showing, as Blizzard would.
local function RestoreBlizzardTabs(cf)
    local modes = _G.COMMUNITIES_FRAME_DISPLAY_MODES
    local current = cf.displayMode
    if cf.GetDisplayMode then
        local ok, mode = pcall(cf.GetDisplayMode, cf)
        if ok then current = mode end
    end
    if type(modes) ~= "table" or current == nil then return end
    for mode, key in pairs(MODE_TABS) do
        if cf[key] and cf[key].SetChecked then cf[key]:SetChecked(modes[mode] == current) end
    end
end

-- True when the frame's centre lies inside the panel, so window chrome and the
-- community list on the left are never touched.
local function UnderPanel(frame)
    local x, y = frame:GetCenter()
    local left, right, top, bottom = panel:GetLeft(), panel:GetRight(), panel:GetTop(), panel:GetBottom()
    if not (x and y and left and right and top and bottom) then return nil end
    return x >= left and x <= right and y >= bottom and y <= top
end

-- Keys of every frame Blizzard's view switching shows or hides, and of those the
-- current view shows.
local function ModeKeys(cf)
    local managed, current = {}, {}
    local modes = _G.COMMUNITIES_FRAME_DISPLAY_MODES
    if type(modes) ~= "table" then return managed, current end
    local mode = cf.displayMode
    if cf.GetDisplayMode then
        local ok, value = pcall(cf.GetDisplayMode, cf)
        if ok then mode = value end
    end
    for _, list in pairs(modes) do
        if type(list) == "table" then
            for _, key in ipairs(list) do
                managed[key] = true
                if list == mode then current[key] = true end
            end
        end
    end
    return managed, current
end

-- Hides whatever Blizzard shows under the panel. Safe to call again: anything Blizzard
-- has shown since is caught too.
local function HideContent(cf)
    local managed = ModeKeys(cf)
    local seen = {}
    local function Consider(key, known)
        local frame = type(key) == "string" and cf[key]
        if not frame or seen[frame] or frame == panel or frame == tab then return end
        seen[frame] = true
        if type(frame) ~= "table" or not frame.IsShown or not frame:IsShown() then return end
        local under = UnderPanel(frame)
        if under == false or (under == nil and not known) then return end
        if frame.HasFocus and frame:HasFocus() then frame:ClearFocus() end
        frame:Hide()
        hidden[frame] = key
    end
    for _, key in ipairs(CONTENT_KEYS) do Consider(key, true) end
    for key in pairs(managed) do Consider(key, false) end
end

-- `byBlizzard` is true when Blizzard just switched views itself: then only frames the
-- new view uses (or that view switching never touches) come back.
local function RestoreContent(byBlizzard)
    local managed, current = ModeKeys(Communities())
    for frame, key in pairs(hidden) do
        if not byBlizzard or current[key] or not managed[key] then frame:Show() end
    end
    wipe(hidden)
end

local function Deselect(byBlizzard)
    if not panel then return end
    tab:SetChecked(false)
    if not panel:IsShown() then return end
    panel:Hide()
    RestoreContent(byBlizzard == true)
    RestoreBlizzardTabs(Communities())
end

-- The community list's scroll bar hangs past the list's right edge, so the panel starts
-- right of whatever sticks out furthest (but not absurdly far).
local function PlaceLeftEdge(cf)
    local list = cf.CommunitiesList
    if not list then return end
    local listRight = list:GetRight()
    local edge = listRight
    local function Consider(frame)
        if type(frame) ~= "table" or not frame.GetRight or not frame:IsShown() then return end
        local right = frame:GetRight()
        if right and edge and right > edge and right <= listRight + 40 then edge = right end
    end
    Consider(list.ScrollBar)
    local scroll = list.ListScrollFrame or list.ScrollBox
    if type(scroll) == "table" then
        Consider(scroll)
        Consider(scroll.ScrollBar)
        Consider(scroll.scrollBar)
    end
    for _, child in ipairs({ list:GetChildren() }) do Consider(child) end
    local extra = (listRight and edge) and (edge - listRight) or 0
    panel:SetPoint("TOPLEFT", list, "TOPRIGHT", extra + LEFT_GAP, 0)
end

local function Select()
    local cf = Communities()
    PlaceLeftEdge(cf)
    panel:Show()
    HideContent(cf)
    UncheckBlizzardTabs(cf)
    tab:SetChecked(true)
    ns.Minimap.ClearUnread()
    GuildTab.Refresh()
end

-- Shows the tab only for the guild and only while Blizzard shows its own tabs (not when
-- the window is minimized). It sits near the bottom of the window's right edge, apart
-- from Blizzard's tabs, so it reads as the addon's and never covers one of theirs.
local function Sync()
    local cf = Communities()
    if not (cf and tab) then return end
    local show = cf.ChatTab and cf.ChatTab:IsShown() and GuildSelected(cf)
    tab:SetShown(show and true or false)
    if not show then
        -- Blizzard is mid-way through its own view switch (minimize, another club):
        -- give back only what its new view uses.
        Deselect(true)
        return
    end

    -- Same distance out from the window's edge as Blizzard's tabs.
    local x = 1
    local left, right = cf.ChatTab:GetLeft(), cf:GetRight()
    if left and right then x = left - right end
    tab:ClearAllPoints()
    tab:SetPoint("BOTTOMLEFT", cf, "BOTTOMRIGHT", x, TAB_BOTTOM)

    -- Blizzard re-lights its tabs and re-shows content on many updates; keep ours on top.
    if panel:IsShown() then
        HideContent(cf)
        UncheckBlizzardTabs(cf)
    end
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

function GuildTab.IsShown()
    return panel ~= nil and panel:IsVisible()
end

function GuildTab.Refresh()
    if not (panel and panel:IsVisible()) then return end

    wipe(visible)
    local feed = ns.db.feed
    for i = 1, #feed do
        -- Members' tales only: the guild window has its own news of who joined and left.
        if ns.Feed.Visible(feed[i], nil) and not ns.Feed.IsGuildNews(feed[i]) then visible[#visible + 1] = feed[i] end
    end
    local shown
    shown, inside = ns.Feed.Bundle(visible, true)
    panel.list:SetItems(shown)

    local crew = #ns.Comms.Peers()
    panel.subtitle:SetText(ns.Members.FeedName() .. "  -  online with Guild Tales: " .. (crew + 1))
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------

local function OpenFullWindow()
    local cf = Communities()
    if cf and cf:IsShown() then
        if HideUIPanel then pcall(HideUIPanel, cf) end
        if cf:IsShown() then cf:Hide() end
    end
    ns.UI.Show()
    ns.UI.SetView("feed")
end

local function BuildTab(cf)
    local ok, button = pcall(CreateFrame, "CheckButton", "GuildTalesCommunitiesTab", cf, "CommunitiesFrameTabTemplate")
    if not ok or not button then
        -- Hand-built copy of the spellbook-style side tab.
        button = CreateFrame("CheckButton", "GuildTalesCommunitiesTab", cf)
        local back = button:CreateTexture(nil, "BACKGROUND")
        back:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
        back:SetSize(64, 64)
        back:SetPoint("TOPLEFT", button, "TOPLEFT", -3, 11)
        button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        button:SetCheckedTexture("Interface\\Buttons\\CheckButtonHilight")
        local checked = button:GetCheckedTexture()
        if checked then checked:SetBlendMode("ADD") end
    end
    local w, h = 32, 32
    if cf.ChatTab then w, h = cf.ChatTab:GetSize() end
    button:SetSize(w > 0 and w or 32, h > 0 and h or 32)

    local icon = button.Icon or button.icon
    if not icon then
        icon = button:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints()
    end
    icon:SetTexture(ns.ICON)

    button:SetScript("OnClick", function(self)
        if panel:IsShown() then self:SetChecked(true) else Select() end
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Guild Tales", 1, 1, 1)
        GameTooltip:AddLine((ns.Members.FeedName()), 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:Hide()
    return button
end

local function BuildPanel(cf)
    local p = Skin.Card(cf)
    -- It lies over Blizzard's own content, so nearly solid.
    Skin.Tint(p, { 0.03, 0.03, 0.05, 0.96 }, Skin.CARD_EDGE)
    p:SetFrameLevel(math.min(cf:GetFrameLevel() + 50, 9000))
    p:EnableMouse(true) -- nothing underneath takes clicks while it's up
    local left = cf.CommunitiesList
    if left then
        p:SetPoint("TOPLEFT", left, "TOPRIGHT", LEFT_GAP, 0)
    else
        p:SetPoint("TOPLEFT", cf, "TOPLEFT", 200, -60)
    end
    p:SetPoint("BOTTOMRIGHT", cf, "BOTTOMRIGHT", -RIGHT_INSET, BOTTOM_INSET)
    p:Hide()

    local logo = Skin.Icon(p, HEADER_H - 4)
    logo:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -PAD)
    logo:SetIcon(ns.ICON)

    local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 8, -1)
    title:SetText("Guild Tales")

    local subtitle = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    subtitle:SetTextColor(0.8, 0.8, 0.8)
    p.subtitle = subtitle

    local open = Skin.Button(p, "Open Guild Tales", nil, 24, OpenFullWindow)
    open:SetPoint("TOPRIGHT", p, "TOPRIGHT", -PAD, -PAD - 3)
    Skin.Tip(open, "Open the full Guild Tales window", "The roster, crafting, trophies and settings live there too.")

    local rule = Skin.Divider(p)
    rule:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -(PAD + HEADER_H + 2))
    rule:SetPoint("TOPRIGHT", p, "TOPRIGHT", -PAD, -(PAD + HEADER_H + 2))

    -- The same rows and scrolling list as the Daily Catch page.
    local list = Skin.List(p, ns.FeedUI.ROW_H, ns.FeedUI.NewRow, function(row, tale)
        ns.FeedUI.FillRow(row, tale, nil, inside[tale])
    end)
    list:SetPoint("TOPLEFT", p, "TOPLEFT", PAD - 4, -(PAD + HEADER_H + 8))
    list:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -(PAD - 4), PAD - 4)
    list.wheel = 2
    list:SetEmptyText("No tales yet. Cast a line!\n\nWhen a guildmate running Guild Tales lands rare loot, levels up, hits a profession milestone or earns a Legacy point, the story shows up here.")
    p.list = list

    p:SetScript("OnShow", function()
        list.offset = 0
        if not ticker and C_Timer and C_Timer.NewTicker then
            ticker = C_Timer.NewTicker(30, GuildTab.Refresh) -- keeps "5m ago" honest
        end
    end)
    p:SetScript("OnHide", function()
        if ticker then
            ticker:Cancel()
            ticker = nil
        end
    end)
    return p
end

-- Hooks a Blizzard method only if this client has it.
local function After(object, method, fn)
    if type(object[method]) == "function" then hooksecurefunc(object, method, fn) end
end

local function Attach()
    local cf = Communities()
    if tab or not (cf and cf.ChatTab) then return end
    tab = BuildTab(cf)
    panel = BuildPanel(cf)

    -- Any view change by Blizzard (a tab, the minimize button, a new club) wins.
    After(cf, "SetDisplayMode", function() Deselect(true); Sync() end)
    After(cf, "UpdateCommunitiesTabs", Sync)
    After(cf, "SelectClub", Sync)
    for _, key in ipairs(BLIZZARD_TABS) do
        if cf[key] then cf[key]:HookScript("OnClick", function() Deselect() end) end
    end
    -- Minimize and maximize rebuild the window: put Blizzard's view back first (PreClick
    -- runs before their OnClick), so it shrinks or grows from its normal state.
    local function BeforeResize() Deselect() end
    local resizers = { cf.MaximizeMinimizeFrame }
    for _, child in ipairs({ cf:GetChildren() }) do
        if child.MinimizeButton or child.MaximizeButton then resizers[#resizers + 1] = child end
    end
    local hooked = {}
    for _, holder in pairs(resizers) do
        for _, key in ipairs({ "MinimizeButton", "MaximizeButton" }) do
            local button = holder[key]
            if button and button.HookScript and not hooked[button] then
                button:HookScript("PreClick", BeforeResize)
                hooked[button] = true
            end
        end
    end

    cf:HookScript("OnShow", Sync)
    cf:HookScript("OnHide", function() Deselect() end)
    Sync()
end

ns.On("ADDON_LOADED", function(name)
    if name == "Blizzard_Communities" then Attach() end
end)

ns.On("PLAYER_LOGIN", function()
    local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if isLoaded and isLoaded("Blizzard_Communities") then Attach() end
end)

ns.Feed.OnChange(function() GuildTab.Refresh() end)
ns.Comms.OnPeersChanged(function() GuildTab.Refresh() end)
ns.On("PLAYER_GUILD_UPDATE", Sync)
