-- /ft probe: checks which game features this client really has and shows the result
-- in a box you can copy from. Nothing here changes anything; it only looks.
local ADDON, ns = ...

local Probe = {}
ns.Probe = Probe

-- Functions Fish Tales uses now, then ones planned features would need.
local FUNCTIONS = {
    "C_ChatInfo.SendAddonMessage", "C_ChatInfo.RegisterAddonMessagePrefix", "C_ChatInfo.InChatMessagingLockdown",
    "issecretvalue", "canaccessvalue", "Ambiguate", "C_Timer.After", "C_Timer.NewTicker",
    "GetGuildInfo", "IsInGuild", "GetNumGuildMembers", "GetGuildRosterInfo", "C_GuildInfo.GuildRoster",
    "GetProfessions", "GetProfessionInfo", "C_TradeSkillUI.GetAllRecipeIDs",
    "GetAchievementInfo", "GetAchievementLink", "C_Traits.GetTraitCurrencyForAchievement", "ToggleLegacySystemUI",
    "C_Item.GetItemInfo", "C_Item.GetItemIconByID", "C_Item.GetItemQualityByID", "C_ClassColor.GetClassColor",
    "GetStatistic", "GetInventoryItemLink", "NotifyInspect", "UnitRace", "UnitSex", "IsFishingLoot",
    "C_CurrencyInfo.GetCurrencyInfo", "ChatFrameUtil.InsertLink", "ChatEdit_InsertLink",
    -- Moderation: who may remove data, and the guild info text as a shared blocklist.
    "GetGuildInfoText", "SetGuildInfoText", "CanEditGuildInfo", "IsGuildLeader", "CanGuildRemove",
    "CanEditMOTD", "GetGuildRosterMOTD", "CanEditOfficerNote", "CanViewOfficerNote",
    "C_GuildInfo.CanEditOfficerNote", "C_GuildInfo.CanViewOfficerNote", "C_GuildInfo.IsGuildOfficer",
    "C_GuildInfo.GuildControlGetRankFlags", "GuildControlGetRankFlags", "GuildControlGetNumRanks",
    "GuildControlGetRankName", "C_GuildInfo.GetGuildRankOrder", "C_GuildInfo.MemberExistsByName",
    "StaticPopup_Show", "MenuUtil.CreateContextMenu", "EasyMenu", "UIDropDownMenu_Initialize",
    -- The icon browser (/ft icons).
    "GetMacroIcons", "GetMacroItemIcons", "GetLooseMacroIcons", "GetLooseMacroItemIcons",
    "GetFileIDFromPath", "C_Spell.GetSpellInfo", "C_Item.GetItemInfoInstant",
    -- 0.6, the roster of everyone: roster details, the crest, menus, whispers and invites.
    "GuildRoster", "GetGuildRosterLastOnline", "GetGuildRosterShowOffline", "SetGuildRosterShowOffline",
    "GetGuildTabardFiles", "GetGuildLogoInfo", "C_GuildInfo.GetGuildTabardInfo",
    "SetLargeGuildTabardTextures", "SetSmallGuildTabardTextures", "SetDoubleGuildTabardTextures",
    "Menu.ModifyMenu", "C_PartyInfo.InviteUnit", "InviteUnit", "ChatFrameUtil.SendTell", "ChatFrame_SendTell",
    "TooltipDataProcessor.AddTooltipPostCall", "C_TooltipInfo.GetHyperlink",
    "GetAverageItemLevel", "GetSpecialization", "GetSpecializationInfo",
    "C_SpecializationInfo.GetSpecialization", "C_SpecializationInfo.GetSpecializationInfo",
    "C_ClassTalents.GetActiveConfigID", "C_Traits.GetConfigInfo", "C_TradeSkillUI.IsTradeSkillReady",
}

local EVENTS = {
    "CHAT_MSG_ADDON", "CHAT_MSG_LOOT", "CHAT_MSG_SKILL", "CHAT_MSG_SYSTEM", "PLAYER_LEVEL_UP",
    "SKILL_LINES_CHANGED", "ACHIEVEMENT_EARNED", "CRITERIA_UPDATE", "GUILD_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE",
    "PLAYER_EQUIPMENT_CHANGED", "INSPECT_READY", "ENCOUNTER_END", "BOSS_KILL", "PLAYER_DEAD", "LOOT_OPENED",
    "UPDATE_FACTION", "CURRENCY_DISPLAY_UPDATE", "TRAIT_CONFIG_UPDATED", "NEW_RECIPE_LEARNED",
    "GUILD_MOTD", "GUILD_RANKS_UPDATE", "QUEST_TURNED_IN", "SCREENSHOT_SUCCEEDED", "SCREENSHOT_FAILED",
}

-- What GetGuildRosterInfo returns on the retail client, in order. The probe prints what
-- Forever really gives in each place.
local ROSTER_FIELDS = {
    "name", "rankName", "rankIndex", "level", "classDisplayName", "zone", "publicNote", "officerNote",
    "isOnline", "status", "class", "achievementPoints", "achievementRank", "isMobile", "canSoR",
    "repStanding", "guid",
}

local STRINGS = { "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF", "LOOT_ITEM_CREATED_SELF", "ERR_SKILL_UP_SI", "ERR_FRIEND_OFFLINE_S" }

local KEEP_REPORTS = 4 -- how many past reports stay in the saved data

local window

local function Safe(value)
    if ns.IsSecret(value) then return "<secret>" end
    return tostring(value)
end

-- Keeps the last report in the saved data, so it can be read from the WTF folder
-- after a /reload or logout without copying it out of the game.
local function Save(key, text)
    if type(FishTalesDB) ~= "table" then return end
    FishTalesDB.probeReports = FishTalesDB.probeReports or {}
    FishTalesDB.probeReports[key] = { at = time and time() or 0, text = text }
    -- Earlier runs are kept too, so a second probe (say, inside a dungeon) doesn't
    -- replace the first before anyone has read it.
    local history = FishTalesDB.probeReports.history
    if type(history) ~= "table" then
        history = {}
        FishTalesDB.probeReports.history = history
    end
    history[#history + 1] = { at = time and time() or 0, text = text }
    while #history > KEEP_REPORTS do table.remove(history, 1) end
end

local function ShowReport(text)
    if not window then
        window = CreateFrame("Frame", "FishTalesProbeFrame", UIParent)
        window:SetSize(520, 420)
        window:SetPoint("CENTER")
        window:SetFrameStrata("DIALOG")
        window:EnableMouse(true)
        local bg = window:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.03, 0.06, 0.09, 0.97)

        local title = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 12, -10)
        title:SetText("Fish Tales probe - press Ctrl+C to copy, Escape to close")

        local scroll = CreateFrame("ScrollFrame", nil, window)
        scroll:SetPoint("TOPLEFT", 12, -32)
        scroll:SetPoint("BOTTOMRIGHT", -12, 12)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(self, delta)
            local range = self:GetVerticalScrollRange() or 0
            local to = (self:GetVerticalScroll() or 0) - delta * 40
            if to < 0 then to = 0 elseif to > range then to = range end
            self:SetVerticalScroll(to)
        end)

        local box = CreateFrame("EditBox", nil, scroll)
        box:SetMultiLine(true)
        box:SetAutoFocus(false)
        box:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
        box:SetWidth(496)
        box:SetScript("OnEscapePressed", function() window:Hide() end)
        scroll:SetScrollChild(box)
        window.box = box
        tinsert(UISpecialFrames, "FishTalesProbeFrame")
    end
    window.box:SetText(text)
    window:Show()
    window.box:SetFocus()
    window.box:HighlightText()
end

function Probe.Run()
    local out = {}
    local function add(line) out[#out + 1] = line end
    local missing = 0

    add("Fish Tales " .. ns.VERSION .. " probe")
    if GetBuildInfo then
        local version, build, _, interface = GetBuildInfo()
        add("client " .. Safe(version) .. " build " .. Safe(build) .. " interface " .. Safe(interface))
    end
    add("project " .. Safe(WOW_PROJECT_ID) .. "  locale " .. Safe(GetLocale and GetLocale()))
    add("guild " .. Safe(ns.GuildName()) .. "  in guild " .. Safe(ns.InGuild()))
    -- Where the probe ran: some answers differ in instances and fights.
    do
        local zone = GetRealZoneText and select(2, pcall(GetRealZoneText))
        local inside, kind
        if IsInInstance then
            local okInside, a, b = pcall(IsInInstance)
            if okInside then inside, kind = a, b end
        end
        local fighting = InCombatLockdown and select(2, pcall(InCombatLockdown))
        add("where " .. Safe(zone) .. "  instance " .. Safe(inside) .. " (" .. Safe(kind) .. ")  in a fight " .. Safe(fighting))
    end

    add("")
    add("FUNCTIONS")
    for _, path in ipairs(FUNCTIONS) do
        local found = type(ns.Resolve(path)) == "function"
        if not found then missing = missing + 1 end
        add((found and "  ok       " or "  MISSING  ") .. path)
    end

    add("")
    add("EVENTS")
    local tester = CreateFrame("Frame")
    for _, event in ipairs(EVENTS) do
        local found = pcall(tester.RegisterEvent, tester, event)
        if not found then missing = missing + 1 end
        add((found and "  ok       " or "  MISSING  ") .. event)
    end
    tester:UnregisterAllEvents()

    add("")
    add("GAME TEXT")
    for _, key in ipairs(STRINGS) do
        add("  " .. key .. " = " .. Safe(_G[key]))
    end

    add("")
    add("PROFESSIONS")
    if GetProfessions and GetProfessionInfo then
        local slots = { GetProfessions() }
        for slot = 1, 6 do
            if slots[slot] then
                local ok, name, _, skill, maxSkill, _, _, line = pcall(GetProfessionInfo, slots[slot])
                add("  slot " .. slot .. ": " .. (ok and (Safe(name) .. " " .. Safe(skill) .. "/" .. Safe(maxSkill) .. " line " .. Safe(line)) or "error"))
            end
        end
    else
        add("  not available")
    end

    add("")
    add("LEGACY")
    local consts = Constants and Constants.LegacyConsts
    if type(consts) == "table" then
        for key, value in pairs(consts) do
            add("  LegacyConsts." .. Safe(key) .. " = " .. Safe(value))
        end
    else
        add("  Constants.LegacyConsts not found")
    end
    local getCurrency = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo
    if getCurrency then
        local ok, info = pcall(getCurrency, 4225)
        if ok and type(info) == "table" then
            add("  currency 4225: " .. Safe(info.name) .. " quantity " .. Safe(info.quantity))
        else
            add("  currency 4225: no data")
        end
    end

    add("")
    add("MODEL")
    local okModel, testModel = pcall(CreateFrame, "DressUpModel")
    if okModel and testModel then
        for _, method in ipairs({ "SetUnit", "SetCustomRace", "Undress", "TryOn", "SetFacing", "ClearModel", "GetItemTransmogInfoList", "SetItemTransmogInfo" }) do
            add((testModel[method] and "  ok       " or "  MISSING  ") .. "DressUpModel:" .. method)
        end
        if testModel.SetUnit and testModel.SetCustomRace then
            pcall(testModel.SetUnit, testModel, "player")
            local okRace, errRace = pcall(testModel.SetCustomRace, testModel, 1, 0)
            add("  SetCustomRace(1, 0): " .. (okRace and "accepted" or ("error " .. Safe(errRace))))
        end
        add("  ItemUtil.CreateItemTransmogInfo " .. ((ItemUtil and ItemUtil.CreateItemTransmogInfo) and "ok" or "MISSING"))
        testModel:Hide()
        -- The newer model-scene actors may be able to draw other races.
        local okScene, scene = pcall(CreateFrame, "ModelScene")
        local actor = okScene and scene and scene.CreateActor and select(2, pcall(scene.CreateActor, scene))
        if type(actor) == "table" then
            for _, method in ipairs({ "SetCustomRace", "SetModelByUnit", "SetItemTransmogInfo", "Undress", "SetModelByCreatureDisplayID" }) do
                add((actor[method] and "  ok       " or "  MISSING  ") .. "ModelSceneActor:" .. method)
            end
        else
            add("  MISSING  ModelScene actor")
        end
        if okScene and scene then scene:Hide() end
    else
        add("  MISSING  DressUpModel frame type")
    end
    if UnitRace and UnitSex then
        add("  race " .. Safe((select(3, UnitRace("player")))) .. "  sex " .. Safe(UnitSex("player")))
    end

    add("  UnitName: " .. Safe((UnitName("player"))) .. " / " .. Safe((select(2, UnitName("player")))) .. "  shown as " .. Safe(ns.player.name))

    add("")
    add("GEAR (raw item strings)")
    if GetInventoryItemLink then
        for slot = 1, 19 do
            local okLink, link = pcall(GetInventoryItemLink, "player", slot)
            if okLink and type(link) == "string" and not ns.IsSecret(link) then
                local raw = link:match("|H([^|]+)|h") or (link:gsub("|", "!"))
                add("  " .. slot .. ": " .. raw .. "  ->  " .. Safe(ns.ItemString(link)))
            end
        end
    end
    local own = ns.Crew.Get(ns.player.name)
    if own and own.looks then
        local looks = {}
        for slot = 1, 19 do
            if own.looks[slot] then looks[#looks + 1] = slot .. "=" .. own.looks[slot] end
        end
        add("  looks: " .. table.concat(looks, " "))
    else
        add("  looks: none read")
    end

    add("")
    add("GUILD (for moderation)")
    -- A value as text; a table shows its fields, two levels deep at most.
    local function Show(value, depth)
        if ns.IsSecret(value) then return "<secret>" end
        if type(value) ~= "table" then return tostring(value) end
        if depth >= 2 then return "{...}" end
        local parts = {}
        for key, inner in pairs(value) do
            if type(inner) ~= "function" then
                if #parts >= 12 then
                    parts[#parts + 1] = "..."
                    break
                end
                parts[#parts + 1] = Show(key, 2) .. "=" .. Show(inner, depth + 1)
            end
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    -- Counts the results too, so a nil in the middle doesn't cut the list short.
    local function Results(...)
        return select("#", ...), { ... }
    end
    local function Call(label, path, ...)
        local fn = ns.Resolve(path)
        if type(fn) ~= "function" then
            add("  " .. label .. ": missing")
            return
        end
        local count, results = Results(pcall(fn, ...))
        if not results[1] then
            add("  " .. label .. ": error " .. Safe(results[2]))
            return
        end
        local parts = {}
        for i = 2, count do parts[#parts + 1] = Show(results[i], 0) end
        add("  " .. label .. ": " .. (#parts > 0 and table.concat(parts, ", ") or "(nothing)"))
        return results[2]
    end
    if GetGuildInfo then
        local okInfo, gName, rankName, rankIndex = pcall(GetGuildInfo, "player")
        if okInfo then add("  my rank: " .. Safe(rankName) .. " (index " .. Safe(rankIndex) .. ")  guild " .. Safe(gName)) end
    end
    if ns.Mod then
        add("  Fish Tales officer: " .. tostring(ns.Mod.IsOfficer()) .. " (top " .. ns.Mod.OfficerRanks() .. " ranks count)")
    end
    Call("IsGuildLeader", "IsGuildLeader")
    Call("CanGuildRemove", "CanGuildRemove")
    Call("CanEditGuildInfo", "CanEditGuildInfo")
    Call("CanEditMOTD", "CanEditMOTD")
    Call("CanEditOfficerNote", "CanEditOfficerNote")
    Call("C_GuildInfo.CanEditOfficerNote", "C_GuildInfo.CanEditOfficerNote")
    Call("C_GuildInfo.IsGuildOfficer", "C_GuildInfo.IsGuildOfficer")
    Call("GuildControlGetNumRanks", "GuildControlGetNumRanks")
    local numRanks = GuildControlGetNumRanks and select(2, pcall(GuildControlGetNumRanks))
    if type(numRanks) == "number" and not ns.IsSecret(numRanks) then
        for rank = 1, math.min(numRanks, 10) do
            local okName, rname = pcall(GuildControlGetRankName, rank)
            add("  rank " .. rank .. ": " .. (okName and Safe(rname) or "?"))
            local flags = ns.Resolve("C_GuildInfo.GuildControlGetRankFlags") or GuildControlGetRankFlags
            if flags then
                local res = { pcall(flags, rank) }
                if res[1] then
                    local list = res[2]
                    local bits = {}
                    if type(list) == "table" then
                        for i = 1, #list do bits[#bits + 1] = list[i] and "1" or "0" end
                    else
                        for i = 2, #res do bits[#bits + 1] = res[i] and "1" or "0" end
                    end
                    add("    flags: " .. table.concat(bits))
                else
                    add("    flags: error " .. Safe(res[2]))
                end
            end
        end
    end
    -- Roster rows: does each member's rank index come through?
    if GetNumGuildMembers and GetGuildRosterInfo then
        local okNum, total = pcall(GetNumGuildMembers)
        add("  roster members: " .. Safe(okNum and total))
        if okNum and type(total) == "number" and not ns.IsSecret(total) then
            for i = 1, math.min(total, 3) do
                local okRow, rname, rrank, rindex = pcall(GetGuildRosterInfo, i)
                add("  roster " .. i .. ": " .. (okRow and (Safe(rname) .. " / " .. Safe(rrank) .. " / index " .. Safe(rindex)) or "error"))
            end
        end
    end
    if GetGuildInfoText then
        local okText, infoText = pcall(GetGuildInfoText)
        if okText and type(infoText) == "string" and not ns.IsSecret(infoText) then
            local firstLine = infoText:match("^[^\n]*") or ""
            add("  info text: " .. #infoText .. " characters, first line: " .. firstLine:gsub("|", "!"):sub(1, 80))
        else
            add("  info text: " .. Safe(okText and infoText or "error"))
        end
    end

    -- 0.6 builds a roster of everyone on these. Run this once out in the world and,
    -- if you can, once inside a dungeon: the second shows whether the roster hides values there.
    add("")
    add("ROSTER (for 0.6)")
    Call("GetNumGuildMembers", "GetNumGuildMembers")
    Call("GetGuildRosterShowOffline", "GetGuildRosterShowOffline")
    if GetNumGuildMembers and GetGuildRosterInfo then
        local okNum, total = pcall(GetNumGuildMembers)
        if okNum and not ns.IsSecret(total) and type(total) == "number" then
            local named, hiding, onlineRows = 0, 0, 0
            local samples, wantOnline, wantOffline = {}, 2, 2
            for i = 1, total do
                local row = { pcall(GetGuildRosterInfo, i) }
                local hides = false
                for j = 2, 18 do
                    if row[j] ~= nil and ns.IsSecret(row[j]) then hides = true end
                end
                if hides then hiding = hiding + 1 end
                local name, online = row[2], row[10]
                if not ns.IsSecret(name) and type(name) == "string" and name ~= "" then
                    named = named + 1
                    if not ns.IsSecret(online) and (online == true or online == 1) then
                        onlineRows = onlineRows + 1
                        if wantOnline > 0 then
                            wantOnline = wantOnline - 1
                            samples[#samples + 1] = { index = i, row = row }
                        end
                    elseif wantOffline > 0 then
                        wantOffline = wantOffline - 1
                        samples[#samples + 1] = { index = i, row = row }
                    end
                end
            end
            add("  rows with a name: " .. named .. " of " .. total .. "  online: " .. onlineRows .. "  rows hiding a value: " .. hiding)
            for _, sample in ipairs(samples) do
                add("  row " .. sample.index .. ":")
                for j = 2, 18 do
                    local value = sample.row[j]
                    local shown
                    if ns.IsSecret(value) then
                        shown = "<secret>"
                    elseif (j == 8 or j == 9) and type(value) == "string" then
                        shown = "string, " .. #value .. " characters" -- notes can be personal: length only
                    else
                        shown = type(value) .. " " .. tostring(value):gsub("|", "!")
                    end
                    add("    " .. (j - 1) .. " " .. (ROSTER_FIELDS[j - 1] or "?") .. ": " .. shown)
                end
                Call("  last online (years, months, days, hours)", "GetGuildRosterLastOnline", sample.index)
            end
        end
    end
    if ns.Members then
        local d = ns.Members.Debug()
        add("  Fish Tales reads: " .. d.full .. " full, " .. d.partial .. " partial, " .. d.secret .. " hiding values, "
            .. d.empty .. " empty; last one " .. Safe(d.last) .. " (" .. Safe(d.named) .. " of " .. Safe(d.total) .. " rows)")
        add("  roster events " .. d.events .. ", requests " .. d.requests .. ", first full read "
            .. (d.firstFullAfter and (d.firstFullAfter .. " seconds after login") or "not yet"))
        add("  members known: " .. d.rows .. " live, " .. d.snapshot .. " saved; ready " .. tostring(d.ready))
        add("  info text lines: officers " .. Safe(d.officers) .. ", blocked " .. d.blocks .. ", links "
            .. (d.links ~= "" and d.links or "none"))
    end

    add("")
    add("CREST AND MESSAGE OF THE DAY")
    Call("GetGuildTabardFiles", "GetGuildTabardFiles")
    Call("GetGuildLogoInfo", "GetGuildLogoInfo")
    Call("C_GuildInfo.GetGuildTabardInfo(player)", "C_GuildInfo.GetGuildTabardInfo", "player")
    if GetGuildRosterMOTD then
        local okMotd, motd = pcall(GetGuildRosterMOTD)
        if okMotd and not ns.IsSecret(motd) and type(motd) == "string" then
            add("  message of the day: " .. #motd .. " characters" .. (motd:find("https?://") and ", holds a web address" or ""))
        else
            add("  message of the day: " .. Safe(okMotd and motd or "error"))
        end
    end

    add("")
    add("SPEC AND ITEM LEVEL")
    Call("GetAverageItemLevel", "GetAverageItemLevel")
    local spec = Call("GetSpecialization", "GetSpecialization")
    if not ns.IsSecret(spec) and type(spec) == "number" then
        Call("GetSpecializationInfo(" .. spec .. ")", "GetSpecializationInfo", spec)
    end
    local spec2 = Call("C_SpecializationInfo.GetSpecialization", "C_SpecializationInfo.GetSpecialization")
    if not ns.IsSecret(spec2) and type(spec2) == "number" then
        Call("C_SpecializationInfo.GetSpecializationInfo(" .. spec2 .. ")", "C_SpecializationInfo.GetSpecializationInfo", spec2)
    end
    Call("C_ClassTalents.GetActiveConfigID", "C_ClassTalents.GetActiveConfigID")

    -- For the crafting directory (0.8): can recipes be read with the profession window shut?
    add("")
    add("RECIPES (run once with the profession window closed, once with it open)")
    Call("C_TradeSkillUI.IsTradeSkillReady", "C_TradeSkillUI.IsTradeSkillReady")
    local allRecipes = ns.Resolve("C_TradeSkillUI.GetAllRecipeIDs")
    if type(allRecipes) == "function" then
        local okRecipes, ids = pcall(allRecipes)
        if okRecipes and not ns.IsSecret(ids) and type(ids) == "table" then
            add("  GetAllRecipeIDs: " .. #ids .. " recipes")
            -- Which profession the list belongs to, and how many of them this character knows.
            Call("C_TradeSkillUI.GetBaseProfessionInfo", "C_TradeSkillUI.GetBaseProfessionInfo")
            local recipeInfo = ns.Resolve("C_TradeSkillUI.GetRecipeInfo")
            if type(recipeInfo) == "function" then
                local answered, learned = 0, 0
                for i = 1, #ids do
                    local okInfo, recipe = pcall(recipeInfo, ids[i])
                    if okInfo and not ns.IsSecret(recipe) and type(recipe) == "table" then
                        answered = answered + 1
                        if not ns.IsSecret(recipe.learned) and recipe.learned == true then learned = learned + 1 end
                    end
                end
                add("  GetRecipeInfo: " .. answered .. " answered, " .. learned .. " learned")
            else
                add("  GetRecipeInfo: missing")
            end
        else
            add("  GetAllRecipeIDs: " .. Safe(okRecipes and ids or "error"))
        end
    end

    add("")
    add("CREW ONLINE: " .. #ns.Comms.Peers())
    -- Officer checks look up each sender's name on the roster, so the two spellings must match.
    if ns.Mod then
        local function RosterLine(name)
            local rank = ns.Mod.RankOf(name)
            return "  " .. Safe(name) .. ": " .. (rank and ("roster rank index " .. rank) or "NOT FOUND ON ROSTER")
        end
        add(RosterLine(ns.player.name) .. "  (you)")
        for _, peer in ipairs(ns.Comms.Peers()) do add(RosterLine(peer.name)) end
    end

    add("")
    add("SCREENSHOT")
    add("  Screenshot " .. (type(Screenshot) == "function" and "ok" or "MISSING"))
    local getCVar = ns.Resolve("C_CVar.GetCVar") or GetCVar
    if getCVar then
        for _, name in ipairs({ "screenshotFormat", "screenshotQuality" }) do
            local okVar, value = pcall(getCVar, name)
            add("  " .. name .. ": " .. Safe(okVar and value or "error"))
        end
    end

    local text = table.concat(out, "\n")
    Save("probe", text)
    ShowReport(text)
    ns.Print("probe done: " .. missing .. " missing. Copy the report from the window and send it along.")
end

---------------------------------------------------------------------------
-- /ft probe models: actually try to draw a race other than yours, wearing your gear,
-- by every route this client might have, and report what each route really loaded.
-- Each panel is labelled; the report says which model file each one ended up with.
---------------------------------------------------------------------------

-- Naked character bodies as creature displays (Human male 49 ... Tauren female 60).
local BODY_DISPLAY = { [1] = 49, [2] = 51, [3] = 53, [4] = 55, [5] = 57, [6] = 59 }

local modelWindow

local function FileID(object)
    if not object or not object.GetModelFileID then return "no GetModelFileID" end
    local ok, id = pcall(object.GetModelFileID, object)
    return ok and Safe(id) or "error"
end

-- One equipped item to try on, preferring slots that change the look a lot.
local function SampleItem()
    if not GetInventoryItemLink then return nil end
    for _, slot in ipairs({ 5, 7, 4, 1, 3, 10, 16 }) do
        local ok, link = pcall(GetInventoryItemLink, "player", slot)
        if ok and type(link) == "string" and not ns.IsSecret(link) then return link, slot end
    end
end

local function Panel(parent, index, label)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(150, 280)
    holder:SetPoint("TOPLEFT", 12 + (index - 1) * 158, -32)
    local bg = holder:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.12, 0.16, 0.2, 1)
    local text = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("BOTTOMLEFT", 4, 4)
    text:SetPoint("BOTTOMRIGHT", -4, 4)
    text:SetText(label)
    return holder
end

function Probe.Models()
    local out = {}
    local function add(line) out[#out + 1] = line end
    local myRace = UnitRace and select(3, UnitRace("player"))
    local mySex = UnitSex and UnitSex("player")
    local otherRace = (myRace == 1) and 2 or 1
    local sex01 = (mySex == 3) and 1 or 0
    local item, itemSlot = SampleItem()

    add("Fish Tales " .. ns.VERSION .. " model probe")
    if GetBuildInfo then add("client " .. Safe((GetBuildInfo())) .. " build " .. Safe(select(2, GetBuildInfo()))) end
    add("my race " .. Safe(myRace) .. " sex " .. Safe(mySex) .. "  trying race " .. otherRace .. " sex " .. sex01)
    add("item tried on: " .. (item and (itemSlot .. " " .. (item:match("|H([^|]+)|h") or "?")) or "none equipped"))

    if not modelWindow then
        modelWindow = CreateFrame("Frame", "FishTalesModelProbeFrame", UIParent)
        modelWindow:SetSize(1132, 330)
        modelWindow:SetPoint("CENTER")
        modelWindow:SetFrameStrata("DIALOG")
        modelWindow:EnableMouse(true)
        local bg = modelWindow:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.03, 0.06, 0.09, 0.97)
        local title = modelWindow:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 12, -10)
        title:SetText("Fish Tales model probe - Escape to close")
        tinsert(UISpecialFrames, "FishTalesModelProbeFrame")
    end
    if modelWindow.panels then
        for _, p in ipairs(modelWindow.panels) do p:Hide() end
    end
    modelWindow.panels = {}
    modelWindow:Show()

    local checks = {}

    -- A: the classic dressing room, told to change race.
    do
        local holder = Panel(modelWindow, 1, "A: DressUpModel + SetCustomRace")
        modelWindow.panels[#modelWindow.panels + 1] = holder
        local ok, m = pcall(CreateFrame, "DressUpModel", nil, holder)
        if ok and m then
            m:SetPoint("TOPLEFT", 0, 0)
            m:SetPoint("BOTTOMRIGHT", 0, 20)
            pcall(m.SetUnit, m, "player")
            local before = FileID(m)
            local result = "SetCustomRace missing"
            if m.SetCustomRace then
                local okRace, err = pcall(m.SetCustomRace, m, otherRace, sex01)
                result = okRace and "accepted" or ("error " .. Safe(err))
            end
            if m.Undress then pcall(m.Undress, m) end
            if item and m.TryOn then pcall(m.TryOn, m, item) end
            checks[#checks + 1] = function()
                add("A DressUpModel: SetCustomRace " .. result .. "; file before " .. before .. ", after " .. FileID(m))
            end
        else
            add("A DressUpModel: could not create")
        end
    end

    -- B: a model-scene actor built from you, then told to change race.
    do
        local holder = Panel(modelWindow, 2, "B: ModelScene actor + SetCustomRace")
        modelWindow.panels[#modelWindow.panels + 1] = holder
        local ok, scene = pcall(CreateFrame, "ModelScene", nil, holder)
        local actor = ok and scene and scene.CreateActor and select(2, pcall(scene.CreateActor, scene))
        if type(actor) == "table" then
            scene:SetPoint("TOPLEFT", 0, 0)
            scene:SetPoint("BOTTOMRIGHT", 0, 20)
            pcall(scene.SetCameraPosition, scene, 4, 0, 1.1)
            pcall(scene.SetCameraOrientationByYawPitchRoll, scene, math.pi, 0, 0)
            pcall(scene.SetCameraFieldOfView, scene, 0.6)
            local okUnit, errUnit = false, "SetModelByUnit missing"
            if actor.SetModelByUnit then okUnit, errUnit = pcall(actor.SetModelByUnit, actor, "player") end
            local before = FileID(actor)
            local result = "SetCustomRace missing"
            if actor.SetCustomRace then
                local okRace, err = pcall(actor.SetCustomRace, actor, otherRace, sex01)
                result = okRace and "accepted" or ("error " .. Safe(err))
            end
            if actor.Undress then pcall(actor.Undress, actor) end
            if item and actor.TryOn then pcall(actor.TryOn, actor, item) end
            checks[#checks + 1] = function()
                add("B ModelSceneActor: SetModelByUnit " .. (okUnit and "ok" or Safe(errUnit))
                    .. "; SetCustomRace " .. result .. "; file before " .. before .. ", after " .. FileID(actor)
                    .. "; TryOn " .. (actor.TryOn and "present" or "missing"))
            end
        else
            add("B ModelSceneActor: could not create")
        end
    end

    -- C: the other race's bare body as a creature display, then try gear on it.
    do
        local display = BODY_DISPLAY[otherRace] + sex01
        local holder = Panel(modelWindow, 3, "C: display " .. display .. " + TryOn")
        modelWindow.panels[#modelWindow.panels + 1] = holder
        local ok, m = pcall(CreateFrame, "DressUpModel", nil, holder)
        if ok and m and m.SetDisplayInfo then
            m:SetPoint("TOPLEFT", 0, 0)
            m:SetPoint("BOTTOMRIGHT", 0, 20)
            local okShow, errShow = pcall(m.SetDisplayInfo, m, display)
            local okTry, errTry = false, "no item"
            if item and m.TryOn then okTry, errTry = pcall(m.TryOn, m, item) end
            checks[#checks + 1] = function()
                add("C SetDisplayInfo(" .. display .. "): " .. (okShow and "ok" or Safe(errShow))
                    .. "; file " .. FileID(m) .. "; TryOn " .. (okTry and "accepted" or Safe(errTry)))
            end
        else
            add("C SetDisplayInfo: missing")
        end
    end

    -- D: a model-scene actor built from you with the race passed straight to SetModelByUnit
    -- (argument 7, customRaceID, added in retail 11.2.5), then your item put on afresh.
    do
        local holder = Panel(modelWindow, 4, "D: SetModelByUnit(customRaceID " .. otherRace .. ")")
        modelWindow.panels[#modelWindow.panels + 1] = holder
        local ok, scene = pcall(CreateFrame, "ModelScene", nil, holder)
        local actor = ok and scene and scene.CreateActor and select(2, pcall(scene.CreateActor, scene))
        if type(actor) == "table" and actor.SetModelByUnit then
            scene:SetPoint("TOPLEFT", 0, 0)
            scene:SetPoint("BOTTOMRIGHT", 0, 20)
            pcall(scene.SetCameraPosition, scene, 4, 0, 1.1)
            pcall(scene.SetCameraOrientationByYawPitchRoll, scene, math.pi, 0, 0)
            pcall(scene.SetCameraFieldOfView, scene, 0.6)
            local okUnit, res = pcall(actor.SetModelByUnit, actor, "player", false, true, false, true, false, otherRace)
            local unitResult = okUnit and ("returned " .. Safe(res)) or ("error " .. Safe(res))
            local dressResult = "no item"
            if item then
                if actor.Undress then pcall(actor.Undress, actor) end
                if actor.TryOn then
                    local okTry, errTry = pcall(actor.TryOn, actor, item)
                    dressResult = okTry and "TryOn accepted" or ("TryOn error " .. Safe(errTry))
                end
            end
            checks[#checks + 1] = function()
                add("D SetModelByUnit(player, ..., " .. otherRace .. "): " .. unitResult .. "; file " .. FileID(actor)
                    .. " (yours is 7478494 on A); " .. dressResult)
            end
        else
            add("D: ModelScene actor or SetModelByUnit missing")
        end
    end

    -- E, F: an undressed NPC body of a set race and sex (creature displays whose NPC
    -- appearance has no items, from Forever's own display tables: 139629-139656 is
    -- one per race and sex), then your item. G: race 95 has no bare body, so an NPC
    -- of that race with 3 items, undressed first. If gear goes onto these, any race
    -- and sex can be drawn.
    for i, test in ipairs({ { 139629, "Human male" }, { 139647, "Orc male" }, { 147923, "race 95 male, undressed" } }) do
        local display, label = test[1], test[2]
        local letter = ({ "E", "F", "G" })[i]
        local holder = Panel(modelWindow, 4 + i, letter .. ": NPC body " .. display .. "\n" .. label)
        modelWindow.panels[#modelWindow.panels + 1] = holder
        local ok, scene = pcall(CreateFrame, "ModelScene", nil, holder)
        local actor = ok and scene and scene.CreateActor and select(2, pcall(scene.CreateActor, scene))
        if type(actor) == "table" and actor.SetModelByCreatureDisplayID then
            scene:SetPoint("TOPLEFT", 0, 0)
            scene:SetPoint("BOTTOMRIGHT", 0, 30)
            pcall(scene.SetCameraPosition, scene, 4, 0, 1.1)
            pcall(scene.SetCameraOrientationByYawPitchRoll, scene, math.pi, 0, 0)
            pcall(scene.SetCameraFieldOfView, scene, 0.6)
            local okSet, res = pcall(actor.SetModelByCreatureDisplayID, actor, display, false)
            local setResult = okSet and ("returned " .. Safe(res)) or ("error " .. Safe(res))
            local dressResult = "no item"
            if actor.Undress then pcall(actor.Undress, actor) end
            if item and actor.TryOn then
                local okTry, errTry = pcall(actor.TryOn, actor, item)
                dressResult = okTry and ("TryOn returned " .. Safe(errTry)) or ("TryOn error " .. Safe(errTry))
            end
            checks[#checks + 1] = function()
                add(letter .. " SetModelByCreatureDisplayID(" .. display .. ", " .. label .. "): " .. setResult
                    .. "; file " .. FileID(actor) .. "; " .. dressResult)
            end
        else
            add(letter .. ": ModelScene actor or SetModelByCreatureDisplayID missing")
        end
    end

    -- Models load a moment later; read what each one really ended up with then.
    C_Timer.After(1.5, function()
        for _, check in ipairs(checks) do pcall(check) end
        add("")
        add("Now look at the seven panels: which show the other race, and which show your item?")
        add("E, F, G: is the body textured (skin, face, hair), is your item on it, and is G's own gear gone?")
        local text = table.concat(out, "\n")
        Save("models", text)
        ShowReport(text)
        if modelWindow then
            -- Keep the panels visible beside the report.
            modelWindow:ClearAllPoints()
            modelWindow:SetPoint("BOTTOM", UIParent, "CENTER", 0, 220)
        end
        ns.Print("model probe done. /reload afterwards so the report is saved to disk.")
    end)
end
