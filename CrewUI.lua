-- The Crew tab: a list of members on the left; the picked member's gear, 3D model
-- and professions on the right.
local ADDON, ns = ...

local CrewUI = {}
ns.CrewUI = CrewUI

local Skin = ns.Skin

local LIST_W = 132
local NAME_H = 22
local NUM_NAMES = 17
local SLOT = 30
local SLOT_GAP = 2

-- Paper-doll order: left column, right column, weapons along the bottom.
local LEFT_SLOTS = { 1, 2, 3, 15, 5, 4, 19, 9 }
local RIGHT_SLOTS = { 10, 6, 7, 8, 11, 12, 13, 14 }
local BOTTOM_SLOTS = { 16, 17, 18 }
local SLOT_NAMES = {
    [1] = "Head", [2] = "Neck", [3] = "Shoulder", [4] = "Shirt", [5] = "Chest", [6] = "Waist", [7] = "Legs",
    [8] = "Feet", [9] = "Wrist", [10] = "Hands", [11] = "Finger", [12] = "Finger", [13] = "Trinket",
    [14] = "Trinket", [15] = "Back", [16] = "Main Hand", [17] = "Off Hand", [18] = "Ranged", [19] = "Tabard",
}
local EMPTY_SLOT = "Interface\\PaperDoll\\UI-Backpack-EmptySlot"
local DRESS_ORDER = { 4, 5, 19, 7, 8, 9, 10, 6, 3, 15, 1, 16, 17, 18 }

local view
local names = {}
local slots = {}
local list = {}
local offset = 0
local selected -- name of the picked member
local scene    -- the ModelScene the model stands in (Blizzard's dressing room scene)
local model    -- the actor in it currently showing someone
local dressed  -- what the model currently shows, to avoid needless rebuilds
local shownReal -- true while the model is the member's real one, drawn from a nearby unit
local ticker

-- The dressing room's scene: its camera, lighting, and an actor per race and sex,
-- each placed so that body fills the frame.
local DRESSING_ROOM_SCENE = 596

---------------------------------------------------------------------------
-- Model
---------------------------------------------------------------------------

local function Call(object, method, ...)
    local fn = object[method]
    if not fn then return false end
    return pcall(fn, object, ...)
end

-- A unit token for this member if they are near enough to see: your target, focus,
-- mouseover or someone in your group. The game can then draw them exactly.
local function FindUnit(name)
    local function Matches(unit)
        if not UnitExists or not UnitExists(unit) then return false end
        if UnitIsVisible and not UnitIsVisible(unit) then return false end
        return ns.UnitDisplayName(unit) == name
    end
    for _, unit in ipairs({ "target", "focus", "mouseover" }) do
        local ok, match = pcall(Matches, unit)
        if ok and match then return unit end
    end
    local prefix, count = "party", 4
    if IsInRaid and IsInRaid() then prefix, count = "raid", 40 end
    for i = 1, count do
        local ok, match = pcall(Matches, prefix .. i)
        if ok and match then return prefix .. i end
    end
    return nil
end

-- Puts one appearance on the model, by the most exact method this client has.
local function Wear(slot, appearanceID)
    if model.SetItemTransmogInfo and ItemUtil and ItemUtil.CreateItemTransmogInfo then
        local ok, info = pcall(ItemUtil.CreateItemTransmogInfo, appearanceID, 0, 0)
        if ok and info and Call(model, "SetItemTransmogInfo", info, slot) then return end
    end
    Call(model, "TryOn", appearanceID)
end

-- The race's file name ("Human", "Scourge"...), which names the scene's actors.
local function RaceFile(raceID)
    if not raceID or not C_CreatureInfo or not C_CreatureInfo.GetRaceInfo then return nil end
    local ok, info = pcall(C_CreatureInfo.GetRaceInfo, raceID)
    return ok and type(info) == "table" and info.clientFileString or nil
end

-- Resets the scene and camera, empties every actor, and picks the one framed for
-- this race and sex (UnitSex numbering: 2 male, 3 female).
local function PickActor(raceFile, sex)
    pcall(scene.TransitionToModelSceneID, scene, DRESSING_ROOM_SCENE,
        CAMERA_TRANSITION_TYPE_IMMEDIATE or 1, CAMERA_MODIFICATION_TYPE_DISCARD or 1, true)
    if scene.EnumerateActiveActors then
        for actor in scene:EnumerateActiveActors() do Call(actor, "ClearModel") end
    end
    local ok, actor = pcall(scene.GetPlayerActor, scene, nil, nil, raceFile, sex)
    model = ok and actor or nil
    return model
end

-- Loads a unit's model as the game sees it: face, hair, sex, gear and all.
-- SetModelByUnit(unit, sheatheWeapons, autoDress, hideWeapons, usePlayerNativeForm,
-- holdBowString, customRaceID).
local function DrawUnit(unit, raceFile, sex, customRaceID)
    if not PickActor(raceFile, sex) then return false end
    local ok, result = Call(model, "SetModelByUnit", unit, false, true, false, true, false, customRaceID)
    return ok and result ~= false
end

-- A unit's own race file and sex, when the game will say.
local function UnitBody(unit)
    local okRace, _, raceFile = pcall(UnitRace, unit)
    local okSex, sex = pcall(UnitSex, unit)
    if not okRace or ns.IsSecret(raceFile) then raceFile = nil end
    if not okSex or ns.IsSecret(sex) then sex = nil end
    return raceFile, sex
end

local function ShowModel(shown, note, hint)
    scene:SetShown(shown)
    view.modelNote:SetShown(note ~= nil)
    view.modelNote:SetText(note or "")
    view.modelHint:SetShown(shown and hint ~= nil)
    view.modelHint:SetText(hint or "")
end

-- You, and members close enough to see, are drawn exactly as they are, and stay that
-- way after they move off until their card changes. Anyone else gets your own body
-- switched to their race, wearing their shared looks. The game can't change the
-- body's sex, face or hair, so those stay yours or the default.
local function Dress(card, name)
    if not scene then return end
    local isMe = name == ns.player.name
    local unit = isMe and "player" or FindUnit(name)

    local parts = { name, card.race, card.sex }
    for _, slot in ipairs(DRESS_ORDER) do
        parts[#parts + 1] = (card.looks and card.looks[slot]) or card.gear[slot] or ""
    end
    local signature = table.concat(parts, "|")

    if unit then
        if signature == dressed and shownReal then return end
        local raceFile, sex = UnitBody(unit)
        if DrawUnit(unit, raceFile or RaceFile(card.race), sex or card.sex) then
            dressed, shownReal = signature, true
            ShowModel(true)
            return
        end
    end
    if signature == dressed then return end -- includes a real model kept from earlier

    -- Your own body, switched to their race, so it's framed as their race at your sex.
    local myRace = UnitRace and select(3, UnitRace("player"))
    local mySex = UnitSex and UnitSex("player")
    local raceKnown = type(card.race) == "number" and card.race > 0
    if not raceKnown or not DrawUnit("player", RaceFile(card.race), mySex, card.race ~= myRace and card.race or nil) then
        dressed, shownReal = nil, false
        ShowModel(false, name .. "'s model shows when they are nearby.\n\nTarget them or group up, then pick them again.")
        return
    end
    dressed, shownReal = signature, false
    Call(model, "Undress")
    for _, slot in ipairs(DRESS_ORDER) do
        if card.looks then
            if card.looks[slot] then Wear(slot, card.looks[slot]) end
        elseif card.gear[slot] then
            Call(model, "TryOn", card.gear[slot])
        end
    end

    local hint
    if (card.sex == 2 or card.sex == 3) and card.sex ~= mySex then
        hint = "Shown on a " .. (mySex == 3 and "female" or "male") .. " body until they're nearby"
    end
    ShowModel(true, nil, hint)
end

-- While the Crew tab is open, check now and then whether the picked member has come
-- near enough to draw for real.
local function Watch()
    if not view or not view:IsShown() or not selected or not view.detail:IsShown() then return end
    local card = ns.Crew.Get(selected)
    if card then Dress(card, selected) end
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

local RACE_NAMES = {}
local function RaceName(raceID)
    if not raceID or raceID == 0 then return nil end
    if RACE_NAMES[raceID] == nil then
        local info
        if C_CreatureInfo and C_CreatureInfo.GetRaceInfo then
            local ok, result = pcall(C_CreatureInfo.GetRaceInfo, raceID)
            if ok then info = result end
        end
        RACE_NAMES[raceID] = (type(info) == "table" and info.raceName) or false
    end
    return RACE_NAMES[raceID] or nil
end

local function ClassName(class)
    local male = class and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]
    if male then return male end
    if not class then return nil end
    return class:sub(1, 1) .. class:sub(2):lower()
end

local function FillDetail(card, name)
    view.who:SetText("|c" .. ns.ClassHex(card.class) .. name .. "|r")
    local bits = {}
    if (card.level or 0) > 0 then bits[#bits + 1] = "Level " .. card.level end
    bits[#bits + 1] = RaceName(card.race)
    bits[#bits + 1] = ClassName(card.class)
    local line = table.concat(bits, " ")
    if name ~= ns.player.name and card.seen then line = line .. "  -  updated " .. ns.Feed.Ago(card.seen) end
    view.what:SetText(line)

    for slot, button in pairs(slots) do
        local item = card.gear and card.gear[slot]
        button.item = item
        local icon
        if item then
            local itemID = tonumber(item:match("^item:(%d+)"))
            local getIcon = C_Item and C_Item.GetItemIconByID
            if itemID and getIcon then
                local ok, result = pcall(getIcon, itemID)
                if ok then icon = result end
            end
            icon = icon or "Interface\\Icons\\INV_Misc_QuestionMark"
        end
        button.icon:SetTexture(icon or EMPTY_SLOT)
        button.icon:SetAlpha(item and 1 or 0.35)
    end

    local lines = {}
    for _, prof in ipairs(card.profs or {}) do
        lines[#lines + 1] = prof.name .. " |cffffd100" .. prof.skill .. "|r/" .. prof.max
    end
    view.profs:SetText(#lines > 0 and table.concat(lines, "    ") or "No professions shared yet")
    Dress(card, name)
end

function CrewUI.Refresh()
    if not view or not view:IsShown() then return end
    list = ns.Crew.List()

    local found = false
    for _, card in ipairs(list) do found = found or card.name == selected end
    if not found then selected = list[1] and list[1].name or nil end

    local maxOffset = math.max(0, #list - NUM_NAMES)
    if offset > maxOffset then offset = maxOffset end
    if offset < 0 then offset = 0 end
    for i = 1, NUM_NAMES do
        local row, card = names[i], list[i + offset]
        row.card = card
        if card then
            row.text:SetText("|c" .. ns.ClassHex(card.class) .. card.name .. "|r")
            row.level:SetText((card.level or 0) > 0 and card.level or "")
            row.pick:SetShown(card.name == selected)
            row:Show()
        else
            row:Hide()
        end
    end

    local card = selected and ns.Crew.Get(selected)
    view.detail:SetShown(card ~= nil)
    view.empty:SetShown(card == nil)
    if card then FillDetail(card, selected) end
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------

local function NewSlot(parent, slot)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(SLOT, SLOT)
    local back = button:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0, 0, 0, 0.45)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    button.icon = icon
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local shown = false
        if self.item then shown = pcall(GameTooltip.SetHyperlink, GameTooltip, self.item) end
        if not shown then GameTooltip:SetText(SLOT_NAMES[slot] or "Slot", 1, 1, 1) end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- The game's usual item clicks: shift to link in chat, ctrl to try on.
    button:SetScript("OnClick", function(self)
        if not self.item then return end
        local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        local ok, _, link = pcall(getInfo, self.item)
        if not ok or type(link) ~= "string" or ns.IsSecret(link) then return end -- not cached yet; hover first
        if HandleModifiedItemClick then
            pcall(HandleModifiedItemClick, link)
        elseif IsShiftKeyDown and IsShiftKeyDown() then
            if ChatFrameUtil and ChatFrameUtil.InsertLink then pcall(ChatFrameUtil.InsertLink, link) end
        elseif IsControlKeyDown and IsControlKeyDown() and DressUpLink then
            pcall(DressUpLink, link)
        end
    end)
    slots[slot] = button
    return button
end

local function NewName(parent, index)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(NAME_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * NAME_H)
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -(index - 1) * NAME_H)
    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(0.31, 0.76, 0.97, 0.10)
    local pick = row:CreateTexture(nil, "BACKGROUND")
    pick:SetAllPoints()
    pick:SetColorTexture(0.72, 0.58, 0.34, 0.22)
    row.pick = pick
    local level = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    level:SetPoint("RIGHT", row, "RIGHT", -5, 0)
    row.level = level
    local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", row, "LEFT", 5, 0)
    text:SetPoint("RIGHT", level, "LEFT", -4, 0)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    row.text = text
    row:SetScript("OnClick", function(self)
        if self.card then
            selected = self.card.name
            CrewUI.Refresh()
        end
    end)
    return row
end

-- `parent` is the main window; the view fills it below `top` and above `bottom`.
function CrewUI.Build(parent, top, pad)
    view = CreateFrame("Frame", nil, parent)
    view:SetPoint("TOPLEFT", parent, "TOPLEFT", pad, top)
    view:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -pad, pad)
    view:Hide()

    -- Member list
    local roster = CreateFrame("Frame", nil, view)
    roster:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
    roster:SetSize(LIST_W, NUM_NAMES * NAME_H)
    roster:EnableMouseWheel(true)
    roster:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * 3
        CrewUI.Refresh()
    end)
    local rosterBack = roster:CreateTexture(nil, "BACKGROUND")
    rosterBack:SetAllPoints()
    rosterBack:SetColorTexture(0, 0, 0, 0.25)
    for i = 1, NUM_NAMES do names[i] = NewName(roster, i) end

    local empty = view:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("CENTER", view, "CENTER", LIST_W / 2, 0)
    empty:SetWidth(220)
    empty:SetText("No crew cards yet.\n\nCards arrive from guildmates running Fish Tales 0.3 while you are both online.")
    view.empty = empty

    -- Detail
    local detail = CreateFrame("Frame", nil, view)
    detail:SetPoint("TOPLEFT", roster, "TOPRIGHT", 10, 0)
    detail:SetSize(360, 420) -- its size in the first look, until this page is rebuilt for the wide window
    view.detail = detail

    local who = detail:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    who:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, 0)
    view.who = who
    local what = detail:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    what:SetPoint("TOPLEFT", who, "BOTTOMLEFT", 0, -3)
    view.what = what

    local dollTop = -38
    for i, slot in ipairs(LEFT_SLOTS) do
        NewSlot(detail, slot):SetPoint("TOPLEFT", detail, "TOPLEFT", 0, dollTop - (i - 1) * (SLOT + SLOT_GAP))
    end
    for i, slot in ipairs(RIGHT_SLOTS) do
        NewSlot(detail, slot):SetPoint("TOPRIGHT", detail, "TOPRIGHT", 0, dollTop - (i - 1) * (SLOT + SLOT_GAP))
    end
    local dollH = #LEFT_SLOTS * (SLOT + SLOT_GAP) - SLOT_GAP
    local weapons = {}
    for i, slot in ipairs(BOTTOM_SLOTS) do
        weapons[i] = NewSlot(detail, slot)
    end
    weapons[2]:SetPoint("TOP", detail, "TOP", 0, dollTop - dollH - 6)
    weapons[1]:SetPoint("RIGHT", weapons[2], "LEFT", -SLOT_GAP - 2, 0)
    weapons[3]:SetPoint("LEFT", weapons[2], "RIGHT", SLOT_GAP + 2, 0)

    -- The model sits between the two columns, in the same kind of scene as the
    -- dressing room: left-drag turns, the wheel zooms, right-drag pans, and hovering
    -- shows the dressing room's buttons (zoom, turn, reset view). Its actors can be
    -- drawn as another race (SetModelByUnit's customRaceID).
    local ok, frame = pcall(CreateFrame, "ModelScene", nil, detail, "PanningModelSceneMixinTemplate")
    if ok and frame and frame.TransitionToModelSceneID and frame.GetPlayerActor then
        scene = frame
        scene:SetPoint("TOPLEFT", detail, "TOPLEFT", SLOT + 6, dollTop)
        scene:SetPoint("BOTTOMRIGHT", detail, "TOPRIGHT", -(SLOT + 6), dollTop - dollH)
        scene.normalIntensity, scene.highlightIntensity = 0.75, 1.2 -- as the dressing room
        local okControls, controls = pcall(CreateFrame, "Frame", nil, scene, "ModelSceneControlFrameTemplate")
        if okControls and controls then
            controls:SetPoint("TOP", scene, "TOP", 0, -2)
            Call(controls, "SetModelScene", scene)
            scene.ControlFrame = controls
        end
    end

    local modelNote = detail:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    modelNote:SetPoint("TOP", detail, "TOP", 0, dollTop - dollH / 2 + 30)
    modelNote:SetWidth(170)
    modelNote:Hide()
    view.modelNote = modelNote

    -- One short line under the weapon slots, clear of the model.
    local modelHint = detail:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    modelHint:SetPoint("TOP", detail, "TOP", 0, dollTop - dollH - SLOT - 12)
    modelHint:SetWordWrap(false)
    modelHint:Hide()
    view.modelHint = modelHint

    local profs = detail:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    profs:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, dollTop - dollH - SLOT - 30)
    profs:SetPoint("RIGHT", detail, "RIGHT", 0, 0)
    profs:SetJustifyH("LEFT")
    profs:SetWordWrap(true)
    view.profs = profs

    view:SetScript("OnShow", function()
        ns.Crew.Share(false) -- your own card is always current when you look
        CrewUI.Refresh()
        if not ticker and C_Timer and C_Timer.NewTicker then ticker = C_Timer.NewTicker(1, Watch) end
    end)
    view:SetScript("OnHide", function()
        if ticker then ticker:Cancel(); ticker = nil end
    end)
    return view
end

ns.Crew.OnChange(function() CrewUI.Refresh() end)
