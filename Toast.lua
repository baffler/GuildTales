-- Toasts: a small popup near the top of the screen when a guildmate's tale comes in.
-- Up to three show at once; more wait their turn. Click one to open the Daily Catch.
local ADDON, ns = ...

local Toast = {}
ns.Toast = Toast

local MAX_SHOWN = 3
local MAX_WAITING = 5
local WIDTH, HEIGHT, GAP = 340, 48, 6
local TOP_OFFSET = -150
local FADE_IN, HOLD, FADE_OUT = 0.25, 5, 0.8

local slots = {}
local waiting = {}

local function Display(slot, icon, text, onClick)
    slot.icon:SetIcon(icon)
    slot.text:SetText(text)
    slot.onClick = onClick
    slot.age = 0
    slot:SetAlpha(0)
    slot:Show()
end

local function OnUpdate(self, elapsed)
    self.age = self.age + elapsed
    local age = self.age
    if age < FADE_IN then
        self:SetAlpha(age / FADE_IN)
    elseif age < FADE_IN + HOLD then
        self:SetAlpha(1)
    elseif age < FADE_IN + HOLD + FADE_OUT then
        self:SetAlpha(1 - (age - FADE_IN - HOLD) / FADE_OUT)
    else
        self:Hide()
    end
end

-- A slot that just closed takes the next waiting toast.
local function OnHide(self)
    local next = table.remove(waiting, 1)
    if next then Display(self, next.icon, next.text, next.onClick) end
end

local function NewSlot(index)
    local slot = ns.Skin.Card(UIParent, "Button")
    slot:SetSize(WIDTH, HEIGHT)
    slot:SetFrameStrata("HIGH")
    slot:SetScale(ns.settings.toastScale or 1)
    slot:SetPoint("TOP", UIParent, "TOP", 0, TOP_OFFSET - (index - 1) * (HEIGHT + GAP))
    -- Over the game world rather than a window, so nearly solid.
    ns.Skin.Tint(slot, { 0.03, 0.03, 0.05, 0.94 }, ns.Skin.CARD_EDGE)
    slot:Hide()

    local icon = ns.Skin.Icon(slot, 32)
    icon:SetPoint("LEFT", slot, "LEFT", 9, 0)
    slot.icon = icon

    local text = slot:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("LEFT", icon, "RIGHT", 9, 0)
    text:SetPoint("RIGHT", slot, "RIGHT", -10, 0)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(true)
    if text.SetMaxLines then text:SetMaxLines(2) end
    slot.text = text

    slot.age = 0
    slot:SetScript("OnUpdate", OnUpdate)
    slot:SetScript("OnHide", OnHide)
    slot:SetScript("OnClick", function(self)
        local onClick = self.onClick
        self:Hide()
        if onClick then onClick() else ns.UI.Show() end
    end)
    return slot
end

function Toast.ApplyScale()
    for _, slot in pairs(slots) do slot:SetScale(ns.settings.toastScale or 1) end
end

-- A click opens the Daily Catch, or does `onClick` when one is given.
function Toast.Show(icon, text, onClick)
    if not ns.settings.toasts then return end
    for i = 1, MAX_SHOWN do
        if not slots[i] then slots[i] = NewSlot(i) end
        if not slots[i]:IsShown() then
            Display(slots[i], icon, text, onClick)
            return
        end
    end
    if #waiting >= MAX_WAITING then table.remove(waiting, 1) end
    waiting[#waiting + 1] = { icon = icon, text = text, onClick = onClick }
end

ns.Feed.OnChange(function(tale, reason, quiet, name)
    if not tale or quiet or tale.sample then return end
    if reason == "add" then
        if tale.own or not ns.Feed.Visible(tale, nil) then return end
        if ns.Feed.Alerts(tale) then Toast.Show(ns.Feed.Icon(tale), ns.Feed.Line(tale)) end
    elseif reason == "cheer" then
        if not tale.own or name == ns.player.name then return end
        Toast.Show(ns.Feed.Icon(tale), name .. " says nice catch on " .. ns.Feed.Subject(tale) .. "!")
    end
end)
