-- The Trophies page: the boards on the left, each showing your place on it; the
-- picked board's ranking on the right, under a strip with your own numbers.
local ADDON, ns = ...

local TrophyUI = {}
ns.TrophyUI = TrophyUI

local Skin = ns.Skin

local LIST_W = 270
local BOARD_H = 44
local RANK_H = 26
local RANK_COLORS = { "|cffffd100", "|cffc7c7cf", "|cffcd7f32" } -- gold, silver, bronze

local PERIODS = {
    { key = "week", label = "This week" },
    { key = "all", label = "All time" },
}

local view
local boards -- the list of boards
local ranks  -- the picked board's ranking
local boardItems = {} -- one per board: { board =, index =, rows =, rank =, mine = }
local picked = 1
local weekly = true

function TrophyUI.Refresh()
    if not view or not view:IsVisible() then return end
    local me = ns.player.name

    -- Every board is ranked, so the list can show your place on each.
    for i, board in ipairs(ns.Stats.BOARDS) do
        local item = boardItems[i]
        if not item then
            item = {}
            boardItems[i] = item
        end
        item.board, item.index = board, i
        item.rows = ns.Stats.Board(board, weekly)
        item.rank, item.mine = nil, nil
        for place, entry in ipairs(item.rows) do
            entry.place = place
            if entry.name == me then item.rank, item.mine = place, entry.value end
        end
    end
    if not boardItems[picked] then picked = 1 end
    boards:SetItems(boardItems)

    local item = boardItems[picked]
    local board, rows = item.board, item.rows
    local thisWeek = weekly and not board.card
    view.title:SetText(board.title)
    view.label:SetText(board.label .. (board.card and "  -  always all time" or ""))
    view.period:Select(thisWeek and "week" or "all")

    local stats = view.stats
    stats[1].value:SetText(item.rank and ("#" .. item.rank) or "|cff808080-|r")
    stats[2].value:SetText(item.mine or 0)
    stats[2].caption:SetText("your " .. board.label:lower())
    stats[3].value:SetText(#rows)

    ranks:SetEmptyText(thisWeek and "Nobody is on this board yet this week." or "Nobody is on this board yet.")
    ranks:SetItems(rows)
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local function NewBoardRow(parent)
    local row = CreateFrame("Button", nil, parent)
    Skin.RowHighlight(row)
    local pick = row:CreateTexture(nil, "BACKGROUND")
    pick:SetAllPoints()
    pick:SetColorTexture(1, 0.82, 0, 0.16)
    row.pick = pick
    local icon = Skin.Icon(row, 32)
    icon:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.icon = icon
    local rank = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    rank:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.rank = rank
    local title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 9, -2)
    title:SetPoint("RIGHT", rank, "LEFT", -6, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    row.title = title
    local label = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    label:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 9, 3)
    label:SetPoint("RIGHT", rank, "LEFT", -6, 0)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    row.label = label
    row:SetScript("OnClick", function(self)
        if not self.index or self.index == picked then return end
        Skin.Sound()
        picked = self.index
        ranks.offset = 0
        TrophyUI.Refresh()
    end)
    return row
end

local function FillBoardRow(row, item)
    row.index = item.index
    row.icon:SetIcon(item.board.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    row.title:SetText(item.board.title)
    row.label:SetText(item.board.label)
    row.rank:SetText(item.rank and ((RANK_COLORS[item.rank] or "|cffffffff") .. "#" .. item.rank .. "|r") or "")
    row.pick:SetShown(item.index == picked)
end

local function NewRankRow(parent, index)
    local row = CreateFrame("Button", nil, parent)
    if index % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.03)
    end
    -- Click for the member's profile, right-click for the member menu.
    Skin.RowHighlight(row)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        if not self.who then return end
        if button == "RightButton" then
            ns.MemberMenu.Show(self, self.who)
        else
            Skin.Sound()
            ns.ProfileUI.Show(self.who)
        end
    end)
    local me = row:CreateTexture(nil, "BORDER")
    me:SetAllPoints()
    me:SetColorTexture(1, 0.82, 0, 0.14)
    row.me = me
    local rank = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    rank:SetPoint("LEFT", row, "LEFT", 10, 0)
    rank:SetWidth(30)
    rank:SetJustifyH("LEFT")
    row.rank = rank
    local value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    value:SetPoint("RIGHT", row, "RIGHT", -10, 0)
    row.value = value
    local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    name:SetPoint("LEFT", rank, "RIGHT", 6, 0)
    name:SetPoint("RIGHT", value, "LEFT", -8, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    row.name = name
    return row
end

local function FillRankRow(row, entry)
    row.who = entry.name
    row.rank:SetText((RANK_COLORS[entry.place] or "|cff808080") .. entry.place .. "|r")
    row.name:SetText("|c" .. ns.ClassHex(entry.class) .. entry.name .. "|r")
    row.value:SetText(entry.value)
    row.me:SetShown(entry.name == ns.player.name)
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------

-- `parent` is the window's content area; the page fills it.
function TrophyUI.Build(parent)
    view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints(parent)
    view:Hide()

    local tabs = Skin.PageTabs(view)
    tabs:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
    tabs:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
    tabs:SetTabs({ { key = "boards", label = "Boards" } })

    local period = Skin.Segmented(view, PERIODS, function(key)
        weekly = key == "week"
        ranks.offset = 0
        TrophyUI.Refresh()
    end)
    period:SetPoint("BOTTOMRIGHT", tabs, "BOTTOMRIGHT", 0, 3)
    view.period = period

    local boardsCard = Skin.Card(view)
    boardsCard:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 0, -8)
    boardsCard:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", 0, 0)
    boardsCard:SetWidth(LIST_W)
    boards = Skin.List(boardsCard, BOARD_H, NewBoardRow, FillBoardRow)
    boards:SetPoint("TOPLEFT", boardsCard, "TOPLEFT", 4, -5)
    boards:SetPoint("BOTTOMRIGHT", boardsCard, "BOTTOMRIGHT", -3, 5)

    local title = view:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", LIST_W + 14, -14)
    view.title = title
    local label = view:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", title, "RIGHT", 10, -1)
    label:SetTextColor(0.8, 0.8, 0.8)
    view.label = label

    local strip = Skin.StatStrip(view, { "your place", "your count", "members on the board" })
    strip:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", LIST_W + 10, -40)
    strip:SetPoint("TOPRIGHT", tabs, "BOTTOMRIGHT", 0, -40)
    view.stats = strip.stats

    local ranksCard = Skin.Card(view)
    ranksCard:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", 0, -8)
    ranksCard:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
    ranks = Skin.List(ranksCard, RANK_H, NewRankRow, FillRankRow)
    ranks:SetPoint("TOPLEFT", ranksCard, "TOPLEFT", 5, -5)
    ranks:SetPoint("BOTTOMRIGHT", ranksCard, "BOTTOMRIGHT", -5, 5)

    view:SetScript("OnShow", TrophyUI.Refresh)
    return view
end

ns.Stats.OnChange(function() TrophyUI.Refresh() end)
ns.Crew.OnChange(function() TrophyUI.Refresh() end)
