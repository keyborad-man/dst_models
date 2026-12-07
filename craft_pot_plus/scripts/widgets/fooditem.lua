require "class"

local Widget = require "widgets/widget"
local Image = require "widgets/image"
local Text = require "widgets/text"
local FoodRecipePopup = require "widgets/foodrecipepopup"
local ResolveInventoryItemAssets = require "utils/resolveinventoryitemassets"
local Locale = require "craftpot_locale"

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

local FoodItem = Class(Widget, function(self, owner, foodcrafting, recipe, hasPopup, showChance)
    Widget._ctor(self, "FoodItem")
    self.owner = owner
    self.foodcrafting = foodcrafting
    self.recipe = recipe
    self.slot = nil
    self.hasPopup = hasPopup
    self.showChance = showChance ~= false

    self.prefab = self.recipe.name
    self:DefineAssetData()

    if self.atlas ~= nil and self.item_tex ~= nil then
        self.tile = self:AddChild(Image(self.atlas, self.item_tex))
        local w, h = self.tile:GetSize()
        if type(w) == "number" and type(h) == "number" and (w > 64 or h > 64) then
            local scale = math.min(64 / w, 64 / h)
            self.tile:SetScale(scale, scale, 1)
        end
    else
        -- Clean text badge fallback if a mod dish lacks a discoverable atlas
        self.fallback_text = self:AddChild(Text(UIFONT, 22))
        self.fallback_text:SetString(TruncateUtf8(self.localized_name or self.prefab, 3))
        self.fallback_text:SetPosition(0, 2, 0)
        self.fallback_text:SetColour(1, 0.95, 0.75, 1)
    end

    -- Multi-candidate cook probability badge (shown only when pot is full & multiple top candidates tie)
    self.chance_text = self:AddChild(Text(NUMBERFONT or SMALLNUMBERFONT, 20))
    self.chance_text:SetPosition(12, -18, 0)
    self.chance_text:SetColour(1, 0.9, 0.35, 1)
    self.chance_text:Hide()

    if self.hasPopup then
        self.recipepopup = self:AddChild(FoodRecipePopup(self.owner, self.recipe, self.showChance))
        self.recipepopup:SetPosition(-24, -8, 0)
        self.recipepopup:Hide()
        local s = 1.60
        self.recipepopup:SetScale(s, s, s)
    end
end)

function FoodItem:DefineAssetData()
    self.item_tex, self.atlas, self.localized_name = ResolveInventoryItemAssets(self.prefab, self.recipe)
end

function FoodItem:SetSlot(slot)
    self.slot = slot
end

function FoodItem:ShowPopup(cookerIngs)
    if self.hasPopup and self.recipepopup ~= nil then
        self.recipepopup:Update(cookerIngs)
        self.recipepopup:Show()
    end
end

function FoodItem:HidePopup()
    if self.hasPopup and self.recipepopup ~= nil then
        self.recipepopup:Hide()
    end
end

function FoodItem:OnGainFocus()
    FoodItem._base.OnGainFocus(self)
    if self.slot and self.slot.slot_idx then
        self.foodcrafting:FoodFocus(self.slot.slot_idx)
    end
end

function FoodItem:Refresh()
    local recipe = self.recipe
    local unlocked = recipe.unlocked
    local reqsmatch = recipe.reqsmatch
    local readytocook = recipe.readytocook

    local bright = (readytocook or reqsmatch) and unlocked
    if self.tile ~= nil then
        if bright then
            self.tile:SetTint(1, 1, 1, 1)
        else
            self.tile:SetTint(0, 0, 0, 1)
        end
    elseif self.fallback_text ~= nil then
        if bright then
            self.fallback_text:SetColour(1, 0.95, 0.75, 1)
        else
            self.fallback_text:SetColour(0.35, 0.35, 0.35, 1)
        end
    end

    if self.showChance and readytocook and type(recipe.chance) == "number" and recipe.chance < 0.999 then
        self.chance_text:SetString(Locale.FormatChance(recipe.chance))
        self.chance_text:Show()
    else
        self.chance_text:Hide()
    end
end

return FoodItem
