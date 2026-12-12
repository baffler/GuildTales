-- /gt probe: checks which game features this client really has and shows the result
-- in a box you can copy from. Nothing here changes anything; it only looks.
local ADDON, ns = ...

local Probe = {}
ns.Probe = Probe

-- Functions Guild Tales uses now, then ones planned features would need.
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
    -- The icon browser (/gt icons).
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
    if type(GuildTalesDB) ~= "table" then return end
    GuildTalesDB.probeReports = GuildTalesDB.probeReports or {}
    GuildTalesDB.probeReports[key] = { at = time and time() or 0, text = text }
    -- Earlier runs are kept too, so a second probe (say, inside a dungeon) doesn't
    -- replace the first before anyone has read it.
    local history = GuildTalesDB.probeReports.history
    if type(history) ~= "table" then
        history = {}
        GuildTalesDB.probeReports.history = history
    end
    history[#history + 1] = { at = time and time() or 0, text = text }
    while #history > KEEP_REPORTS do table.remove(history, 1) end
end

local function ShowReport(text)
    if not window then
        window = CreateFrame("Frame", "GuildTalesProbeFrame", UIParent)
        window:SetSize(520, 420)
        window:SetPoint("CENTER")
        window:SetFrameStrata("DIALOG")
        window:EnableMouse(true)
        local bg = window:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.03, 0.06, 0.09, 0.97)

        local title = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 12, -10)
        title:SetText("Guild Tales probe - press Ctrl+C to copy, Escape to close")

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
        tinsert(UISpecialFrames, "GuildTalesProbeFrame")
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

    add("Guild Tales " .. ns.VERSION .. " probe")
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
        add("  Guild Tales officer: " .. tostring(ns.Mod.IsOfficer()) .. " (top " .. ns.Mod.OfficerRanks() .. " ranks count)")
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
        add("  Guild Tales reads: " .. d.full .. " full, " .. d.partial .. " partial, " .. d.secret .. " hiding values, "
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
-- /gt probe models: actually try to draw a race other than yours, wearing your gear,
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

    add("Guild Tales " .. ns.VERSION .. " model probe")
    if GetBuildInfo then add("client " .. Safe((GetBuildInfo())) .. " build " .. Safe(select(2, GetBuildInfo()))) end
    add("my race " .. Safe(myRace) .. " sex " .. Safe(mySex) .. "  trying race " .. otherRace .. " sex " .. sex01)
    add("item tried on: " .. (item and (itemSlot .. " " .. (item:match("|H([^|]+)|h") or "?")) or "none equipped"))

    if not modelWindow then
        modelWindow = CreateFrame("Frame", "GuildTalesModelProbeFrame", UIParent)
        modelWindow:SetSize(1132, 330)
        modelWindow:SetPoint("CENTER")
        modelWindow:SetFrameStrata("DIALOG")
        modelWindow:EnableMouse(true)
        local bg = modelWindow:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.03, 0.06, 0.09, 0.97)
        local title = modelWindow:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 12, -10)
        title:SetText("Guild Tales model probe - Escape to close")
        tinsert(UISpecialFrames, "GuildTalesModelProbeFrame")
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

---------------------------------------------------------------------------
-- /gt probe recipes: what the client will say about this character's recipes, for
-- sharing them with the guild (0.8). The questions:
--   can they be read when the profession window was never opened this session?
--   what tells a known recipe from one still to learn?
--   can a client name a recipe from a profession its character doesn't have?
--   do the game's recipe numbers and names line up with Blizzard's site (the
--     companion's data), so both sources can sit in one directory?
-- Run it straight after starting the game, before opening a profession window, then
-- again after opening one.
---------------------------------------------------------------------------

-- Events to do with professions, counted from the moment the addon loads.
local RECIPE_EVENTS = {
    "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGING",
    "TRADE_SKILL_DATA_SOURCE_CHANGED", "TRADE_SKILL_UPDATE", "NEW_RECIPE_LEARNED", "CRAFT_SHOW", "CRAFT_UPDATE",
    "SKILL_LINES_CHANGED", "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB", "LEARNED_SPELL_IN_SKILL_LINE",
}
local RECIPE_FUNCTIONS = {
    "C_TradeSkillUI.IsTradeSkillReady", "C_TradeSkillUI.GetAllRecipeIDs", "C_TradeSkillUI.GetRecipeInfo",
    "C_TradeSkillUI.GetTradeSkillLineForRecipe", "C_TradeSkillUI.GetBaseProfessionInfo",
    "C_TradeSkillUI.GetChildProfessionInfo", "C_TradeSkillUI.GetProfessionInfoBySkillLineID",
    "C_TradeSkillUI.GetAllProfessionTradeSkillLines", "C_TradeSkillUI.GetTradeSkillLine",
    "C_TradeSkillUI.OpenTradeSkill", "C_TradeSkillUI.GetRecipeItemLink", "C_TradeSkillUI.GetRecipeOutputItemData",
    "C_TradeSkillUI.GetRecipeSchematic", "C_TradeSkillUI.IsRecipeProfessionLearned",
    "C_Spell.GetSpellName", "C_Spell.GetSpellInfo", "GetSpellInfo", "IsPlayerSpell", "IsSpellKnown",
    "IsSpellKnownOrOverridesKnown", "C_SpellBook.IsSpellKnown", "C_SpellBook.IsSpellInSpellBook",
    "GetNumTradeSkills", "GetTradeSkillInfo", "GetTradeSkillLine", "GetTradeSkillRecipeLink",
    "GetNumCrafts", "GetCraftInfo", "GetNumSkillLines", "GetSkillLineInfo",
    "C_Item.GetItemNameByID", "C_Item.GetItemInfoInstant",
}
-- One early recipe from each profession (its spell number in the original game), to
-- see what this client says about a profession the character may not have.
local KNOWN_RECIPES = {
    { 2657, "Smelt Copper (Mining)" }, { 3275, "Linen Bandage (First Aid)" }, { 2538, "Charred Wolf Meat (Cooking)" },
    { 2149, "Handstitched Leather Boots (Leatherworking)" }, { 2963, "Bolt of Linen Cloth (Tailoring)" },
    { 2660, "Rough Sharpening Stone (Blacksmithing)" }, { 3918, "Rough Blasting Powder (Engineering)" },
    { 2329, "Elixir of Lion's Strength (Alchemy)" }, { 7421, "Runed Copper Rod (Enchanting)" },
}
local KNOWN_CHECKS = { "IsPlayerSpell", "IsSpellKnown", "IsSpellKnownOrOverridesKnown", "C_SpellBook.IsSpellKnown", "C_SpellBook.IsSpellInSpellBook" }

local loadedAt = GetTime and GetTime() or 0
local fired, listening = {}, {}
do
    local counter = CreateFrame("Frame")
    counter:SetScript("OnEvent", function(_, event) fired[event] = (fired[event] or 0) + 1 end)
    for _, event in ipairs(RECIPE_EVENTS) do
        listening[event] = pcall(counter.RegisterEvent, counter, event)
    end
end

-- Calls a function by its path. Returns true and its results in a list (with their
-- count as n), or false and why not.
local function Counted(...)
    return { n = select("#", ...), ... }
end

local function Ask(path, ...)
    local fn = ns.Resolve(path)
    if type(fn) ~= "function" then return false, "missing" end
    local got = Counted(pcall(fn, ...))
    if not got[1] then return false, "error " .. Safe(got[2]) end
    local results = { n = got.n - 1 }
    for i = 2, got.n do results[i - 1] = got[i] end
    return true, results
end

-- A value as text; a table shows its fields (sorted), one level deep.
local function Fields(value, depth)
    if ns.IsSecret(value) then return "<secret>" end
    if type(value) == "string" then return "\"" .. value:gsub("|", "!"):sub(1, 60) .. "\"" end
    if type(value) ~= "table" then return tostring(value) end
    if (depth or 0) >= 1 then return "{...}" end
    local keys = {}
    for key in pairs(value) do
        if not ns.IsSecret(key) and type(value[key]) ~= "function" then keys[#keys + 1] = tostring(key) end
    end
    table.sort(keys)
    local parts = {}
    for i = 1, math.min(#keys, 24) do
        local inner = value[keys[i]]
        if inner == nil then inner = value[tonumber(keys[i])] end
        parts[#parts + 1] = keys[i] .. "=" .. Fields(inner, 1)
    end
    if #keys > 24 then parts[#parts + 1] = "..." end
    return "{" .. table.concat(parts, ", ") .. "}"
end

-- "name, 12, nil" for everything a call gave back.
local function Answer(ok, results)
    if not ok then return results end
    local parts = {}
    for i = 1, results.n do parts[i] = Fields(results[i]) end
    return #parts > 0 and table.concat(parts, ", ") or "(nothing)"
end

-- A plain string from a call's first result, or nil.
local function Text(ok, results, field)
    if not ok then return nil end
    local value = results[1]
    if field and not ns.IsSecret(value) and type(value) == "table" then value = value[field] end
    if ns.IsSecret(value) or type(value) ~= "string" or value == "" then return nil end
    return value
end

local function SpellName(id)
    return Text(Ask("C_Spell.GetSpellName", id)) or Text(Ask("C_Spell.GetSpellInfo", id), "name") or Text(Ask("GetSpellInfo", id))
end

-- How long a sorted list of numbers is on the wire as steps in base 36 ("2x,4,1a").
local function StepBytes(ids)
    local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
    local bytes, last = 0, 0
    for i, id in ipairs(ids) do
        local step, digits = id - last, 0
        last = id
        repeat
            digits = digits + 1
            step = math.floor(step / #DIGITS)
        until step == 0
        bytes = bytes + digits + (i > 1 and 1 or 0)
    end
    return bytes
end

local function Sample(list, max)
    local parts = {}
    for i = 1, math.min(#list, max) do parts[i] = list[i] end
    return table.concat(parts, "; ") .. (#list > max and ("; and " .. (#list - max) .. " more") or "")
end

function Probe.Recipes()
    local out = {}
    local function add(line) out[#out + 1] = line end

    add("Guild Tales " .. ns.VERSION .. " recipe probe")
    if GetBuildInfo then
        local version, build, _, interface = GetBuildInfo()
        add("client " .. Safe(version) .. " build " .. Safe(build) .. " interface " .. Safe(interface) .. "  locale " .. Safe(GetLocale and GetLocale()))
    end
    add("in a fight " .. Safe(InCombatLockdown and select(2, pcall(InCombatLockdown))))

    add("")
    add("THIS SESSION")
    add("  the addon loaded " .. math.floor((GetTime and GetTime() or 0) - loadedAt) .. " seconds ago (a /reload starts the count again)")
    local counts = {}
    for _, event in ipairs(RECIPE_EVENTS) do
        counts[#counts + 1] = event .. " " .. (listening[event] and (fired[event] or 0) or "MISSING")
    end
    add("  events since then: " .. table.concat(counts, ", "))
    add("  profession window opened since then: " .. (((fired.TRADE_SKILL_SHOW or 0) + (fired.CRAFT_SHOW or 0)) > 0 and "YES" or "no"))
    for _, name in ipairs({ "ProfessionsFrame", "TradeSkillFrame", "CraftFrame" }) do
        local window = _G[name]
        add("  " .. name .. ": " .. (type(window) == "table" and window.IsShown and (window:IsShown() and "open now" or "exists, closed") or "not made"))
    end
    add("  IsTradeSkillReady: " .. Answer(Ask("C_TradeSkillUI.IsTradeSkillReady")))

    add("")
    add("FUNCTIONS")
    for _, path in ipairs(RECIPE_FUNCTIONS) do
        add((type(ns.Resolve(path)) == "function" and "  ok       " or "  MISSING  ") .. path)
    end

    add("")
    add("PROFESSIONS")
    local lines = {} -- the skill-line numbers of this character's professions
    if GetProfessions and GetProfessionInfo then
        local slots = { GetProfessions() }
        for slot = 1, 6 do
            if slots[slot] then
                local ok, name, _, skill, maxSkill, _, _, line = pcall(GetProfessionInfo, slots[slot])
                add("  slot " .. slot .. ": " .. (ok and (Safe(name) .. " " .. Safe(skill) .. "/" .. Safe(maxSkill) .. " line " .. Safe(line)) or "error"))
                if ok and not ns.IsSecret(line) and type(line) == "number" then
                    lines[#lines + 1] = line
                    add("    GetProfessionInfoBySkillLineID: " .. Answer(Ask("C_TradeSkillUI.GetProfessionInfoBySkillLineID", line)))
                end
            end
        end
    else
        add("  GetProfessions not available")
    end
    add("  GetBaseProfessionInfo: " .. Answer(Ask("C_TradeSkillUI.GetBaseProfessionInfo")))
    add("  GetChildProfessionInfo: " .. Answer(Ask("C_TradeSkillUI.GetChildProfessionInfo")))
    add("  GetTradeSkillLine: " .. Answer(Ask("C_TradeSkillUI.GetTradeSkillLine")))
    add("  GetAllProfessionTradeSkillLines: " .. Answer(Ask("C_TradeSkillUI.GetAllProfessionTradeSkillLines")))

    -- The game's own list of recipes, and which of them this character knows.
    add("")
    add("THE GAME'S LIST")
    local learned, unlearned = {}, {} -- recipe ids
    local nameOf = {}                 -- [id] = the name GetRecipeInfo gave
    local byLine = {}                 -- [label] = { learned =, listed =, ids = {} }
    local lineLabels = {}
    local okIds, idsOrWhy = Ask("C_TradeSkillUI.GetAllRecipeIDs")
    local ids = okIds and idsOrWhy[1] or nil
    if ns.IsSecret(ids) or type(ids) ~= "table" then
        add("  GetAllRecipeIDs: " .. (okIds and Safe(ids) or tostring(idsOrWhy)))
        ids = {}
    else
        local low, high
        for i = 1, #ids do
            local id = ids[i]
            if not ns.IsSecret(id) and type(id) == "number" then
                low, high = math.min(low or id, id), math.max(high or id, id)
            end
        end
        add("  GetAllRecipeIDs: " .. #ids .. " recipes, numbered " .. Safe(low) .. " to " .. Safe(high))
        local answered, shownOne = 0, false
        for i = 1, #ids do
            local id = ids[i]
            local okInfo, info = Ask("C_TradeSkillUI.GetRecipeInfo", id)
            info = okInfo and info[1] or nil
            if not ns.IsSecret(info) and type(info) == "table" then
                answered = answered + 1
                local known = not ns.IsSecret(info.learned) and info.learned == true
                if known and not shownOne then
                    shownOne = true
                    add("  one learned recipe, as GetRecipeInfo gives it: " .. Fields(info))
                end
                if not ns.IsSecret(info.name) and type(info.name) == "string" then nameOf[id] = info.name end
                local list = known and learned or unlearned
                list[#list + 1] = id
                local okLine, line = Ask("C_TradeSkillUI.GetTradeSkillLineForRecipe", id)
                local label = okLine and Answer(true, line) or "line unknown"
                local group = byLine[label]
                if not group then
                    group = { learned = 0, listed = 0, ids = {} }
                    byLine[label] = group
                    lineLabels[#lineLabels + 1] = label
                end
                group.listed = group.listed + 1
                if known then
                    group.learned = group.learned + 1
                    group.ids[#group.ids + 1] = id
                end
            end
        end
        add("  GetRecipeInfo: " .. answered .. " answered, " .. #learned .. " learned, " .. #unlearned .. " not learned")
        table.sort(lineLabels)
        add("  by profession (what GetTradeSkillLineForRecipe says: line, name, parent line):")
        for _, label in ipairs(lineLabels) do
            add("    " .. label .. ": " .. byLine[label].learned .. " learned of " .. byLine[label].listed .. " listed")
        end
    end

    -- Without the list: does the spellbook know a recipe as a spell?
    add("")
    add("IS A RECIPE KNOWN, ASKED AS A SPELL")
    for _, path in ipairs(KNOWN_CHECKS) do
        if type(ns.Resolve(path)) ~= "function" then
            add("  " .. path .. ": missing")
        else
            local function Yes(list)
                local yes = 0
                for i = 1, #list do
                    local ok, results = Ask(path, list[i])
                    if ok and not ns.IsSecret(results[1]) and results[1] == true then yes = yes + 1 end
                end
                return yes
            end
            add("  " .. path .. ": yes for " .. Yes(learned) .. " of the " .. #learned .. " learned, and for " .. Yes(unlearned) .. " of the " .. #unlearned .. " not learned")
        end
    end

    add("")
    add("NAMING A RECIPE")
    local function Describe(id)
        local parts = { "spell name " .. Fields(SpellName(id)) }
        local okInfo, info = Ask("C_TradeSkillUI.GetRecipeInfo", id)
        info = okInfo and info[1] or nil
        if not ns.IsSecret(info) and type(info) == "table" then
            parts[#parts + 1] = "GetRecipeInfo name " .. Fields(info.name) .. " learned " .. Fields(info.learned)
        else
            parts[#parts + 1] = "GetRecipeInfo " .. (okInfo and "nothing" or tostring(info))
        end
        -- The spellbook's answer, which matters most while no profession window has been open.
        parts[#parts + 1] = "IsPlayerSpell " .. Answer(Ask("IsPlayerSpell", id))
        parts[#parts + 1] = "line " .. Answer(Ask("C_TradeSkillUI.GetTradeSkillLineForRecipe", id))
        local okLink, link = Ask("C_TradeSkillUI.GetRecipeItemLink", id)
        if okLink then parts[#parts + 1] = "item link " .. Fields(link[1]) end
        local okMade, made = Ask("C_TradeSkillUI.GetRecipeOutputItemData", id)
        made = okMade and made[1] or nil
        if not ns.IsSecret(made) and type(made) == "table" then
            local itemID = made.itemID
            parts[#parts + 1] = "makes item " .. Fields(itemID)
                .. (not ns.IsSecret(itemID) and type(itemID) == "number" and (" " .. Fields(Text(Ask("C_Item.GetItemNameByID", itemID)))) or "")
        end
        -- What the Crafting page's tooltip lists as its reagents.
        local okPlan, plan = Ask("C_TradeSkillUI.GetRecipeSchematic", id, false)
        plan = okPlan and plan[1] or nil
        if not ns.IsSecret(plan) and type(plan) == "table" and type(plan.reagentSlotSchematics) == "table" then
            local reagents = {}
            for _, slot in ipairs(plan.reagentSlotSchematics) do
                local first = type(slot) == "table" and type(slot.reagents) == "table" and slot.reagents[1]
                reagents[#reagents + 1] = Fields(type(slot) == "table" and slot.quantityRequired) .. "x "
                    .. Fields(type(first) == "table" and first.itemID) .. (type(slot) == "table" and slot.required == false and " (optional)" or "")
            end
            parts[#parts + 1] = "schematic makes " .. Fields(plan.quantityMin) .. "-" .. Fields(plan.quantityMax)
                .. ", reagents " .. (#reagents > 0 and table.concat(reagents, ", ") or "none")
        elseif okPlan then
            parts[#parts + 1] = "schematic " .. Fields(plan)
        end
        return table.concat(parts, "; ")
    end
    add("  some this character has learned:")
    local every = math.max(1, math.floor(#learned / 6)) -- six of them, spread over the list
    for i = 1, math.min(#learned, 6) do
        local id = learned[(i - 1) * every + 1]
        add("    " .. id .. ": " .. Describe(id))
    end
    add("  one early recipe from each profession, yours or not:")
    for _, known in ipairs(KNOWN_RECIPES) do
        add("    " .. known[1] .. " (" .. known[2] .. "): " .. Describe(known[1]))
    end

    -- Blizzard's site lists this character's recipes too, by its own numbers. Do the
    -- numbers mean the same thing here, and if not, do the names?
    add("")
    add("AGAINST BLIZZARD'S SITE (the companion's data)")
    local sheet = ns.Companion and ns.Companion.Get(ns.player.name)
    if not sheet or type(sheet.recipes) ~= "table" then
        add("  no sheet with recipes for this character: " .. (sheet and "its sheet lists none" or "no companion data, or this character isn't in it"))
    else
        local onSheet, sheetNames, unnamed = 0, {}, 0
        local sameNumber, otherName = 0, {}
        for profId, list in pairs(sheet.recipes) do
            add("  profession " .. profId .. " (" .. Safe(ns.Companion.ProfessionName(profId)) .. "): " .. #list .. " recipes on the sheet")
            for _, id in ipairs(list) do
                onSheet = onSheet + 1
                local name = ns.Companion.RecipeName(id)
                if name then
                    sheetNames[name:lower()] = name
                    -- The same number in the game: is it the same recipe?
                    local inGame = nameOf[id] or SpellName(id)
                    if inGame and inGame:lower() == name:lower() then
                        sameNumber = sameNumber + 1
                    elseif #otherName < 40 then
                        otherName[#otherName + 1] = id .. " site " .. Fields(name) .. " game " .. Fields(inGame)
                    end
                else
                    unnamed = unnamed + 1
                end
            end
        end
        add("  on the sheet: " .. onSheet .. " recipes (" .. unnamed .. " without a name)")
        add("  same numbers? the game gives the same name for " .. sameNumber .. " of them")
        if #otherName > 0 then add("    differ: " .. Sample(otherName, 6)) end
        local learnedNames, matched, notOnSheet = {}, 0, {}
        for _, id in ipairs(learned) do
            local name = nameOf[id] or SpellName(id)
            if name then
                learnedNames[name:lower()] = true
                if sheetNames[name:lower()] then matched = matched + 1 else notOnSheet[#notOnSheet + 1] = name end
            end
        end
        add("  same names? " .. matched .. " of the " .. #learned .. " learned in the game are on the sheet by name")
        if #notOnSheet > 0 then add("    learned but not on the sheet: " .. Sample(notOnSheet, 10)) end
        local notLearned = {}
        for lower, name in pairs(sheetNames) do
            if not learnedNames[lower] then notLearned[#notLearned + 1] = name end
        end
        table.sort(notLearned)
        add("    on the sheet but not in the game's learned list: " .. (#notLearned > 0 and Sample(notLearned, 10) or "none"))
    end

    add("")
    add("WHAT SHARING WOULD COST (learned recipes as steps in base 36, 200 bytes a message)")
    if #learned == 0 then add("  nothing learned was found") end
    for _, label in ipairs(lineLabels) do
        local group = byLine[label]
        if #group.ids > 0 then
            table.sort(group.ids)
            local bytes = StepBytes(group.ids)
            add("  " .. label .. ": " .. #group.ids .. " recipes, " .. bytes .. " bytes, " .. math.ceil(bytes / 200) .. " message(s)")
        end
    end

    local text = table.concat(out, "\n")
    Save("recipes", text)
    ShowReport(text)
    ns.Print("recipe probe done" .. (((fired.TRADE_SKILL_SHOW or 0) + (fired.CRAFT_SHOW or 0)) > 0 and " (a profession window has been open this session)" or " (no profession window opened yet this session)")
        .. ". /reload afterwards so the report is saved to disk.")
end

---------------------------------------------------------------------------
-- /gt probe calendar: what the game's calendar tells an addon, for the Events page
-- (Events.lua). It reads the months around this one and the game's own list of guild
-- events, and says what Events.lua made of them.
---------------------------------------------------------------------------

local CALENDAR_EVENTS = {
    "CALENDAR_UPDATE_EVENT_LIST", "CALENDAR_UPDATE_GUILD_EVENTS", "CALENDAR_UPDATE_EVENT", "CALENDAR_NEW_EVENT",
    "CALENDAR_UPDATE_INVITE_LIST", "CALENDAR_OPEN_EVENT", "CALENDAR_CLOSE_EVENT", "CALENDAR_UPDATE_PENDING_INVITES",
    "CALENDAR_ACTION_PENDING",
}
local CALENDAR_FUNCTIONS = {
    "C_Calendar.OpenCalendar", "C_Calendar.GetMonthInfo", "C_Calendar.SetAbsMonth", "C_Calendar.SetMonth",
    "C_Calendar.GetNumDayEvents", "C_Calendar.GetDayEvent", "C_Calendar.OpenEvent", "C_Calendar.CloseEvent",
    "C_Calendar.GetEventInfo",
    "C_Calendar.GetNumInvites", "C_Calendar.EventGetInvite", "C_Calendar.GetNumGuildEvents",
    "C_Calendar.GetGuildEventInfo", "C_Calendar.GetGuildEventSelectionInfo", "C_Calendar.GetNumPendingInvites",
    "C_Calendar.CanAddEvent", "C_Calendar.CreateGuildSignUpEvent", "C_Calendar.CreateGuildAnnouncementEvent",
    "C_Calendar.AddEvent", "C_Calendar.EventSignUp", "C_Calendar.EventSetInviteStatus",
    "C_DateAndTime.GetCurrentCalendarTime", "GameTime_GetFormattedTime",
    "Calendar_LoadUI", "Calendar_Show", "Calendar_Toggle", "ToggleCalendar", "CalendarFrame_Update",
    "ShowUIPanel", "C_AddOns.LoadAddOn",
}

local calendarFired, calendarListening = {}, {}
do
    local counter = CreateFrame("Frame")
    counter:SetScript("OnEvent", function(_, event) calendarFired[event] = (calendarFired[event] or 0) + 1 end)
    for _, event in ipairs(CALENDAR_EVENTS) do
        calendarListening[event] = pcall(counter.RegisterEvent, counter, event)
    end
end

function Probe.Calendar()
    local out = {}
    local function add(line) out[#out + 1] = line end

    add("Guild Tales " .. ns.VERSION .. " calendar probe")
    if GetBuildInfo then
        local version, build, _, interface = GetBuildInfo()
        add("client " .. Safe(version) .. " build " .. Safe(build) .. " interface " .. Safe(interface) .. "  locale " .. Safe(GetLocale and GetLocale()))
    end
    add("in a fight " .. Safe(InCombatLockdown and select(2, pcall(InCombatLockdown))))

    add("")
    add("THIS SESSION")
    local counts = {}
    for _, event in ipairs(CALENDAR_EVENTS) do
        counts[#counts + 1] = event .. " " .. (calendarListening[event] and (calendarFired[event] or 0) or "MISSING")
    end
    add("  events since the addon loaded: " .. table.concat(counts, ", "))
    add("  CalendarFrame: " .. (type(CalendarFrame) == "table" and CalendarFrame.IsShown and (CalendarFrame:IsShown() and "open now" or "exists, closed") or "not made"))

    add("")
    add("FUNCTIONS")
    for _, path in ipairs(CALENDAR_FUNCTIONS) do
        add((type(ns.Resolve(path)) == "function" and "  ok       " or "  MISSING  ") .. path)
    end
    add("  Enum.CalendarStatus: " .. Fields(Enum and Enum.CalendarStatus))
    add("  Enum.CalendarEventType: " .. Fields(Enum and Enum.CalendarEventType))

    add("")
    add("NOW")
    add("  GetCurrentCalendarTime: " .. Answer(Ask("C_DateAndTime.GetCurrentCalendarTime")))
    add("  GetMonthInfo(0), the month the game's calendar shows: " .. Answer(Ask("C_Calendar.GetMonthInfo", 0)))
    add("  GetNumPendingInvites: " .. Answer(Ask("C_Calendar.GetNumPendingInvites")))

    -- The months around the one the calendar shows, a day at a time: how many entries
    -- of each kind, and the guild's own in full.
    add("")
    add("MONTHS (offsets from the month the calendar shows)")
    local samples = 0
    for offset = -1, 3 do
        local ok, results = Ask("C_Calendar.GetMonthInfo", offset)
        local info = ok and results[1]
        if ns.IsSecret(info) or type(info) ~= "table" or type(info.numDays) ~= "number" then
            add("  offset " .. offset .. ": GetMonthInfo gave " .. Answer(ok, results))
        else
            local kinds, total, failed = {}, 0, nil
            local guild = {}
            for day = 1, info.numDays do
                local got, count = Ask("C_Calendar.GetNumDayEvents", offset, day)
                count = got and count[1]
                if ns.IsSecret(count) or type(count) ~= "number" then
                    failed = failed or ("day " .. day .. ": GetNumDayEvents gave " .. Safe(count))
                    count = 0
                end
                for index = 1, count do
                    local read, raw = Ask("C_Calendar.GetDayEvent", offset, day, index)
                    raw = read and raw[1]
                    if ns.IsSecret(raw) or type(raw) ~= "table" then
                        failed = failed or ("day " .. day .. " entry " .. index .. ": " .. Safe(raw))
                    else
                        local kind = Safe(raw.calendarType)
                        kinds[kind] = (kinds[kind] or 0) + 1
                        total = total + 1
                        if kind:find("GUILD", 1, true) or kind == "PLAYER" or kind == "COMMUNITY_EVENT" then
                            guild[#guild + 1] = { day = day, index = index, raw = raw }
                        end
                    end
                end
            end
            local parts = {}
            for kind, count in pairs(kinds) do parts[#parts + 1] = kind .. " " .. count end
            table.sort(parts)
            add("  offset " .. offset .. " = " .. Safe(info.month) .. "/" .. Safe(info.year) .. ", " .. info.numDays .. " days: "
                .. total .. " entries" .. (#parts > 0 and (" (" .. table.concat(parts, ", ") .. ")") or ""))
            if failed then add("    COULD NOT READ " .. failed) end
            for _, entry in ipairs(guild) do
                if samples < 8 then
                    samples = samples + 1
                    add("    day " .. entry.day .. " entry " .. entry.index .. ": " .. Fields(entry.raw))
                    add("      startTime " .. Fields(entry.raw.startTime))
                end
            end
        end
    end

    -- The game's own short list of guild events (the old guild window showed it).
    add("")
    add("THE GAME'S GUILD EVENT LIST")
    local ok, results = Ask("C_Calendar.GetNumGuildEvents")
    add("  GetNumGuildEvents: " .. Answer(ok, results))
    local listed = ok and results[1]
    if not ns.IsSecret(listed) and type(listed) == "number" then
        for index = 1, math.min(listed, 4) do
            add("  " .. index .. ": " .. Answer(Ask("C_Calendar.GetGuildEventInfo", index)))
            add("     where: " .. Answer(Ask("C_Calendar.GetGuildEventSelectionInfo", index)))
        end
    end

    add("")
    add("WHAT GUILD TALES READ (Events.lua)")
    if ns.Events then
        local debug = ns.Events.Debug()
        add("  supported " .. Safe(debug.supported) .. ", calendar received " .. Safe(debug.received) .. ", months held " .. Safe(debug.months))
        add("  descriptions: events opened and read " .. Safe(debug.fetched) .. ", unanswered " .. Safe(debug.missed)
            .. ", with a description " .. Safe(debug.described) .. ", still to read " .. Safe(debug.queued)
            .. (debug.fetching and ", one open now" or ""))
        add("  the open event, GetEventInfo: " .. Answer(Ask("C_Calendar.GetEventInfo")))
        local now = ns.Events.Now()
        add("  now " .. now.year .. "-" .. now.month .. "-" .. now.day .. " " .. ns.Events.Clock(now.hour, now.minute)
            .. ", a " .. ns.Events.Weekday(now.year, now.month, now.day))
        local year, month = now.year, now.month
        for _ = 1, 4 do
            local events = ns.Events.Month(year, month)
            local titles = {}
            for i, event in ipairs(events) do
                titles[i] = event.day .. " " .. ns.Events.Clock(event.hour, event.minute) .. " " .. Fields(event.title)
                    .. " (" .. ns.Events.TypeLabel(event) .. ", status " .. Safe(event.status) .. ", by " .. Safe(event.by) .. ")"
            end
            add("  " .. ns.Events.MonthName(month) .. " " .. year .. ": " .. #events .. (#events == 1 and " event" or " events"))
            if #titles > 0 then add("    " .. Sample(titles, 6)) end
            month = month + 1
            if month > 12 then year, month = year + 1, 1 end
        end
    else
        add("  Events.lua isn't loaded")
    end

    local text = table.concat(out, "\n")
    Save("calendar", text)
    ShowReport(text)
    ns.Print("calendar probe done. /reload afterwards so the report is saved to disk.")
end

---------------------------------------------------------------------------
-- /gt probe tabard: how the game's Guild & Communities window draws the guild's
-- emblem (its portrait and the banner on its list), to match Guild Tales to it.
---------------------------------------------------------------------------

local function Region(add, label, region, anchor)
    if type(region) ~= "table" or not region.GetObjectType then return end
    local kind = region:GetObjectType()
    local line = "  " .. label .. " (" .. kind .. ")"
    if region.GetSize then
        local w, h = region:GetSize()
        line = line .. string.format(" %.1f x %.1f", tonumber(w) or 0, tonumber(h) or 0)
    end
    if region.IsShown then line = line .. (region:IsShown() and "" or " hidden") end
    add(line)
    if kind == "Texture" or kind == "MaskTexture" then
        local atlas = region.GetAtlas and region:GetAtlas()
        add("    atlas " .. Safe(atlas) .. "  file " .. Safe(region.GetTexture and region:GetTexture())
            .. "  layer " .. Safe(region.GetDrawLayer and region:GetDrawLayer()))
        if region.GetTexCoord then
            local coords = { region:GetTexCoord() }
            for i, v in ipairs(coords) do coords[i] = string.format("%.3f", tonumber(v) or 0) end
            add("    texcoords " .. table.concat(coords, " "))
        end
        if region.GetVertexColor then
            local r, g, b, a = region:GetVertexColor()
            add(string.format("    colour %.2f %.2f %.2f %.2f", tonumber(r) or 0, tonumber(g) or 0, tonumber(b) or 0, tonumber(a) or 0))
        end
    end
    if region.GetNumPoints then
        for i = 1, region:GetNumPoints() do
            local point, relativeTo, relativePoint, x, y = region:GetPoint(i)
            local name = relativeTo and relativeTo.GetDebugName and relativeTo:GetDebugName() or "?"
            if relativeTo == anchor then name = "its frame" end
            add(string.format("    %s to %s %s %.1f %.1f", Safe(point), name, Safe(relativePoint), tonumber(x) or 0, tonumber(y) or 0))
        end
    end
end

-- Every table field of `frame` and its children whose name mentions the tabard, the
-- emblem, the banner or the portrait, a few levels down.
local function Walk(add, frame, path, depth, seen)
    if depth > 6 or type(frame) ~= "table" or seen[frame] then return end
    seen[frame] = true
    for key, value in pairs(frame) do
        if type(key) == "string" and type(value) == "table" and value.GetObjectType then
            local lower = key:lower()
            if lower:find("tabard") or lower:find("emblem") or lower:find("banner") or lower:find("portrait") then
                Region(add, path .. "." .. key, value, frame)
            end
        end
    end
    if frame.GetChildren then
        for _, child in ipairs({ frame:GetChildren() }) do
            local name = child.GetDebugName and child:GetDebugName() or "?"
            Walk(add, child, name, depth + 1, seen)
        end
    end
end

function Probe.Tabard()
    local out = {}
    local function add(line) out[#out + 1] = line end
    add("GUILD EMBLEM PROBE")
    add("in a guild: " .. Safe(IsInGuild and IsInGuild()) .. "   SetLargeGuildTabardTextures: " .. Safe(SetLargeGuildTabardTextures ~= nil)
        .. "   SetSmallGuildTabardTextures: " .. Safe(SetSmallGuildTabardTextures ~= nil))
    for _, atlas in ipairs({ "communities-guildbanner-background", "communities-guildbanner-border",
        "guildfinder-card-guildbanner-background", "guildfinder-card-guildbanner-border" }) do
        local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
        add("atlas " .. atlas .. ": " .. (info and string.format("%s x %s", Safe(info.width), Safe(info.height)) or "missing"))
    end
    add("")
    add("THE GUILD & COMMUNITIES WINDOW (open it on the guild first)")
    if CommunitiesFrame then
        Walk(add, CommunitiesFrame, "CommunitiesFrame", 0, {})
    else
        add("  not loaded: open the guild window, then run this again")
    end
    add("")
    add("GUILD TALES")
    local frame = _G.GuildTalesFrame
    if frame and frame.crest then
        Region(add, "portrait", frame.crest.portrait, frame)
        Region(add, "disk", frame.crest.back, frame)
        Region(add, "emblem", frame.crest.emblem, frame)
    else
        add("  open the Guild Tales window first to include its portrait")
    end
    local text = table.concat(out, "\n")
    Save("tabard", text)
    ShowReport(text)
    ns.Print("emblem probe done. /reload afterwards so the report is saved to disk.")
end
