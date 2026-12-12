-- The profile window: one member's 3D model and gear on the left; who they are, their
-- professions and what they've been up to on the right. Anything can open it with
-- ProfileUI.Show(name): a roster row, the right-click menu, a slash command.
--
-- Roster facts (level, rank, zone, last seen) are there for every guild member. Gear,
-- looks and professions come from the member's crew card, so only for members who run
-- Guild Tales; anyone else is drawn when they are near enough to see.
local ADDON, ns = ...

local ProfileUI = {}
ns.ProfileUI = ProfileUI

local Skin = ns.Skin

local WIDTH, HEIGHT = 670, 590
local CONTENT_TOP = -60
local ICON = ns.ICON
local SIDE_W = 240  -- the cards on the right
local SIDE_H = 500  -- the height those cards share
local ID_H = 168    -- the "who they are" card
local SLOT = 44
local SLOT_GAP = 6
local PAD = 14      -- inside the gear card
local PROF_H = 34
local MAX_PROFS = 8
local LATELY_LINES = 4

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
-- Forever's two Guild Tabard items and their ItemModifiedAppearance IDs.
local GUILD_TABARDS = { [5976] = true, [282294] = true }
local GUILD_TABARD_LOOKS = { [158293] = true, [313087] = true }
local HIDDEN_TABARD = 83203 -- Hidden Tabard, item 142504
-- A member without a crew card still has slots to show, all of them empty.
local NO_CARD = { gear = {}, profs = {} }

local frame
local current   -- name of the member the window shows
local slots = {}
local profRows = {}
local latelyLines = {}
local scene     -- the ModelScene the model stands in (Blizzard's dressing room scene)
local model     -- the actor in it currently showing someone
local dressed   -- what the model currently shows, to avoid needless rebuilds
local shownReal -- true while the model is the member's real one, drawn from a nearby unit
local ticker

-- The dressing room's camera, lighting and framing presets.
local DRESSING_ROOM_SCENE = 596

---------------------------------------------------------------------------
-- Model
---------------------------------------------------------------------------

local function Call(object, method, ...)
    local fn = object[method]
    if not fn then return false end
    return pcall(fn, object, ...)
end

-- Only a visible player with a readable identity can supply a dressable body.
-- Some of these checks can themselves be restricted, so callers use pcall.
local function VisiblePlayer(unit)
    if ns.IsSecret(unit) or not unit or not UnitExists(unit) then return false end
    if C_Secrets and C_Secrets.ShouldUnitIdentityBeSecret and C_Secrets.ShouldUnitIdentityBeSecret(unit) then return false end
    return UnitIsPlayer(unit) and UnitIsVisible(unit)
end

-- A unit's race file, sex and race ID, when the game will say.
local function UnitBody(unit)
    local okRace, _, file, race = pcall(UnitRace, unit)
    local okSex, sex = pcall(UnitSex, unit)
    if not okRace or ns.IsSecret(file) then file = nil end
    if not okRace or ns.IsSecret(race) then race = nil end
    if not okSex or ns.IsSecret(sex) then sex = nil end
    return file, sex, race
end

-- A guild tabard takes its crest from the unit, even after Undress. Keep only
-- our guild's name with the body, so a change of guild invalidates that match.
local function SourceGuild(unit)
    if UnitIsInMyGuild then
        local ok, ours = pcall(UnitIsInMyGuild, unit)
        if ok and not ns.IsSecret(ours) and ours then return ns.GuildName() end
    elseif GetGuildInfo then
        local ok, name = pcall(GetGuildInfo, unit)
        if ok and not ns.IsSecret(name) and name and name == ns.GuildName() then return name end
    end
end

-- Keep looking past a stranger for a guildmate, and past either for the
-- member's actual character.
local function FindUnits(name, wantedSex)
    local other, guild
    local function Check(unit, plate)
        if plate then unit = plate.namePlateUnitToken or plate:GetUnit() end
        if not VisiblePlayer(unit) then return end
        if ns.UnitDisplayName(unit) == name then return unit end
        if wantedSex and not guild then
            local sex = UnitSex(unit)
            if not ns.IsSecret(sex) and sex == wantedSex then
                guild = SourceGuild(unit)
                if guild or not other then other = unit end
            end
        end
    end
    for _, token in ipairs({ "target", "focus", "mouseover" }) do
        local ok, unit = pcall(Check, token)
        if ok and unit then return unit end
    end
    local prefix, count = "party", 4
    if IsInRaid and IsInRaid() then prefix, count = "raid", 40 end
    for i = 1, count do
        local ok, unit = pcall(Check, prefix .. i)
        if ok and unit then return unit end
    end
    if C_NamePlate and C_NamePlate.GetNamePlates then
        local ok, plates = pcall(C_NamePlate.GetNamePlates)
        if ok and not ns.IsSecret(plates) and type(plates) == "table" then
            for _, plate in ipairs(plates) do
                local checked, unit = pcall(Check, nil, plate)
                if checked and unit then return unit end
            end
        end
    end
    return nil, other, guild
end

-- A crew card's looks are complete. Only Blizzard's site can omit a visible
-- slot, in which case we fall back to the equipped item.
local function SlotLook(card, slot)
    if card.looks and card.looks[slot] then return card.looks[slot] end
    if not card.looks or card.source == "api" then return card.gear[slot] end
end

local function GuildTabard(look)
    if type(look) == "string" then return GUILD_TABARDS[tonumber(look:match("^item:(%d+)"))] end
    return GUILD_TABARD_LOOKS[look]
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

-- Humans, Night Elves and Skyborne all use scene 596's "player" actor. Keep a
-- separate actor for each race of the other sex, using the same framing as the
-- dressing room. Otherwise drawing yourself would erase several cached previews.
local bodies = {}
local framing = {}
local waitingForBody, waitingForCrest

local function TabardHidden(actor)
    local ok, info = Call(actor, "GetItemTransmogInfo", 19)
    if not ok or ns.IsSecret(info) then return false end
    if not info then return true end
    local id = info.appearanceID
    return not ns.IsSecret(id) and (id == 0 or id == HIDDEN_TABARD)
end

-- Skipping slot 19 doesn't remove a tabard supplied by the borrowed model.
-- A load can finish after switching profiles, so only touch the current preview.
local function HideBorrowedTabard(actor)
    if not waitingForCrest or not actor or actor ~= model then return end
    if not Call(actor, "UndressSlot", 19) or not TabardHidden(actor) then
        Wear(19, HIDDEN_TABARD)
    end
end

local function ShowOnlyCurrent()
    if scene.EnumerateActiveActors then
        for actor in scene:EnumerateActiveActors() do actor:SetShown(actor == model) end
    end
    for _, body in pairs(bodies) do body.actor:SetShown(body.actor == model) end
end

local function ResetScene()
    pcall(scene.TransitionToModelSceneID, scene, DRESSING_ROOM_SCENE,
        CAMERA_TRANSITION_TYPE_IMMEDIATE or 1, CAMERA_MODIFICATION_TYPE_DISCARD or 1, true)
    ShowOnlyCurrent()
end

local function EnsureScene()
    if scene then return scene end
    local ok, s = pcall(CreateFrame, "ModelScene", nil, UIParent, "PanningModelSceneMixinTemplate")
    if not ok or not s or not s.TransitionToModelSceneID or not s.GetPlayerActor then return end
    scene = s
    scene:Hide()
    Call(scene, "SetResetCallback", function()
        ShowOnlyCurrent()
        HideBorrowedTabard(model)
    end)
    ResetScene()
    if C_ModelInfo and scene.GetActorByTag then
        local _, _, actorIDs = C_ModelInfo.GetModelSceneInfoByID(DRESSING_ROOM_SCENE)
        for _, id in ipairs(actorIDs or {}) do
            local info = C_ModelInfo.GetModelSceneActorInfoByID(id)
            local actor = info and info.scriptTag and scene:GetActorByTag(info.scriptTag)
            if actor then framing[actor] = info end
        end
    end
    return scene
end

-- GetPlayerActor selects the framing. SetModelByUnit takes the body (including
-- sex) from the unit, and accepts a different race as its seventh argument.
local function ActorFor(raceFile, sex)
    local ok, actor = pcall(scene.GetPlayerActor, scene, nil, nil, raceFile, sex)
    return ok and actor or nil
end

local function LoadUnit(actor, unit, autoDress, customRaceID)
    if not actor then return false end
    if actor == model then dressed = nil end
    Call(actor, "ClearModel")
    local ok, result = Call(actor, "SetModelByUnit", unit, false, autoDress, false, true, false, customRaceID)
    return ok and not ns.IsSecret(result) and result == true
end

-- Load a guildmate before retiring a stranger's model. One spare actor lets
-- us keep the old body if the unit disappears or the game rejects the load.
local spare
local function Body(race, sex, unit, guild)
    local body = bodies[race]
    local cached = body and body.sex == sex and body or nil
    if not unit or (cached and (not guild or cached.guild == guild)) then return cached end
    local file = RaceFile(race)
    local info = file and framing[ActorFor(file, sex)]
    if not info then return cached end
    if not spare then
        local ok, actor = Call(scene, "CreateActor", nil, "ModelSceneActorTemplate")
        if not ok or not actor then return cached end
        Call(actor, "SetOnModelLoadedCallback", HideBorrowedTabard)
        spare = actor
    end
    spare:Hide()
    if not LoadUnit(spare, unit, false, race) or not Call(spare, "ApplyFromModelSceneActorInfo", info) then
        return cached
    end
    Call(spare, "SetAutoDress", false)
    Call(spare, "Undress")
    bodies[race] = { actor = spare, sex = sex, guild = guild }
    spare = body and body.actor
    if spare then
        if model == spare then model, dressed = nil, nil end
        spare:Hide()
        Call(spare, "ClearModel")
    end
    return bodies[race]
end

-- A brief mouseover can supply every race. Once prepared, only a guildmate
-- can improve the set, and only once per guild.
local RACES = { Alliance = { 1, 3, 4, 7, 95 }, Horde = { 2, 5, 6, 8, 96 } }
local prepared, preparedGuild
local function PrepareBodies(unit)
    if not ns.db or (InCombatLockdown and InCombatLockdown()) then return end
    if prepared and preparedGuild == ns.GuildName() then return end
    local ok, visible = pcall(VisiblePlayer, unit)
    if not ok or ns.IsSecret(visible) or not visible then return end
    local _, sex = UnitBody(unit)
    local _, mySex = UnitBody("player")
    if (sex ~= 2 and sex ~= 3) or sex == mySex then return end
    local guild = SourceGuild(unit)
    if prepared and not guild then return end
    local races = RACES[UnitFactionGroup("player")]
    if not races or not EnsureScene() then return end
    local complete = true
    for _, race in ipairs(races) do
        local body = Body(race, sex, unit, guild)
        if not body or (guild and body.guild ~= guild) then complete = false end
    end
    prepared, preparedGuild = complete, guild
    return true
end

local function ShowModel(shown, note, hint)
    scene:SetShown(shown)
    frame.modelNote:SetShown(note ~= nil)
    frame.modelNote:SetText(note or "")
    frame.modelHint:SetShown(shown and hint ~= nil)
    frame.modelHint:SetText(hint or "")
    frame.customizationNote:SetShown(shown and not shownReal)
end

-- The member's real model stays after they leave. A preview can improve even
-- with the same card when we find a matching body or a guildmate's crest.
local function Dress(card, name, hasCard)
    if not scene then return end
    local guild = ns.GuildName()
    local tabard = GuildTabard(SlotLook(card, 19))
    local parts = { name, card.race or "", card.sex or "" }
    if tabard then parts[#parts + 1] = guild or "" end
    for _, slot in ipairs(DRESS_ORDER) do
        parts[#parts + 1] = SlotLook(card, slot) or ""
    end
    local signature = table.concat(parts, "|")
    if signature == dressed then
        if shownReal then return end
        -- Equipment can arrive after the model, without changing the card.
        if waitingForCrest and not TabardHidden(model) then HideBorrowedTabard(model) end
    end

    local _, mySex, myRace = UnitBody("player")
    local raceKnown = type(card.race) == "number" and card.race > 0
    local wanted = raceKnown and (card.sex == 2 or card.sex == 3) and card.sex ~= mySex and card.sex
    local cached = wanted and bodies[card.race]
    local ready = cached and cached.sex == wanted and cached.guild == guild
    local unit, other, otherGuild
    if name == ns.player.name then
        unit = "player"
    else
        local looking = signature ~= dressed or waitingForBody or waitingForCrest
        unit, other, otherGuild = FindUnits(name, looking and not ready and wanted)
    end

    if unit then
        local raceFile, sex = UnitBody(unit)
        local actor = ActorFor(raceFile or RaceFile(card.race), sex or card.sex)
        if LoadUnit(actor, unit, true) then
            if unit ~= "player" then PrepareBodies(unit) end
            model, dressed, shownReal = actor, signature, true
            waitingForBody, waitingForCrest = false, false
            ResetScene()
            ShowModel(true)
            return
        end
    end
    local foundCrest = waitingForCrest and (otherGuild or ready)
    if signature == dressed and not waitingForBody and not foundCrest then return end

    local actor, sourceGuild
    if wanted then
        local body = Body(card.race, wanted, other, otherGuild)
        if body then
            actor, sourceGuild = body.actor, body.guild
            if other and sourceGuild == otherGuild then PrepareBodies(other) end
        elseif other then
            -- Even a scene without spare actors can use a visible player directly.
            local direct = ActorFor(RaceFile(card.race), wanted)
            if LoadUnit(direct, other, false, card.race) then actor, sourceGuild = direct, otherGuild end
        end
    end
    if signature == dressed and (not actor or actor == model) then return end
    waitingForBody = wanted and not actor
    if not actor and raceKnown then
        local own = ActorFor(RaceFile(card.race), mySex)
        if LoadUnit(own, "player", false, card.race ~= myRace and card.race or nil) then actor, sourceGuild = own, guild end
    end
    if not actor then
        dressed, shownReal = nil, false
        if hasCard then
            ShowModel(false, name .. "'s model shows when they are nearby.\n\nTarget them or group up, then open their profile again.")
        else
            ShowModel(false, "No Guild Tales card yet.\n\nGear and professions show for members who run the addon. "
                .. name .. "'s model shows while they are nearby.")
        end
        return
    end
    model, dressed, shownReal = actor, signature, false
    waitingForCrest = tabard and (not guild or sourceGuild ~= guild)
    ResetScene()
    Call(model, "Undress")
    for _, slot in ipairs(DRESS_ORDER) do
        if slot ~= 19 or not waitingForCrest then
            local look = SlotLook(card, slot)
            if type(look) == "number" then Wear(slot, look)
            elseif look then Call(model, "TryOn", look) end
        end
    end
    HideBorrowedTabard(model)

    local hint
    local gender = wanted == 3 and "female" or "male"
    if waitingForBody then
        hint = "To show the correct character model,\ntarget any nearby " .. gender .. " player of any race."
    elseif waitingForCrest and guild then
        hint = "Target a " .. gender .. " guildmate of any race for the tabard."
    end
    ShowModel(true, nil, hint)
end

---------------------------------------------------------------------------
-- Who is shown
---------------------------------------------------------------------------

-- The member's record and crew card. Someone who has left the guild (or one of your
-- own characters elsewhere) can still have a card and no record.
local function Lookup(name)
    local member = ns.Members.Get(name)
    local card = member and member.card
    if not member and not (ns.Mod and ns.Mod.IsBlocked(name)) then card = ns.Crew.Get(name) end
    return member, card
end

-- While the window is open, check now and then whether the member has come near
-- enough to draw for real.
local function Watch()
    if not frame or not frame:IsShown() or not current then return end
    local member, card = Lookup(current)
    Dress(card or NO_CARD, member and member.name or current, card ~= nil)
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

-- "Hunter" for "HUNTER", in the game's own language where it says.
function ProfileUI.ClassName(class)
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

-- A profession's row is a button: a click opens the guild's ranking for it (CraftUI.lua).
local function NewProfRow(index)
    local card = frame.profCard
    local row = CreateFrame("Button", nil, card)
    Skin.RowHighlight(row)
    row:SetScript("OnClick", function(self)
        if not self.member or not self.prof then return end
        Skin.Sound()
        ns.CraftUI.Open(self.prof.name, self.member.name)
    end)
    row:SetScript("OnEnter", function(self)
        if self.member and self.prof then ns.CraftUI.ProfTip(self, self.member, self.prof, "ANCHOR_LEFT") end
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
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

-- Returns the card's height. `member` is nil for someone who isn't on the roster, whose
-- professions then lead nowhere.
local function FillProfs(card, hasCard, member)
    local profs = card.profs or {}
    local shown = math.min(#profs, MAX_PROFS)
    for i = 1, shown do
        local row = profRows[i]
        if not row then
            row = NewProfRow(i)
            profRows[i] = row
        end
        local prof = profs[i]
        row.member, row.prof = member, prof
        row.icon:SetTexture(prof.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        row.name:SetText(prof.name)
        row.value:SetText("|cffffd100" .. (prof.skill or 0) .. "|r / " .. (prof.max or 0))
        row.bar:Fill(prof.skill, prof.max)
        row:Show()
    end
    for i = shown + 1, #profRows do profRows[i]:Hide() end
    frame.noProfs:SetShown(shown == 0)
    if card.source == "api" then
        frame.noProfs:SetText("None")
    else
        frame.noProfs:SetText(hasCard and "None shared yet" or "Shown for members with Guild Tales")
    end
    local height = shown > 0 and (34 + shown * PROF_H + 6) or 62
    frame.profCard:SetHeight(height)
    return height
end

-- "Online", "Away", "Busy" or how long ago they were last on.
function ProfileUI.SeenText(member)
    if member.online then
        if member.status == 1 then return "|cffffd100Away|r" end
        if member.status == 2 then return "|cffe64040Busy|r" end
        return "|cff40e659Online|r"
    end
    if member.last then return "Last on " .. ns.Feed.Ago(member.last) end
    return "Offline"
end

-- "Alt of Name" for an alt, "Alts: A, B" for a main, nil for anyone else.
function ProfileUI.FamilyText(member)
    if not member then return nil end
    if member.main then return "Alt of " .. member.main end
    if member.alts and #member.alts > 0 then
        local names = {}
        for i = 1, math.min(#member.alts, 4) do names[i] = member.alts[i] end
        local text = (#member.alts == 1 and "Alt: " or "Alts: ") .. table.concat(names, ", ")
        if #member.alts > 4 then text = text .. " and " .. (#member.alts - 4) .. " more" end
        return text
    end
    return nil
end

-- The card of roster facts: level, race and class; rank; where they are or when they
-- were last on; their note; and what Guild Tales knows about their addon.
local function FillId(member, card, name)
    local class = (member and member.class) or (card and card.class)
    local level = (member and member.level) or (card and card.level) or 0
    local bits = {}
    if level > 0 then bits[#bits + 1] = "Level " .. level end
    bits[#bits + 1] = card and RaceName(card.race) or nil
    bits[#bits + 1] = ProfileUI.ClassName(class)
    frame.what:SetText(table.concat(bits, " "))

    local lines = {}
    if member then
        if member.spec then lines[#lines + 1] = "|cffffffff" .. member.spec .. "|r" end
        if member.rankName then lines[#lines + 1] = "|cffffd100" .. member.rankName .. "|r" end
        local family = ProfileUI.FamilyText(member)
        if family then lines[#lines + 1] = "|cff4fc3f7" .. family .. "|r" end
        local where = ProfileUI.SeenText(member)
        if member.zone then where = where .. (member.online and " in " or ", in ") .. member.zone end
        lines[#lines + 1] = where
        if member.note then lines[#lines + 1] = "|cffb0b0b0\"" .. member.note:gsub("|", "||") .. "\"|r" end
    else
        lines[#lines + 1] = "|cffb0b0b0Not on the guild roster|r"
    end
    if name == ns.player.name then
        lines[#lines + 1] = "|cff808080This is you|r"
    elseif member and member.addonOnline then
        lines[#lines + 1] = "|cff4fc3f7Guild Tales " .. (member.version or "") .. "|r"
    elseif member and member.hasAddon then
        lines[#lines + 1] = "|cff808080Guild Tales " .. (member.version or "") .. (card and card.source ~= "api" and card.seen and (", card from " .. ns.Feed.Ago(card.seen)) or "") .. "|r"
    elseif card and card.source ~= "api" and card.seen then
        lines[#lines + 1] = "|cff808080Card from " .. ns.Feed.Ago(card.seen) .. "|r"
    else
        lines[#lines + 1] = "|cff808080No Guild Tales|r"
    end
    -- A card that a guildmate handed over, because this client was offline when it was sent.
    if card and card.source ~= "api" and card.from and name ~= ns.player.name then
        lines[#lines + 1] = "|cff808080Card passed on by " .. card.from:gsub("|", "") .. "|r"
    end
    -- Gear and professions that came from Blizzard's site say so, and how old they are.
    if card and card.source == "api" then
        lines[#lines + 1] = "|cff808080Gear from Blizzard's site, as of " .. ns.Feed.Ago(card.seen) .. "|r"
        if card.from then lines[#lines + 1] = "|cff808080Shared by " .. card.from:gsub("|", "") .. "|r" end
    end
    frame.facts:SetText(table.concat(lines, "\n"))

    local isMe = name == ns.player.name
    local online = member and member.online
    frame.whisper:SetShown(not isMe and member ~= nil)
    frame.invite:SetShown(not isMe and member ~= nil)
    if frame.whisper.SetEnabled then frame.whisper:SetEnabled(online and true or false) end
    if frame.invite.SetEnabled then frame.invite:SetEnabled(online and true or false) end
end

-- What they've been up to: their best places on the trophy boards, then their latest
-- tales, in whatever room the professions leave.
local function FillLately(name, room)
    local lines = {}
    local places = {}
    for _, board in ipairs(ns.Stats.BOARDS) do
        local rows = ns.Stats.Board(board, false)
        for place = 1, math.min(#rows, 3) do
            if rows[place].name == name then
                places[#places + 1] = { place = place, title = board.title }
                break
            end
        end
    end
    table.sort(places, function(a, b) return a.place < b.place end)
    for i = 1, math.min(#places, 2) do
        lines[#lines + 1] = "|cffffd100#" .. places[i].place .. "|r " .. places[i].title
    end
    local tales = {}
    for _, tale in ipairs(ns.db.feed) do
        if tale.who == name and not tale.sample and ns.Feed.Visible(tale, nil) then tales[#tales + 1] = tale end
    end
    for _, tale in ipairs((ns.Feed.Bundle(tales))) do
        if #lines >= LATELY_LINES then break end
        lines[#lines + 1] = ns.Feed.Describe(tale) .. "  |cff808080" .. ns.Feed.Ago(tale.t) .. "|r"
    end

    local fits = math.floor((room - 40) / 17)
    local shown = math.max(0, math.min(#lines, fits))
    frame.latelyCard:SetShown(room >= 60)
    for i = 1, LATELY_LINES do
        latelyLines[i]:SetShown(i <= shown)
        if i <= shown then latelyLines[i]:SetText(lines[i]) end
    end
    frame.noLately:SetShown(shown == 0)
end

function ProfileUI.Refresh()
    if not frame or not frame:IsVisible() or not current then return end
    local member, card = Lookup(current)
    local name = member and member.name or current
    local class = (member and member.class) or (card and card.class)
    frame.heading:SetText("|c" .. ns.ClassHex(class) .. name .. "|r")
    frame.guild:SetText(member and (ns.GuildName() or "") or "")

    FillId(member, card, name)
    FillGear(card or NO_CARD)
    local profHeight = FillProfs(card or NO_CARD, card ~= nil, member)
    FillLately(name, SIDE_H - ID_H - 10 - profHeight - 10)
    Dress(card or NO_CARD, name, card ~= nil)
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

local function SavePosition()
    local point, _, relativePoint, x, y = frame:GetPoint(1)
    if point then
        ns.db.profileWindow = { point = point, relativePoint = relativePoint, x = x, y = y }
    end
end

local function Build()
    frame = Skin.Window("GuildTalesProfileFrame", "Guild Tales  |cffa0a0a0Profile|r", WIDTH, HEIGHT, ICON)
    frame:SetScale(ns.settings.scale or 1)
    frame.onMoved = SavePosition
    local saved = ns.db.profileWindow
    if type(saved) == "table" and saved.point then
        frame:SetPoint(saved.point, UIParent, saved.relativePoint or saved.point, saved.x or 0, saved.y or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 120, 0)
    end

    -- Header: the member's name, with their guild beside it.
    local heading = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", frame, "TOPLEFT", 64, -32)
    frame.heading = heading
    local guild = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    guild:SetPoint("LEFT", heading, "RIGHT", 10, -1)
    guild:SetTextColor(0.8, 0.8, 0.8)
    frame.guild = guild

    local ground = Skin.Ground(frame)
    ground:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, CONTENT_TOP)
    ground:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)
    local detail = CreateFrame("Frame", nil, frame)
    detail:SetPoint("TOPLEFT", ground, "TOPLEFT", 14, -10)
    detail:SetPoint("BOTTOMRIGHT", ground, "BOTTOMRIGHT", -14, 10)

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
    weapons[2]:SetPoint("TOP", doll, "TOP", 0, -PAD - dollH)
    weapons[1]:SetPoint("RIGHT", weapons[2], "LEFT", -SLOT_GAP, 0)
    weapons[3]:SetPoint("LEFT", weapons[2], "RIGHT", SLOT_GAP, 0)

    -- The model stands between the two columns, in the same kind of scene as the
    -- dressing room: left-drag turns, the wheel zooms, right-drag pans, and hovering
    -- shows the dressing room's buttons (zoom, turn, reset view). Its actors can be
    -- drawn as another race (SetModelByUnit's customRaceID).
    if EnsureScene() then
        scene:SetParent(doll)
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
    modelNote:SetPoint("TOP", doll, "TOP", 0, -PAD - dollH / 2 + 40)
    modelNote:SetWidth(220)
    modelNote:Hide()
    frame.modelNote = modelNote

    -- Let the hint grow to two lines. Single-line mode truncates at the newline.
    local modelHint = doll:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    modelHint:SetTextColor(1, 0.9, 0)
    modelHint:SetPoint("CENTER", weapons[2], "BOTTOM", 0, -17)
    modelHint:SetWidth(340)
    modelHint:SetJustifyH("CENTER")
    modelHint:SetWordWrap(true)
    modelHint:Hide()
    frame.modelHint = modelHint

    -- Matching the race, gender and tabard still leaves the stand-in's features.
    local customizationNote = doll:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    customizationNote:SetPoint("BOTTOM", doll, "BOTTOM", 0, 8)
    customizationNote:SetText("Customization may differ until you target this player nearby.")
    customizationNote:Hide()
    frame.customizationNote = customizationNote

    -- Who they are.
    local idCard = Skin.Card(detail)
    idCard:SetPoint("TOPLEFT", doll, "TOPRIGHT", 10, 0)
    idCard:SetPoint("TOPRIGHT", detail, "TOPRIGHT", 0, 0)
    idCard:SetHeight(ID_H)
    local what = idCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    what:SetPoint("TOPLEFT", idCard, "TOPLEFT", 12, -13)
    what:SetPoint("RIGHT", idCard, "RIGHT", -12, 0)
    what:SetJustifyH("LEFT")
    what:SetWordWrap(false)
    frame.what = what
    local facts = idCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    facts:SetPoint("TOPLEFT", what, "BOTTOMLEFT", 0, -8)
    facts:SetPoint("RIGHT", idCard, "RIGHT", -12, 0)
    facts:SetJustifyH("LEFT")
    facts:SetJustifyV("TOP")
    facts:SetSpacing(4)
    frame.facts = facts

    local whisper = Skin.Button(idCard, "Whisper", 100, 22, function()
        if current then ns.MemberMenu.Whisper(current) end
    end)
    whisper:SetPoint("BOTTOMLEFT", idCard, "BOTTOMLEFT", 12, 12)
    frame.whisper = whisper
    local invite = Skin.Button(idCard, "Invite", 100, 22, function()
        if current then ns.MemberMenu.Invite(current) end
    end)
    invite:SetPoint("LEFT", whisper, "RIGHT", 8, 0)
    frame.invite = invite

    -- Their professions, each with a bar.
    local profCard = Skin.Card(detail)
    profCard:SetPoint("TOPLEFT", idCard, "BOTTOMLEFT", 0, -10)
    profCard:SetPoint("TOPRIGHT", idCard, "BOTTOMRIGHT", 0, -10)
    profCard:SetHeight(62)
    frame.profCard = profCard
    local profTitle = profCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    profTitle:SetPoint("TOPLEFT", profCard, "TOPLEFT", 12, -12)
    profTitle:SetText("Professions")
    local noProfs = profCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    noProfs:SetPoint("TOPLEFT", profTitle, "BOTTOMLEFT", 0, -8)
    frame.noProfs = noProfs

    -- Trophy places and their latest tales, in the room that's left.
    local latelyCard = Skin.Card(detail)
    latelyCard:SetPoint("TOPLEFT", profCard, "BOTTOMLEFT", 0, -10)
    latelyCard:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", 0, 0)
    frame.latelyCard = latelyCard
    local latelyTitle = latelyCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    latelyTitle:SetPoint("TOPLEFT", latelyCard, "TOPLEFT", 12, -12)
    latelyTitle:SetText("Lately")
    for i = 1, LATELY_LINES do
        local line = latelyCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        line:SetPoint("TOPLEFT", latelyCard, "TOPLEFT", 12, -(34 + (i - 1) * 17))
        line:SetPoint("RIGHT", latelyCard, "RIGHT", -12, 0)
        line:SetJustifyH("LEFT")
        line:SetWordWrap(false)
        latelyLines[i] = line
    end
    local noLately = latelyCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    noLately:SetPoint("TOPLEFT", latelyTitle, "BOTTOMLEFT", 0, -8)
    noLately:SetText("No tales or trophies yet")
    frame.noLately = noLately

    frame:SetScript("OnShow", function()
        if current == ns.player.name then ns.Crew.Share(false) end -- your own card is current when you look
        ProfileUI.Refresh()
        if not ticker and C_Timer and C_Timer.NewTicker then ticker = C_Timer.NewTicker(1, Watch) end
    end)
    frame:SetScript("OnHide", function()
        if ticker then ticker:Cancel(); ticker = nil end
    end)
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------

-- Opens the window on a member (your own character if `name` is left out).
function ProfileUI.Show(name)
    if not ns.db then return end
    name = name or ns.player.name
    local member = ns.Members.Get(name)
    current = member and member.name or name
    if not frame then Build() end
    if frame:IsShown() then
        if current == ns.player.name then ns.Crew.Share(false) end
        ProfileUI.Refresh()
    else
        frame:Show()
    end
    if frame.Raise then frame:Raise() end
end

function ProfileUI.IsShown()
    return frame ~= nil and frame:IsShown()
end

function ProfileUI.ApplyScale()
    if frame then frame:SetScale(ns.settings.scale or 1) end
end

ns.Members.OnChange(function() ProfileUI.Refresh() end)
ns.Feed.OnChange(function() ProfileUI.Refresh() end)
ns.Stats.OnChange(function() ProfileUI.Refresh() end)
local function SawPlayer(unit)
    if PrepareBodies(unit) then Watch() end
end
ns.On("UPDATE_MOUSEOVER_UNIT", function() SawPlayer("mouseover") end)
ns.On("PLAYER_TARGET_CHANGED", function() SawPlayer("target") end)
ns.On("NAME_PLATE_UNIT_ADDED", SawPlayer)
ns.On("PLAYER_GUILD_UPDATE", SawPlayer) -- guild information can arrive after the nameplate
-- An item the game had to fetch has arrived: its quality colour can be drawn now.
ns.On("GET_ITEM_INFO_RECEIVED", function()
    if not frame or not frame:IsVisible() or not current then return end
    local _, card = Lookup(current)
    FillGear(card or NO_CARD)
end)
