-- Shared look: deep-water panels with a brass border, and the small "chip" buttons.
-- Built from plain frames so it doesn't depend on which templates this client ships.
local ADDON, ns = ...

local Skin = {}
ns.Skin = Skin

Skin.BG = { 0.04, 0.08, 0.11, 0.96 }
Skin.BORDER = { 0.72, 0.58, 0.34, 1 }
Skin.CHIP = { 0.09, 0.15, 0.20, 1 }
Skin.CHIP_BORDER = { 0.30, 0.38, 0.44, 1 }
Skin.CHIP_ON = { 0.14, 0.24, 0.30, 1 }

local BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8x8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

function Skin.NewPanel(frameType, name, parent)
    local ok, panel = pcall(CreateFrame, frameType, name, parent, "BackdropTemplate")
    if not ok or not panel then panel = CreateFrame(frameType, name, parent) end
    if panel.SetBackdrop then
        panel:SetBackdrop(BACKDROP)
    else
        local bg = panel:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(1, 1, 1, 1)
        panel.plainBg = bg
    end
    return panel
end

function Skin.Tint(panel, bg, border)
    if panel.plainBg then
        panel.plainBg:SetVertexColor(bg[1], bg[2], bg[3], bg[4])
    else
        panel:SetBackdropColor(bg[1], bg[2], bg[3], bg[4])
        panel:SetBackdropBorderColor(border[1], border[2], border[3], border[4])
    end
end

-- A small text button. chip:SetLabel(text) resizes it; chip:SetOn(bool) lights it up;
-- chip:SetMuted(bool) greys it out for "already done".
function Skin.NewChip(parent, label, onClick)
    local chip = Skin.NewPanel("Button", nil, parent)
    chip:SetHeight(22)
    Skin.Tint(chip, Skin.CHIP, Skin.CHIP_BORDER)
    local text = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER")
    chip.text = text
    function chip:SetLabel(newLabel)
        text:SetText(newLabel)
        local width = text:GetStringWidth()
        if type(width) ~= "number" or width < 4 then width = #newLabel * 6.5 end
        self:SetWidth(width + 20)
    end
    function chip:SetOn(on)
        if on then
            Skin.Tint(self, Skin.CHIP_ON, Skin.BORDER)
            text:SetTextColor(1, 0.82, 0)
        else
            Skin.Tint(self, Skin.CHIP, Skin.CHIP_BORDER)
            text:SetTextColor(1, 1, 1)
        end
    end
    function chip:SetMuted(muted)
        Skin.Tint(self, Skin.CHIP, Skin.CHIP_BORDER)
        if muted then
            text:SetTextColor(0.5, 0.5, 0.5)
        else
            text:SetTextColor(1, 1, 1)
        end
    end
    chip:SetLabel(label)
    chip:SetScript("OnClick", onClick)
    return chip
end
