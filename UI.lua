-- The Daily Catch window.
local ADDON, ns = ...

local UI = {}
ns.UI = UI

local Skin = ns.Skin

local WIDTH = 470
local PAD = 12
local HEADER_H = 44
local CHIP_H = 22
local ROW_H = 44
local NUM_ROWS = 8
local FOOTER_H = 22
local LIST_H = NUM_ROWS * ROW_H
local HEIGHT = PAD + HEADER_H + 10 + CHIP_H + 8 + LIST_H + 8 + FOOTER_H + PAD

local FILTERS = {
    { label = "All" },
    { label = "Loot", kind = "loot" },
    { label = "Levels", kind = "level" },
    { label = "Professions", kind = "prof" },
    { label = "Legacy", kind = "legacy" },
}

local frame
local rows = {}
local chips = {}
local visible = {}
local offset = 0
local filterKind = nil
local ticker
local currentView = "feed"
local viewTabs = {}

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local function RowEnter(row)
    local tale = row.tale
    if not tale then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    local shown = false
    if tale.kind == "loot" and tale.item then
        shown = pcall(GameTooltip.SetHyperlink, GameTooltip, tale.item)
    end
    if not shown then
        GameTooltip:SetText(tale.who, 1, 1, 1)
        GameTooltip:AddLine(ns.Feed.Describe(tale), 1, 0.82, 0, true)
    end
    GameTooltip:AddLine(date("%A %H:%M", tale.t or 0), 0.6, 0.6, 0.6)
    if type(tale.cheers) == "table" and #tale.cheers > 0 then
        GameTooltip:AddLine("Nice catch from " .. table.concat(tale.cheers, ", "), 0.31, 0.76, 0.97, true)
    end
    if tale.test then GameTooltip:AddLine("A test tale: it goes away at your next reload.", 0.5, 0.5, 0.5, true) end
    GameTooltip:AddLine(ns.Mod.IsOfficer() and not tale.sample and not tale.test and "Right-click to remove for everyone" or "Right-click to remove", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local function RowLeave()
    GameTooltip:Hide()
end

-- Right-click a tale to take it out of your feed, for good. Officers take it out of
-- everyone's feed instead.
local function AskRemove(tale)
    local officer = ns.Mod.IsOfficer() and not tale.sample and not tale.test
    if not (StaticPopupDialogs and StaticPopup_Show) then
        if officer then ns.Mod.RemoveTale(tale) else ns.Feed.Remove(tale.id) end
        return
    end
    if officer then
        if not StaticPopupDialogs.FISHTALES_MOD_REMOVE_TALE then
            StaticPopupDialogs.FISHTALES_MOD_REMOVE_TALE = {
                text = "Remove this tale for the whole guild?\n\n%s\n\nEveryone's Fish Tales drops it and won't take it back. The moderation log (/ft mod log) records that you did it.",
                button1 = "Remove for everyone",
                button2 = CANCEL or "Cancel",
                OnAccept = function(_, t) ns.Mod.RemoveTale(t) end,
                timeout = 0,
                whileDead = true,
                hideOnEscape = true,
            }
        end
        StaticPopup_Show("FISHTALES_MOD_REMOVE_TALE", ns.Feed.Line(tale), nil, tale)
        return
    end
    if not StaticPopupDialogs.FISHTALES_REMOVE_TALE then
        StaticPopupDialogs.FISHTALES_REMOVE_TALE = {
            text = "Remove this tale from your Daily Catch?\n\n%s\n\nIt won't come back when you sync. Guildmates keep their own copy.",
            button1 = YES or "Yes",
            button2 = NO or "No",
            OnAccept = function(_, id) ns.Feed.Remove(id) end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
        }
    end
    StaticPopup_Show("FISHTALES_REMOVE_TALE", ns.Feed.Line(tale), nil, tale.id)
end

-- Shift-click a loot tale to put the item link in an open chat box.
local function RowClick(row, button)
    local tale = row.tale
    if not tale then return end
    if button == "RightButton" then
        if tale.id then AskRemove(tale) end
        return
    end
    if not (tale.kind == "loot" and IsShiftKeyDown and IsShiftKeyDown()) then return end
    local link = ns.Feed.ItemLink(tale)
    if ChatFrameUtil and ChatFrameUtil.InsertLink then
        pcall(ChatFrameUtil.InsertLink, link)
    elseif ChatEdit_InsertLink then
        pcall(ChatEdit_InsertLink, link)
    end
end

local function NewRow(parent, index)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -8, -(index - 1) * ROW_H)

    if index % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.03)
    end

    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(0.31, 0.76, 0.97, 0.10)

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(34, 34)
    icon:SetPoint("LEFT", row, "LEFT", 5, 0)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.icon = icon

    -- "Nice catch!" on other people's tales.
    local cheer = Skin.NewChip(row, "Nice catch!", function()
        if row.tale then ns.Comms.Cheer(row.tale) end
    end)
    cheer:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.cheer = cheer

    local line = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    line:SetPoint("TOPLEFT", icon, "TOPRIGHT", 9, -2)
    line:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    line:SetJustifyH("LEFT")
    line:SetWordWrap(false)
    row.line = line

    local when = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    when:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 9, 3)
    when:SetJustifyH("LEFT")
    row.when = when

    row:SetScript("OnEnter", RowEnter)
    row:SetScript("OnLeave", RowLeave)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", RowClick)
    return row
end

local function FillRow(row, tale)
    row.tale = tale
    row.icon:SetTexture(ns.Feed.Icon(tale))
    row.line:SetText(ns.Feed.Line(tale))

    local when = ns.Feed.Ago(tale.t)
    if tale.own then when = when .. "  -  you" end
    if tale.test then when = when .. "  -  test" end
    local cheers = type(tale.cheers) == "table" and #tale.cheers or 0
    if cheers > 0 then
        when = when .. "  -  " .. cheers .. (cheers == 1 and " nice catch" or " nice catches")
    end
    row.when:SetText(when)

    if tale.own then
        row.cheer:Hide()
        row.line:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    else
        local done = ns.Feed.HasCheered(tale, ns.player.name)
        row.cheer:SetLabel(done and "Cheered" or "Nice catch!")
        row.cheer:SetMuted(done)
        row.cheer:Show()
        row.line:SetPoint("RIGHT", row.cheer, "LEFT", -8, 0)
    end
    row:Show()
end

-- Shared with the Fish Tales tab on the Guild & Communities window.
UI.ROW_H = ROW_H
UI.NewRow = NewRow
UI.FillRow = FillRow

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

local function LootLabel()
    return "Loot: " .. ((ns.settings.minLoot or 3) >= 4 and "Epic+" or "Rare+")
end

local function ChatLabel()
    return "Chat: " .. (ns.settings.chat and "On" or "Off")
end

local function ToastLabel()
    return "Toasts: " .. (ns.settings.toasts and "On" or "Off")
end

function UI.Refresh()
    if not frame or not frame:IsShown() then return end
    for name, tab in pairs(viewTabs) do tab:SetOn(name == currentView) end

    wipe(visible)
    local feed = ns.db.feed
    for i = 1, #feed do
        if ns.Feed.Visible(feed[i], filterKind) then visible[#visible + 1] = feed[i] end
    end

    local maxOffset = math.max(0, #visible - NUM_ROWS)
    if offset > maxOffset then offset = maxOffset end
    if offset < 0 then offset = 0 end

    for i = 1, NUM_ROWS do
        local tale = visible[i + offset]
        if tale then
            FillRow(rows[i], tale)
        else
            rows[i].tale = nil
            rows[i]:Hide()
        end
    end

    frame.empty:SetShown(#visible == 0)

    -- Scroll thumb: only when there's more than a page.
    if maxOffset > 0 then
        local thumbH = math.max(24, LIST_H * NUM_ROWS / #visible)
        local y = (LIST_H - thumbH) * offset / maxOffset
        frame.thumb:ClearAllPoints()
        frame.thumb:SetPoint("TOPRIGHT", frame.list, "TOPRIGHT", 0, -y)
        frame.thumb:SetSize(3, thumbH)
        frame.thumb:Show()
        frame.track:Show()
    else
        frame.thumb:Hide()
        frame.track:Hide()
    end

    local guild = ns.GuildName()
    frame.subtitle:SetText(guild or "No guild")

    local crew = #ns.Comms.Peers()
    if not guild then
        frame.crew:SetText("Join a guild to share tales")
    elseif crew == 0 then
        frame.crew:SetText("Crew online: just you")
    else
        frame.crew:SetText("Crew online: " .. (crew + 1))
    end

    for _, chip in ipairs(chips) do chip:SetOn(chip.kind == filterKind) end
    frame.lootChip:SetLabel(LootLabel())
    frame.chatChip:SetLabel(ChatLabel())
    frame.toastChip:SetLabel(ToastLabel())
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

local function Build()
    frame = Skin.NewPanel("Frame", "FishTalesFrame", UIParent)
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    Skin.Tint(frame, Skin.BG, Skin.BORDER)
    frame:SetScale(ns.settings.scale or 1)
    frame:Hide()

    local saved = ns.db.window
    if type(saved) == "table" and saved.point then
        frame:SetPoint(saved.point, UIParent, saved.relativePoint or saved.point, saved.x or 0, saved.y or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end

    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)
    tinsert(UISpecialFrames, "FishTalesFrame") -- Escape closes it

    -- Header
    local logo = frame:CreateTexture(nil, "ARTWORK")
    logo:SetSize(40, 40)
    logo:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -PAD)
    logo:SetTexture("Interface\\Icons\\Trade_Fishing")
    logo:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 10, -4)
    title:SetText("Fish Tales")

    local subtitle = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    subtitle:SetTextColor(0.31, 0.76, 0.97)
    frame.subtitle = subtitle

    local okClose, close = pcall(CreateFrame, "Button", nil, frame, "UIPanelCloseButton")
    if okClose and close then
        close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -2)
        close:SetScript("OnClick", function() frame:Hide() end)
    end

    local rule = frame:CreateTexture(nil, "ARTWORK")
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -(PAD + HEADER_H + 4))
    rule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -(PAD + HEADER_H + 4))
    rule:SetColorTexture(Skin.BORDER[1], Skin.BORDER[2], Skin.BORDER[3], 0.5)

    -- The views, and a tab for each along the top right.
    local chipY = -(PAD + HEADER_H + 10)
    local feedView = CreateFrame("Frame", nil, frame)
    feedView:SetAllPoints(frame)
    frame.views = {
        feed = feedView,
        crew = ns.CrewUI.Build(frame, chipY, PAD),
        trophies = ns.TrophyUI.Build(frame, chipY, PAD),
        settings = ns.SettingsUI.Build(frame, chipY, PAD),
    }

    local rightOf
    for _, tab in ipairs({ { "settings", "Settings" }, { "trophies", "Trophies" }, { "crew", "Crew" }, { "feed", "Catch" } }) do
        local name = tab[1]
        local chip = Skin.NewChip(frame, tab[2], function() UI.SetView(name) end)
        if rightOf then
            chip:SetPoint("RIGHT", rightOf, "LEFT", -5, 0)
        else
            chip:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -34, -(PAD + 16))
        end
        rightOf = chip
        viewTabs[name] = chip
    end

    -- Filter chips
    local previous
    for _, filter in ipairs(FILTERS) do
        local chip = Skin.NewChip(feedView, filter.label, function()
            filterKind = filter.kind
            offset = 0
            UI.Refresh()
        end)
        chip.kind = filter.kind
        if previous then
            chip:SetPoint("LEFT", previous, "RIGHT", 6, 0)
        else
            chip:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, chipY)
        end
        previous = chip
        chips[#chips + 1] = chip
    end

    -- List
    local list = CreateFrame("Frame", nil, feedView)
    list:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, chipY - CHIP_H - 8)
    list:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, chipY - CHIP_H - 8)
    list:SetHeight(LIST_H)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * 2
        UI.Refresh()
    end)
    frame.list = list

    for i = 1, NUM_ROWS do rows[i] = NewRow(list, i) end

    local track = list:CreateTexture(nil, "BACKGROUND")
    track:SetWidth(3)
    track:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, 0)
    track:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 0, 0)
    track:SetColorTexture(1, 1, 1, 0.06)
    frame.track = track

    local thumb = list:CreateTexture(nil, "ARTWORK")
    thumb:SetColorTexture(Skin.BORDER[1], Skin.BORDER[2], Skin.BORDER[3], 0.9)
    frame.thumb = thumb

    local empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("CENTER", list, "CENTER", 0, 10)
    empty:SetWidth(WIDTH - 2 * PAD - 70)
    empty:SetJustifyH("CENTER")
    empty:SetText("No tales yet. Cast a line!\n\nWhen you or a guildmate running Fish Tales lands rare loot, levels up, hits a profession milestone or earns a Legacy point, the story shows up here.")
    frame.empty = empty

    -- Footer
    local crew = CreateFrame("Button", nil, feedView)
    crew:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD, PAD)
    crew:SetSize(150, FOOTER_H)
    local crewText = crew:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    crewText:SetPoint("LEFT")
    crewText:SetJustifyH("LEFT")
    frame.crew = crewText
    crew:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText("Crew with Fish Tales", 1, 0.82, 0)
        local peers = ns.Comms.Peers()
        if #peers == 0 then
            GameTooltip:AddLine("Nobody else yet. Only guildmates running the addon show up in the feed.", 1, 1, 1, true)
        end
        for i = 1, math.min(#peers, 25) do
            GameTooltip:AddDoubleLine(peers[i].name, "v" .. peers[i].version, 1, 1, 1, 0.6, 0.6, 0.6)
        end
        GameTooltip:Show()
    end)
    crew:SetScript("OnLeave", RowLeave)

    local lootChip = Skin.NewChip(feedView, LootLabel(), function()
        ns.settings.minLoot = (ns.settings.minLoot or 3) >= 4 and 3 or 4
        offset = 0
        UI.Refresh()
    end)
    lootChip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD, PAD)
    frame.lootChip = lootChip

    local toastChip = Skin.NewChip(feedView, ToastLabel(), function()
        ns.settings.toasts = not ns.settings.toasts
        UI.Refresh()
    end)
    toastChip:SetPoint("RIGHT", lootChip, "LEFT", -6, 0)
    frame.toastChip = toastChip

    local chatChip = Skin.NewChip(feedView, ChatLabel(), function()
        ns.settings.chat = not ns.settings.chat
        UI.Refresh()
    end)
    chatChip:SetPoint("RIGHT", toastChip, "LEFT", -6, 0)
    frame.chatChip = chatChip

    frame:SetScript("OnShow", function()
        offset = 0
        if currentView == "feed" then ns.Minimap.ClearUnread() end
        UI.Refresh()
        -- Keeps the "5m ago" labels honest while the window sits open.
        if not ticker and C_Timer and C_Timer.NewTicker then
            ticker = C_Timer.NewTicker(30, UI.Refresh)
        end
    end)
    frame:SetScript("OnHide", function()
        if ticker then
            ticker:Cancel()
            ticker = nil
        end
    end)
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------

function UI.ApplyScale()
    if frame then frame:SetScale(ns.settings.scale or 1) end
end

-- "feed", "crew", "trophies" or "settings".
function UI.SetView(name)
    if not frame or not frame.views[name] then return end
    currentView = name
    for key, view in pairs(frame.views) do view:SetShown(key == name) end
    if name == "feed" then ns.Minimap.ClearUnread() end
    UI.Refresh()
    if name == "crew" then ns.CrewUI.Refresh() end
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

function UI.Toggle()
    if not frame then Build() end
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

ns.Feed.OnChange(function() UI.Refresh() end)
ns.Comms.OnPeersChanged(function() UI.Refresh() end)
ns.On("PLAYER_GUILD_UPDATE", function() UI.Refresh() end)
ns.On("GUILD_ROSTER_UPDATE", function() UI.Refresh() end)
