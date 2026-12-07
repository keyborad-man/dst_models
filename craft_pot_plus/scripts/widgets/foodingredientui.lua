require "class"
require "widgets/widgetutil"

local Image = require "widgets/image"
local Widget = require "widgets/widget"
local Text = require "widgets/text"
local ResolveFoodTagAssets = require "utils/resolvefoodtagassets"
local ResolveInventoryItemAssets = require "utils/resolveinventoryitemassets"

local DELTA_TAG = 0.5

local ALIASES = {
    smallmeat_cooked = "cookedsmallmeat",
    monstermeat_cooked = "cookedmonstermeat",
    meat_cooked = "cookedmeat",
}

local function TruncateUtf8(str, maxChars)
    if type(str) ~= "string" or str == "" then
        return "?"
    end
    local count = 0
    local i = 1
    local len = #str
    while i <= len and count < maxChars do
        local b = string.byte(str, i)
        if b < 128 then
            i = i + 1
        elseif b < 224 then
            i = i + 2
        elseif b < 240 then
            i = i + 3
        else
            i = i + 4
        end
        count = count + 1
    end
    return string.sub(str, 1, i - 1)
end

local FoodIngredientUI = Class(Widget, function(self, element, is_min, owner)
    Widget._ctor(self, "FoodIngredientUI")

    self.owner = owner

    if element.name then
        self.alias = element.name
        self.is_name = true
    else
        self.alias = element.tag
        self.is_name = false
    end
    self.quantity = element.amt

    self.prefab = ALIASES[self.alias] or self.alias
    self.is_min = is_min

    self:DefineAssetData()

    local hud_atlas = resolvefilepath("images/hud.xml")
    self.valid_bg = self:AddChild(Image(hud_atlas, "inv_slot.tex"))
    self.invalid_bg = self:AddChild(Image(hud_atlas, "resource_needed.tex"))

    -- Render icon if atlas/tex is valid; otherwise render a clean text badge fallback (no blank slot/crash)
    if self.atlas ~= nil and self.item_tex ~= nil then
        self.img = self:AddChild(Image(self.atlas, self.item_tex))
        local w, h = self.img:GetSize()
        if type(w) == "number" and type(h) == "number" and (w > 64 or h > 64) then
            local scale = math.min(64 / w, 64 / h)
            self.img:SetScale(scale, scale, 1)
        end
    else
        self.fallback_label = self:AddChild(Text(UIFONT, 22))
        self.fallback_label:SetString(TruncateUtf8(self.localized_name or self.prefab, 4))
        self.fallback_label:SetPosition(0, 2, 0)
        self.fallback_label:SetColour(1, 0.95, 0.75, 1)
    end

    if self.is_min then
        if (self.is_name and self.quantity == 1) or (not self.is_name and self.quantity <= DELTA_TAG) then
            self.mask = ""
        else
            self.mask = "%g/%g"
        end
    else
        if self.quantity == 0 then
            self.mask = ""
        else
            self.mask = "%g/%g"
        end
    end

    if JapaneseOnPS4() then
        self.quant = self:AddChild(Text(SMALLNUMBERFONT, 30))
    else
        self.quant = self:AddChild(Text(SMALLNUMBERFONT, 24))
    end
    self.quant:SetPosition(7, -32, 0)

    self:SetTooltip(self.localized_name)
end)

function FoodIngredientUI:GetIngredient()
    return self.alias, self.is_name and "name" or "tag"
end

function FoodIngredientUI:DefineAssetData()
    if self.is_name then
        self.item_tex, self.atlas, self.localized_name = ResolveInventoryItemAssets(self.prefab)
    else
        self.item_tex, self.atlas, self.localized_name = ResolveFoodTagAssets(self.prefab)
    end
end

function FoodIngredientUI:Update(on_hand)
    local valid = (self.is_min and (on_hand >= self.quantity)) or (not self.is_min and (on_hand <= self.quantity))
    self:_SetValid(valid)
    if self.mask ~= "" then
        self.quant:SetString(string.format(self.mask, on_hand, self.quantity))
    else
        self.quant:SetString("")
    end
end

function FoodIngredientUI:_SetValid(valid)
    if valid then
        self.valid_bg:Show()
        self.invalid_bg:Hide()
        self.quant:SetColour(1, 1, 1, 1)
    else
        self.invalid_bg:Show()
        self.valid_bg:Hide()
        self.quant:SetColour(1, 155 / 255, 155 / 255, 1)
    end
end

return FoodIngredientUI
