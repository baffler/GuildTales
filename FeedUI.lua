-- The Daily Catch page: the guild's tales, newest first. Its rows are shared with the
-- Fish Tales tab on the Guild & Communities window.
local ADDON, ns = ...

local FeedUI = {}
ns.FeedUI = FeedUI

local Skin = ns.Skin

local ROW_H = 44

local KINDS = {
    { label = "All" },
    { label = "Loot", key = "loot" },
    { label = "Levels", key = "level" },
    { label = "Professions", key = "prof" },
    { label = "Legacy", key = "legacy" },
}
local LOOT = {
    { label = "Rare and better", key = 3 },
    { label = "Epic and better", key = 4 },
}

local view, list
local visible = {}
local filterKind = nil
local ticker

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

-- A row for one tale. Whoever makes it sets its height and anchors it.
local function NewRow(parent, index)
    local row = CreateFrame("Button", nil, parent)

    if index % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.03)
    end
    Skin.RowHighlight(row)

    local icon = Skin.Icon(row, 34)
    icon:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.icon = icon

    -- "Nice catch!" on other people's tales.
    local cheer = Skin.NewChip(row, "Nice catch!", function()
        if row.tale then ns.Comms.Cheer(row.tale) end
    end)
    cheer:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.cheer = cheer

    local line = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    line:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
    line:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    line:SetJustifyH("LEFT")
    line:SetWordWrap(false)
    row.line = line

    local when = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    when:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 10, 3)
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
    row.icon:SetIcon(ns.Feed.Icon(tale))
    -- Loot gets its quality colour around the icon, as in your bags.
    local quality = tale.kind == "loot" and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[tale.q or 1]
    if quality then
        row.icon:SetEdge(quality.r, quality.g, quality.b)
    else
        row.icon:SetEdge()
    end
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
        row.line:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    else
        local done = ns.Feed.HasCheered(tale, ns.player.name)
        row.cheer:SetLabel(done and "Cheered" or "Nice catch!")
        row.cheer:SetMuted(done)
        row.cheer:Show()
        row.line:SetPoint("RIGHT", row.cheer, "LEFT", -8, 0)
    end
    row:Show()
end

FeedUI.ROW_H = ROW_H
FeedUI.NewRow = NewRow
FeedUI.FillRow = FillRow

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

function FeedUI.Refresh()
    if not view or not view:IsVisible() then return end

    wipe(visible)
    local feed = ns.db.feed
    for i = 1, #feed do
        if ns.Feed.Visible(feed[i], filterKind) then visible[#visible + 1] = feed[i] end
    end
    list:SetItems(visible)

    view.kinds:Select(filterKind)
    view.loot:Select((ns.settings.minLoot or 3) >= 4 and 4 or 3)
    view.count:SetText(#visible == 1 and "1 tale" or (#visible .. " tales"))
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------

-- Fills `parent`, the window's content area.
function FeedUI.Build(parent)
    view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints(parent)
    view:Hide()

    local tabs = Skin.PageTabs(view)
    tabs:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
    tabs:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
    tabs:SetTabs({ { key = "feed", label = "Feed" } })

    local kinds = Skin.Segmented(view, KINDS, function(kind)
        filterKind = kind
        list.offset = 0
        FeedUI.Refresh()
    end)
    kinds:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 0, -8)
    view.kinds = kinds

    local loot = Skin.Segmented(view, LOOT, function(quality)
        ns.settings.minLoot = quality
        list.offset = 0
        FeedUI.Refresh()
    end)
    loot:SetPoint("TOPRIGHT", tabs, "BOTTOMRIGHT", 0, -8)
    view.loot = loot
    local lootLabel = view:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    lootLabel:SetPoint("RIGHT", loot, "LEFT", -8, 0)
    lootLabel:SetText("Loot shown")

    -- At the right end of the tab strip, clear of the stone's corner ornaments.
    local count = view:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    count:SetPoint("RIGHT", tabs, "RIGHT", -2, 0)
    view.count = count

    local card = Skin.Card(view)
    card:SetPoint("TOPLEFT", kinds, "BOTTOMLEFT", 0, -8)
    card:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)

    list = Skin.List(card, ROW_H, NewRow, FillRow)
    list:SetPoint("TOPLEFT", card, "TOPLEFT", 5, -5)
    list:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -5, 5)
    list.wheel = 2
    list:SetEmptyText("No tales yet. Cast a line!\n\nWhen you or a guildmate running Fish Tales lands rare loot, levels up, hits a profession milestone or earns a Legacy point, the story shows up here.")

    view:SetScript("OnShow", function()
        list.offset = 0
        ns.Minimap.ClearUnread()
        FeedUI.Refresh()
        -- Keeps the "5m ago" labels honest while the page sits open.
        if not ticker and C_Timer and C_Timer.NewTicker then
            ticker = C_Timer.NewTicker(30, FeedUI.Refresh)
        end
    end)
    view:SetScript("OnHide", function()
        if ticker then
            ticker:Cancel()
            ticker = nil
        end
    end)
    return view
end

ns.Feed.OnChange(function() FeedUI.Refresh() end)
