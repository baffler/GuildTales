-- The Crew page: a searchable list of members on the left; the picked member's 3D
-- model and gear in the middle; who they are and their professions on the right.
local ADDON, ns = ...

local CrewUI = {}
ns.CrewUI = CrewUI

local Skin = ns.Skin

local LIST_W = 200  -- the member list
local SIDE_W = 230  -- the cards on the right
local NAME_H = 24
local SLOT = 44
local SLOT_GAP = 4
local PAD = 14      -- inside the gear card
local PROF_H = 34
local MAX_PROFS = 8

-- Paper-doll order: left column, right column, weapons along the bottom.
local LEFT_SLOTS = { 1, 2, 3, 15, 5, 4, 19, 9 }
local RIGHT_SLOTS = { 10, 6, 7, 8, 11, 12, 13, 14 }
local BOTTOM_SLOTS = { 16, 17, 18 }
local SLOT_NAMES = {
    [1] = "Head", [2] = "Neck", [3] = "Shoulder", [4] = "Shirt", [5] = "Chest", [6] = "Waist", [7] = "Legs",
    [8] = "Feet", [9] = "Wrist", [10] = "Hands", [11] = "Finger", [12] = "Finger", [13] = "Trinket",
    [14] = "Trinket", [15] = "Back", [16] = "Main Hand", [17] = "Off Hand", [18] = "Ranged", [19] = "Tabard",
}
-- What the game calls each slot, which is how to ask it for the slot's empty picture.
local SLOT_ART = {
    [1] = "HeadSlot", [2] = "NeckSlot", [3] = "ShoulderSlot", [4] = "ShirtSlot", [5] = "ChestSlot",
    [6] = "WaistSlot", [7] = "LegsSlot", [8] = "FeetSlot", [9] = "WristSlot", [10] = "HandsSlot",
    [11] = "Finger0Slot", [12] = "Finger1Slot", [13] = "Trinket0Slot", [14] = "Trinket1Slot",
    [15] = "BackSlot", [16] = "MainHandSlot", [17] = "SecondaryHandSlot", [18] = "RangedSlot",
    [19] = "TabardSlot",
}
local EMPTY_SLOT = "Interface\\PaperDoll\\UI-Backpack-EmptySlot"
local DRESS_ORDER = { 4, 5, 19, 7, 8, 9, 10, 6, 3, 15, 1, 16, 17, 18 }

local view
local roster           -- the member list
local shownCards = {}  -- the cards in it, after the search
local online = {}      -- [name] = true for members online with Fish Tales right now
local slots = {}
local profRows = {}
local search = ""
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

-- The picture the character window shows in an empty slot.
local emptyArt = {}
local function EmptyArt(slot)
    if emptyArt[slot] == nil then
        local texture
        if GetInventorySlotInfo and SLOT_ART[slot] then
            local ok, _, art = pcall(GetInventorySlotInfo, SLOT_ART[slot])
            if ok and art and not ns.IsSecret(art) then texture = art end
        end
        emptyArt[slot] = texture or EMPTY_SLOT
    end
    return emptyArt[slot]
end

-- An item's quality (2 uncommon, 3 rare...), or nil while the game hasn't loaded it.
local function Quality(item)
    local byID = C_Item and C_Item.GetItemQualityByID
    if byID then
        local ok, quality = pcall(byID, item)
        if ok and not ns.IsSecret(quality) and type(quality) == "number" then return quality end
    end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if getInfo then
        local ok, _, _, quality = pcall(getInfo, item)
        if ok and not ns.IsSecret(quality) and type(quality) == "number" then return quality end
    end
    return nil
end

-- Each slot's icon, with the item's quality colour around it as in the character window.
local function FillGear(card)
    for slot, button in pairs(slots) do
        local item = card.gear and card.gear[slot]
        button.item = item
        if item then
            local icon
            local itemID = tonumber(item:match("^item:(%d+)"))
            local getIcon = C_Item and C_Item.GetItemIconByID
            if itemID and getIcon then
                local ok, result = pcall(getIcon, itemID)
                if ok then icon = result end
            end
            button.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            button.icon:SetAlpha(1)
            local quality = Quality(item)
            local color = quality and quality > 1 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
            if color then
                button.edge:SetColorTexture(color.r, color.g, color.b, 1)
            else
                button.edge:SetColorTexture(0.38, 0.38, 0.38, 1)
            end
        else
            button.icon:SetTexture(EmptyArt(slot))
            button.icon:SetTexCoord(0, 1, 0, 1)
            button.icon:SetAlpha(0.45)
            button.edge:SetColorTexture(0.22, 0.22, 0.22, 1)
        end
    end
end

local function NewProfRow(index)
    local card = view.profCard
    local row = CreateFrame("Frame", nil, card)
    row:SetHeight(PROF_H)
    row:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -(34 + (index - 1) * PROF_H))
    row:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -(34 + (index - 1) * PROF_H))
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.icon = icon
    local value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    value:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -2)
    row.value = value
    local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    name:SetPoint("TOPLEFT", row, "TOPLEFT", 22, -2)
    name:SetPoint("RIGHT", value, "LEFT", -6, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    row.name = name
    local bar = Skin.Bar(row, 7)
    bar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -20)
    bar:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -20)
    row.bar = bar
    return row
end

local function FillProfs(card)
    local profs = card.profs or {}
    local shown = math.min(#profs, MAX_PROFS)
    for i = 1, shown do
        local row = profRows[i]
        if not row then
            row = NewProfRow(i)
            profRows[i] = row
        end
        local prof = profs[i]
        row.icon:SetTexture(prof.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        row.name:SetText(prof.name)
        row.value:SetText("|cffffd100" .. (prof.skill or 0) .. "|r / " .. (prof.max or 0))
        row.bar:Fill(prof.skill, prof.max)
        row:Show()
    end
    for i = shown + 1, #profRows do profRows[i]:Hide() end
    view.noProfs:SetShown(shown == 0)
    view.profCard:SetHeight(shown > 0 and (34 + shown * PROF_H + 6) or 62)
end

local function FillDetail(card, name)
    view.who:SetText("|c" .. ns.ClassHex(card.class) .. name .. "|r")
    local bits = {}
    if (card.level or 0) > 0 then bits[#bits + 1] = "Level " .. card.level end
    bits[#bits + 1] = RaceName(card.race)
    bits[#bits + 1] = ClassName(card.class)
    view.what:SetText(table.concat(bits, " "))

    if name == ns.player.name then
        view.seen:SetText("This is you")
    elseif online[name] then
        view.seen:SetText("|cff40e659Online now|r")
    elseif card.seen then
        view.seen:SetText("Card updated " .. ns.Feed.Ago(card.seen))
    else
        view.seen:SetText("")
    end

    FillGear(card)
    FillProfs(card)
    Dress(card, name)
end

local function Matches(card, needle)
    if not needle then return true end
    if card.name:lower():find(needle, 1, true) then return true end
    local class = ClassName(card.class)
    if class and class:lower():find(needle, 1, true) then return true end
    for _, prof in ipairs(card.profs or {}) do
        if type(prof.name) == "string" and prof.name:lower():find(needle, 1, true) then return true end
    end
    return false
end

function CrewUI.Refresh()
    if not view or not view:IsVisible() then return end
    local all = ns.Crew.List()

    wipe(online)
    online[ns.player.name] = true
    for _, peer in ipairs(ns.Comms.Peers()) do online[peer.name] = true end

    local found = false
    for _, card in ipairs(all) do found = found or card.name == selected end
    if not found then selected = all[1] and all[1].name or nil end

    wipe(shownCards)
    local needle = search ~= "" and search:lower() or nil
    for _, card in ipairs(all) do
        if Matches(card, needle) then shownCards[#shownCards + 1] = card end
    end
    roster:SetEmptyText(#all > 0 and "Nobody matches." or "")
    roster:SetItems(shownCards)
    view.count:SetText(#all == 1 and "1 card" or (#all .. " cards"))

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
    local edge = button:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    edge:SetColorTexture(0.22, 0.22, 0.22, 1)
    button.edge = edge
    local back = button:CreateTexture(nil, "BORDER")
    back:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -2)
    back:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
    back:SetColorTexture(0.04, 0.04, 0.05, 1)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
    button.icon = icon
    local glow = button:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    glow:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    glow:SetBlendMode("ADD")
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

-- A member in the list: a dot (green while they're online with Fish Tales), their
-- name in their class colour, and their level.
local function NewName(parent)
    local row = CreateFrame("Button", nil, parent)
    Skin.RowHighlight(row)
    local pick = row:CreateTexture(nil, "BACKGROUND")
    pick:SetAllPoints()
    pick:SetColorTexture(1, 0.82, 0, 0.16)
    row.pick = pick
    local dot = row:CreateTexture(nil, "ARTWORK")
    dot:SetSize(6, 6)
    dot:SetPoint("LEFT", row, "LEFT", 7, 0)
    row.dot = dot
    local level = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    level:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.level = level
    local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", row, "LEFT", 20, 0)
    text:SetPoint("RIGHT", level, "LEFT", -4, 0)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    row.text = text
    row:SetScript("OnClick", function(self)
        if not self.card or self.card.name == selected then return end
        Skin.Sound()
        selected = self.card.name
        CrewUI.Refresh()
    end)
    return row
end

local function FillName(row, card)
    row.card = card
    row.text:SetText("|c" .. ns.ClassHex(card.class) .. card.name .. "|r")
    row.level:SetText((card.level or 0) > 0 and card.level or "")
    row.pick:SetShown(card.name == selected)
    if online[card.name] then
        row.dot:SetColorTexture(0.25, 0.90, 0.35, 1)
    else
        row.dot:SetColorTexture(0.32, 0.32, 0.32, 1)
    end
end

-- `parent` is the window's content area; the page fills it.
function CrewUI.Build(parent)
    view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints(parent)
    view:Hide()

    local tabs = Skin.PageTabs(view)
    tabs:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
    tabs:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
    tabs:SetTabs({ { key = "manifest", label = "Manifest" } })

    local count = view:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    count:SetPoint("RIGHT", tabs, "RIGHT", -2, 0)
    view.count = count

    -- Member list, under a search box.
    local box = Skin.Search(view, LIST_W - 8, function(text)
        text = text:match("^%s*(.-)%s*$") or ""
        if text == search then return end
        search = text
        roster.offset = 0
        CrewUI.Refresh()
    end, "Search crew")
    box:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 6, -10)

    local rosterCard = Skin.Card(view)
    rosterCard:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 0, -38)
    rosterCard:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", 0, 0)
    rosterCard:SetWidth(LIST_W)
    roster = Skin.List(rosterCard, NAME_H, NewName, FillName)
    roster:SetPoint("TOPLEFT", rosterCard, "TOPLEFT", 4, -5)
    roster:SetPoint("BOTTOMRIGHT", rosterCard, "BOTTOMRIGHT", -3, 5)

    -- Everything about the picked member sits in `detail`.
    local detail = CreateFrame("Frame", nil, view)
    detail:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", LIST_W + 10, -8)
    detail:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
    view.detail = detail

    local empty = view:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("CENTER", detail, "CENTER", 0, 20)
    empty:SetWidth(320)
    empty:SetText("No crew cards yet.\n\nCards arrive from guildmates running Fish Tales while you are both online.")
    view.empty = empty

    -- Gear and model.
    local doll = Skin.Card(detail)
    doll:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, 0)
    doll:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", -(SIDE_W + 10), 0)

    for i, slot in ipairs(LEFT_SLOTS) do
        NewSlot(doll, slot):SetPoint("TOPLEFT", doll, "TOPLEFT", PAD, -PAD - (i - 1) * (SLOT + SLOT_GAP))
    end
    for i, slot in ipairs(RIGHT_SLOTS) do
        NewSlot(doll, slot):SetPoint("TOPRIGHT", doll, "TOPRIGHT", -PAD, -PAD - (i - 1) * (SLOT + SLOT_GAP))
    end
    local dollH = #LEFT_SLOTS * (SLOT + SLOT_GAP) - SLOT_GAP
    local weapons = {}
    for i, slot in ipairs(BOTTOM_SLOTS) do
        weapons[i] = NewSlot(doll, slot)
    end
    weapons[2]:SetPoint("TOP", doll, "TOP", 0, -PAD - dollH - 10)
    weapons[1]:SetPoint("RIGHT", weapons[2], "LEFT", -SLOT_GAP, 0)
    weapons[3]:SetPoint("LEFT", weapons[2], "RIGHT", SLOT_GAP, 0)

    -- The model stands between the two columns, in the same kind of scene as the
    -- dressing room: left-drag turns, the wheel zooms, right-drag pans, and hovering
    -- shows the dressing room's buttons (zoom, turn, reset view). Its actors can be
    -- drawn as another race (SetModelByUnit's customRaceID).
    local ok, frame = pcall(CreateFrame, "ModelScene", nil, doll, "PanningModelSceneMixinTemplate")
    if ok and frame and frame.TransitionToModelSceneID and frame.GetPlayerActor then
        scene = frame
        scene:SetPoint("TOPLEFT", doll, "TOPLEFT", PAD + SLOT + 8, -PAD)
        scene:SetPoint("BOTTOMRIGHT", doll, "TOPRIGHT", -(PAD + SLOT + 8), -PAD - dollH)
        scene.normalIntensity, scene.highlightIntensity = 0.75, 1.2 -- as the dressing room
        local okControls, controls = pcall(CreateFrame, "Frame", nil, scene, "ModelSceneControlFrameTemplate")
        if okControls and controls then
            controls:SetPoint("TOP", scene, "TOP", 0, -2)
            Call(controls, "SetModelScene", scene)
            scene.ControlFrame = controls
        end
    end

    local modelNote = doll:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    modelNote:SetPoint("TOP", doll, "TOP", 0, -PAD - dollH / 2 + 30)
    modelNote:SetWidth(220)
    modelNote:Hide()
    view.modelNote = modelNote

    -- One short line under the weapon slots, clear of the model.
    local modelHint = doll:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    modelHint:SetPoint("TOP", weapons[2], "BOTTOM", 0, -8)
    modelHint:SetWordWrap(false)
    modelHint:Hide()
    view.modelHint = modelHint

    -- Who they are.
    local idCard = Skin.Card(detail)
    idCard:SetPoint("TOPLEFT", doll, "TOPRIGHT", 10, 0)
    idCard:SetPoint("TOPRIGHT", detail, "TOPRIGHT", 0, 0)
    idCard:SetHeight(84)
    local who = idCard:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    who:SetPoint("TOPLEFT", idCard, "TOPLEFT", 12, -13)
    who:SetPoint("RIGHT", idCard, "RIGHT", -12, 0)
    who:SetJustifyH("LEFT")
    who:SetWordWrap(false)
    view.who = who
    local what = idCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    what:SetPoint("TOPLEFT", who, "BOTTOMLEFT", 0, -6)
    view.what = what
    local seen = idCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    seen:SetPoint("TOPLEFT", what, "BOTTOMLEFT", 0, -6)
    view.seen = seen

    -- Their professions, each with a bar.
    local profCard = Skin.Card(detail)
    profCard:SetPoint("TOPLEFT", idCard, "BOTTOMLEFT", 0, -10)
    profCard:SetPoint("TOPRIGHT", idCard, "BOTTOMRIGHT", 0, -10)
    profCard:SetHeight(62)
    view.profCard = profCard
    local profTitle = profCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    profTitle:SetPoint("TOPLEFT", profCard, "TOPLEFT", 12, -12)
    profTitle:SetText("Professions")
    local noProfs = profCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    noProfs:SetPoint("TOPLEFT", profTitle, "BOTTOMLEFT", 0, -8)
    noProfs:SetText("None shared yet")
    view.noProfs = noProfs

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
ns.Comms.OnPeersChanged(function() CrewUI.Refresh() end)
-- An item the game had to fetch has arrived: its quality colour can be drawn now.
ns.On("GET_ITEM_INFO_RECEIVED", function()
    if not view or not view:IsVisible() or not selected then return end
    local card = ns.Crew.Get(selected)
    if card then FillGear(card) end
end)
