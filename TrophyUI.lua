-- The Trophies tab: pick a board on the left, see the ranking on the right.
local ADDON, ns = ...

local TrophyUI = {}
ns.TrophyUI = TrophyUI

local Skin = ns.Skin

local LIST_W = 168
local BOARD_H = 36
local RANK_H = 24
local NUM_RANKS = 13
local RANK_COLORS = { "|cffffd100", "|cffc7c7cf", "|cffcd7f32" } -- gold, silver, bronze

local view
local boardRows = {}
local rankRows = {}
local picked = 1
local weekly = true
local offset = 0

function TrophyUI.Refresh()
    if not view or not view:IsShown() then return end
    local board = ns.Stats.BOARDS[picked]
    for i, row in ipairs(boardRows) do row.pick:SetShown(i == picked) end

    view.title:SetText(board.title)
    view.label:SetText(board.label .. (board.card and "  -  always all time" or ""))
    view.weekChip:SetOn(weekly and not board.card)
    view.allChip:SetOn(not weekly or board.card)

    local rows = ns.Stats.Board(board, weekly)
    local maxOffset = math.max(0, #rows - NUM_RANKS)
    if offset > maxOffset then offset = maxOffset end
    if offset < 0 then offset = 0 end
    for i = 1, NUM_RANKS do
        local row, entry = rankRows[i], rows[i + offset]
        if entry then
            local rank = i + offset
            row.rank:SetText((RANK_COLORS[rank] or "|cff808080") .. rank .. "|r")
            row.name:SetText("|c" .. ns.ClassHex(entry.class) .. entry.name .. "|r")
            row.value:SetText(entry.value)
            row.me:SetShown(entry.name == ns.player.name)
            row:Show()
        else
            row:Hide()
        end
    end
    view.empty:SetShown(#rows == 0)
    if #rows == 0 then
        view.empty:SetText(weekly and not board.card and "Nobody is on this board yet this week." or "Nobody is on this board yet.")
    end
end

local function NewBoardRow(parent, index, board)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(BOARD_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * BOARD_H)
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -(index - 1) * BOARD_H)
    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(0.31, 0.76, 0.97, 0.10)
    local pick = row:CreateTexture(nil, "BACKGROUND")
    pick:SetAllPoints()
    pick:SetColorTexture(0.72, 0.58, 0.34, 0.22)
    row.pick = pick
    local title = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -5)
    title:SetText(board.title)
    local label = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    label:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    label:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    label:SetText(board.label)
    row:SetScript("OnClick", function()
        picked = index
        offset = 0
        TrophyUI.Refresh()
    end)
    return row
end

local function NewRankRow(parent, index)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(RANK_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * RANK_H)
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -(index - 1) * RANK_H)
    if index % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.03)
    end
    local me = row:CreateTexture(nil, "BORDER")
    me:SetAllPoints()
    me:SetColorTexture(0.31, 0.76, 0.97, 0.12)
    row.me = me
    local rank = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    rank:SetPoint("LEFT", row, "LEFT", 6, 0)
    rank:SetWidth(24)
    rank:SetJustifyH("LEFT")
    row.rank = rank
    local value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    value:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.value = value
    local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    name:SetPoint("LEFT", rank, "RIGHT", 4, 0)
    name:SetPoint("RIGHT", value, "LEFT", -6, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    row.name = name
    return row
end

-- `parent` is the main window; the view fills it below `top`.
function TrophyUI.Build(parent, top, pad)
    view = CreateFrame("Frame", nil, parent)
    view:SetPoint("TOPLEFT", parent, "TOPLEFT", pad, top)
    view:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -pad, pad)
    view:Hide()

    local boards = CreateFrame("Frame", nil, view)
    boards:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
    boards:SetSize(LIST_W, #ns.Stats.BOARDS * BOARD_H)
    local back = boards:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0, 0, 0, 0.25)
    for i, board in ipairs(ns.Stats.BOARDS) do boardRows[i] = NewBoardRow(boards, i, board) end

    local detail = CreateFrame("Frame", nil, view)
    detail:SetPoint("TOPLEFT", boards, "TOPRIGHT", 12, 0)
    detail:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)

    local title = detail:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, 0)
    view.title = title
    local label = detail:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    view.label = label

    local weekChip = Skin.NewChip(detail, "This week", function()
        weekly = true
        offset = 0
        TrophyUI.Refresh()
    end)
    weekChip:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -40)
    view.weekChip = weekChip
    local allChip = Skin.NewChip(detail, "All time", function()
        weekly = false
        offset = 0
        TrophyUI.Refresh()
    end)
    allChip:SetPoint("LEFT", weekChip, "RIGHT", 6, 0)
    view.allChip = allChip

    local ranks = CreateFrame("Frame", nil, detail)
    ranks:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -70)
    ranks:SetPoint("TOPRIGHT", detail, "TOPRIGHT", 0, -70)
    ranks:SetHeight(NUM_RANKS * RANK_H)
    ranks:EnableMouseWheel(true)
    ranks:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * 3
        TrophyUI.Refresh()
    end)
    for i = 1, NUM_RANKS do rankRows[i] = NewRankRow(ranks, i) end

    local empty = detail:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("TOP", ranks, "TOP", 0, -40)
    empty:SetWidth(220)
    view.empty = empty

    view:SetScript("OnShow", TrophyUI.Refresh)
    return view
end

ns.Stats.OnChange(function() TrophyUI.Refresh() end)
ns.Crew.OnChange(function() TrophyUI.Refresh() end)
