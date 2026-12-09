-- Minimap button: click to open the Daily Catch, drag to move it around the minimap.
-- A small gold number counts tales that arrived while the window was closed.
--
-- Tray and bag addons (that gather minimap buttons into one place) take the button
-- over by reparenting or re-anchoring it. Once that happens this file never moves or
-- shows it again; only the unread count keeps updating.
local ADDON, ns = ...

local Mini = {}
ns.Minimap = Mini

local button
local unread = 0

-- true while the button still sits on the minimap where we put it.
local function OnMinimap()
    if button:GetParent() ~= Minimap then return false end
    local n = button.GetNumPoints and button:GetNumPoints() or 0
    if n == 0 then return true end
    local _, relativeTo = button:GetPoint(1)
    return relativeTo == Minimap
end

local function Place()
    if not OnMinimap() then return end
    local angle = math.rad(ns.settings.minimapAngle or 215)
    local radius = (Minimap:GetWidth() / 2) + 5
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function FollowCursor()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    if not (mx and my and cx and cy and scale and scale > 0) then return end
    ns.settings.minimapAngle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
    Place()
end

local function Tooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Guild Tales", 1, 1, 1)
    if unread > 0 then
        GameTooltip:AddLine(unread .. " new " .. (unread == 1 and "tale" or "tales"), 1, 0.82, 0)
    end
    GameTooltip:AddLine("Click to open " .. ns.Members.FeedName(), 1, 1, 1)
    if OnMinimap() then GameTooltip:AddLine("Drag to move this button", 0.6, 0.6, 0.6) end
    GameTooltip:Show()
end

local function Build()
    if not Minimap then return end
    button = CreateFrame("Button", "GuildTalesMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("AnyUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture(136477) -- Interface\Minimap\UI-Minimap-ZoomButton-Highlight

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetSize(24, 24)
    background:SetTexture(136467) -- Interface\Minimap\UI-Minimap-Background
    background:SetPoint("CENTER", button, "CENTER", 0, 1)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetTexture(ns.ICON)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon:SetPoint("CENTER", button, "CENTER", 0, 1)

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(50, 50)
    border:SetTexture(136430) -- Interface\Minimap\MiniMap-TrackingBorder
    border:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)

    local count = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 1, -1)
    count:SetTextColor(1, 0.82, 0)
    button.count = count

    button:SetScript("OnClick", function() ns.UI.Toggle() end)
    button:SetScript("OnDragStart", function(self)
        if OnMinimap() then self:SetScript("OnUpdate", FollowCursor) end
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", Tooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function UpdateCount()
    if not button then return end
    if unread > 0 then
        button.count:SetText(unread > 9 and "9+" or tostring(unread))
    else
        button.count:SetText("")
    end
end

-- The "minimap button" setting changed. A tray addon that holds the button decides
-- when it shows, so only hiding is passed on to it.
function Mini.Update()
    if not button then return end
    if not ns.settings.minimap then
        button:Hide()
    elseif OnMinimap() then
        button:Show()
        Place()
    end
    UpdateCount()
end

function Mini.ClearUnread()
    unread = 0
    UpdateCount()
end

function Mini.Start()
    if button then return end
    Build()
    if not button then return end
    button:SetShown(ns.settings.minimap and true or false)
    Place()
    UpdateCount()
end

-- Catch-up tales count too: "9+" after a weekend away is the point.
ns.Feed.OnChange(function(tale, reason)
    -- Changes found at login aren't counted either: the away summary tells of them.
    if reason ~= "add" or not tale or tale.own or tale.sample or tale.away then return end
    -- Guild news (joins, leaves and the like) has its own tab and isn't counted here.
    if ns.UI.IsFeedShown() or not ns.Feed.Visible(tale, nil) or ns.Feed.IsGuildNews(tale) then return end
    unread = unread + 1
    UpdateCount()
end)
