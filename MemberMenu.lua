-- What you can do with a guild member: open their profile, whisper, invite, copy their
-- name, and for officers the moderation actions. MemberMenu.Show(owner, name) puts
-- these in a right-click menu; the same first entries are added to the game's own
-- menus for a guildmate (chat names, unit frames, the guild window).
local ADDON, ns = ...

local MemberMenu = {}
ns.MemberMenu = MemberMenu

-- The game's menus for a player, by the names its menu system gives them.
local GAME_MENUS = {
    "MENU_UNIT_PLAYER", "MENU_UNIT_FRIEND", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER", "MENU_UNIT_TARGET",
    "MENU_UNIT_GUILD", "MENU_UNIT_COMMUNITIES_GUILD_MEMBER", "MENU_UNIT_CHAT_ROSTER",
}

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------

-- Opens a chat box addressed to them.
function MemberMenu.Whisper(name)
    local send = (ChatFrameUtil and ChatFrameUtil.SendTell) or ChatFrame_SendTell
    if send then pcall(send, name) end
end

function MemberMenu.Invite(name)
    local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    if invite then pcall(invite, name) end
end

-- Addons can't write to the clipboard, so this shows the text selected in a small box
-- to copy from. `title` says what it is ("Pookie Pal's name", "Discord").
function MemberMenu.Copy(title, text)
    if not (StaticPopupDialogs and StaticPopup_Show) then
        ns.Print(title .. ": " .. text)
        return
    end
    if not StaticPopupDialogs.GUILDTALES_COPY then
        local function Box(dialog)
            return (dialog.GetEditBox and dialog:GetEditBox()) or dialog.editBox or dialog.EditBox
        end
        StaticPopupDialogs.GUILDTALES_COPY = {
            text = "%s\n\nPress Ctrl+C to copy, then Escape.",
            button1 = CLOSE or "Close",
            hasEditBox = true,
            editBoxWidth = 300,
            OnShow = function(dialog, data)
                local box = Box(dialog)
                if not box then return end
                box:SetText(data or "")
                box:SetFocus()
                box:HighlightText()
            end,
            EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
            EditBoxOnEnterPressed = function(box) box:GetParent():Hide() end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
        }
    end
    StaticPopup_Show("GUILDTALES_COPY", title, nil, text)
end

function MemberMenu.CopyName(name)
    MemberMenu.Copy(name .. "'s name", name)
end

-- Officer actions ask first: a slip of the mouse in a menu shouldn't wipe someone.
local function Confirm(question, command)
    if not (StaticPopupDialogs and StaticPopup_Show) then
        ns.Mod.Command(command)
        return
    end
    if not StaticPopupDialogs.GUILDTALES_MOD_CONFIRM then
        StaticPopupDialogs.GUILDTALES_MOD_CONFIRM = {
            text = "%s\n\nThe moderation log (/gt mod log) records that you did it.",
            button1 = YES or "Yes",
            button2 = CANCEL or "Cancel",
            OnAccept = function(_, data) ns.Mod.Command(data) end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
        }
    end
    StaticPopup_Show("GUILDTALES_MOD_CONFIRM", question, nil, command)
end

---------------------------------------------------------------------------
-- The menu
---------------------------------------------------------------------------

-- Right-click menu for a member, anchored at the mouse. `owner` is the row clicked.
function MemberMenu.Show(owner, name)
    local member = ns.Members.Get(name)
    name = member and member.name or name
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        ns.ProfileUI.Show(name) -- no menus on this client: the profile has the buttons
        return
    end
    local isMe = name == ns.player.name
    local ok, err = pcall(MenuUtil.CreateContextMenu, owner, function(_, root)
        root:CreateTitle(name)
        root:CreateButton("View profile", function() ns.ProfileUI.Show(name) end)
        if not isMe then
            local whisper = root:CreateButton("Whisper", function() MemberMenu.Whisper(name) end)
            local invite = root:CreateButton("Invite", function() MemberMenu.Invite(name) end)
            if member and not member.online then
                if whisper and whisper.SetEnabled then whisper:SetEnabled(false) end
                if invite and invite.SetEnabled then invite:SetEnabled(false) end
            end
        end
        root:CreateButton("Copy name", function() MemberMenu.CopyName(name) end)

        if not isMe and ns.Mod.IsOfficer() then
            root:CreateDivider()
            root:CreateTitle("Officer")
            if ns.Mod.IsBlocked(name) then
                root:CreateButton("Unblock", function() ns.Mod.Command("unblock " .. name) end)
            else
                root:CreateButton("Block their Guild Tales data", function()
                    Confirm("Block " .. name .. "?\n\nEveryone's Guild Tales ignores their tales, card and trophy counts until an officer unblocks them.", "block " .. name)
                end)
            end
            root:CreateButton("Remove everything from them", function()
                Confirm("Remove everything from " .. name .. " for the whole guild?\n\nTheir tales, Guild Tales card and trophy counts are dropped by everyone online.", "wipe " .. name)
            end)
        end
    end)
    if not ok then
        geterrorhandler()(err)
        ns.ProfileUI.Show(name)
    end
end

---------------------------------------------------------------------------
-- The game's own menus
---------------------------------------------------------------------------

-- The guild member a game menu is about, or nil. The menu hands over a unit, or a
-- name that may carry a realm.
local function MemberFor(context)
    if type(context) ~= "table" then return nil end
    local unit, name = context.unit, context.name
    if unit and not ns.IsSecret(unit) and type(unit) == "string" then
        local shown = ns.UnitDisplayName(unit)
        local member = shown and ns.Members.Get(shown)
        if member then return member end
    end
    if name and not ns.IsSecret(name) and type(name) == "string" then
        return ns.Members.Get(name) or ns.Members.Get(ns.ShortName(name))
    end
    return nil
end

local function AddToGameMenu(_, root, context)
    local member = MemberFor(context)
    if not member then return end
    root:CreateDivider()
    root:CreateTitle("Guild Tales")
    root:CreateButton("View profile", function() ns.ProfileUI.Show(member.name) end)
    root:CreateButton("Copy name", function() MemberMenu.CopyName(member.name) end)
end

function MemberMenu.Start()
    if not (Menu and Menu.ModifyMenu) then return end
    for _, tag in ipairs(GAME_MENUS) do
        pcall(Menu.ModifyMenu, tag, function(...) pcall(AddToGameMenu, ...) end)
    end
end
