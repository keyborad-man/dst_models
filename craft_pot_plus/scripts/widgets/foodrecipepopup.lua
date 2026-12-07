require "class"

local Image = require "widgets/image"
local Widget = require "widgets/widget"
local Text = require "widgets/text"

local FoodIngredientUI = require "widgets/foodingredientui"
local Locale = require "craftpot_locale"

local SIZES = {
    icon = 64,
    space = 8,
    alter = 10,
    bracket = 15,
    contw = 210,
    conth = 105,
}
local EPSILON = 0.01

local FoodRecipePopup = Class(Widget, function(self, owner, recipe, showChance)
    Widget._ctor(self, "Recipe Popup")

    self.owner = owner
    self.recipe = recipe
    self.showChance = showChance ~= false
    self.ingredients = {}

    local hud_atlas = resolvefilepath("images/recipe_hud.xml")

    self.bg = self:AddChild(Image())
    self.bg:SetPosition(210, 16, 0)
    self.bg:SetTexture(hud_atlas, "recipe_hud.tex")

    self.contents = self:AddChild(Widget(""))
    self.contents:SetPosition(229, 130, 0)

    if JapaneseOnPS4() then
        self.name = self.contents:AddChild(Text(UIFONT, 42 * 0.8))
    else
        self.name = self.contents:AddChild(Text(UIFONT, 36))
    end

    self.name:SetPosition(3, 0, 0)
    self.name:SetRegionSize(220, 60)
    self.name:EnableWordWrap(true)

    local localized_foodname = (STRINGS and STRINGS.NAMES and STRINGS.NAMES[string.upper(self.recipe.name)]) or self.recipe.name
    self.name:SetString(localized_foodname)

    self.chance_label = self.contents:AddChild(Text(BODYTEXTFONT, 24))
    self.chance_label:SetPosition(3, -34, 0)
    self.chance_label:SetColour(1, 0.9, 0.35, 1)
    self.chance_label:Hide()

    if JapaneseOnPS4() then
        self.excludes_title = self.contents:AddChild(Text(UIFONT, 32 * 0.8))
    else
        self.excludes_title = self.contents:AddChild(Text(UIFONT, 30))
    end

    self.hunger = self.contents:AddChild(Text(BODYTEXTFONT, 28))
    self.sanity = self.contents:AddChild(Text(BODYTEXTFONT, 28))
    self.health = self.contents:AddChild(Text(BODYTEXTFONT, 28))

    self.excludes_title:SetString(Locale.Get("LIMIT"))
    self.excludes_title:SetPosition(0, -164, 0)

    self._minwrap = self.contents:AddChild(Widget(""))
    self._minwrap:SetPosition(0, -27, 0)

    self._maxwrap = self.contents:AddChild(Widget(""))
    self._maxwrap:SetPosition(0, -186, 0)

    if self.recipe.parsed == false then
        -- Graceful fallback for complex / server-only dynamic modded recipes
        self.excludes_title:Hide()
        self.special_title = self.contents:AddChild(Text(UIFONT, 28))
        self.special_title:SetPosition(0, -95, 0)
        self.special_title:SetColour(1, 0.88, 0.45, 1)
        self.special_title:SetString(Locale.Get("SPECIAL_RECIPE"))

        self.special_desc = self.contents:AddChild(Text(BODYTEXTFONT, 22))
        self.special_desc:SetPosition(0, -135, 0)
        self.special_desc:SetRegionSize(210, 70)
        self.special_desc:EnableWordWrap(true)
        self.special_desc:SetColour(0.85, 0.85, 0.85, 1)
        self.special_desc:SetString(Locale.Get("SPECIAL_RECIPE_DESC"))
    else
        if type(self.recipe.minmix) == "table" and #self.recipe.minmix > 0 then
            self:_CreateLayout(self._minwrap, self.recipe.minmix, true)
        end
        if type(self.recipe.maxmix) == "table" and #self.recipe.maxmix > 0 then
            self:_CreateLayout(self._maxwrap, self.recipe.maxmix, false)
        end
    end
end)

local function FormatStat(unlocked, val)
    if not unlocked then
        return "?"
    end
    if type(val) == "number" and val ~= 0 then
        return string.format("%g", math.floor(val * 10 + 0.5) / 10)
    end
    return "-"
end

function FoodRecipePopup:Update(cookerIngs)
    local safeIngs = cookerIngs or { names = {}, tags = {} }
    for _, ui in ipairs(self.ingredients) do
        local alias, kind = ui:GetIngredient()
        local bucket = safeIngs[kind .. "s"]
        ui:Update((bucket and bucket[alias]) or 0)
    end

    local recipe = self.recipe

    if self.showChance and recipe.readytocook and type(recipe.chance) == "number" and recipe.chance < 0.999 then
        self.chance_label:SetString(Locale.Get("CHANCE_PREFIX") .. Locale.FormatChance(recipe.chance))
        self.chance_label:Show()
    else
        self.chance_label:Hide()
    end

    self.hunger:SetPosition(5, 82, 0)
    self.hunger:SetString(FormatStat(recipe.unlocked, recipe.hunger))
    if recipe.unlocked and type(recipe.hunger) == "number" and recipe.hunger < 0 then
        self.hunger:SetColour(1, 0, 0, 1)
        self.hunger:SetPosition(2, 82, 0)
    else
        self.hunger:SetColour(1, 1, 1, 1)
    end

    self.sanity:SetPosition(-73, 54, 0)
    self.sanity:SetString(FormatStat(recipe.unlocked, recipe.sanity))
    if recipe.unlocked and type(recipe.sanity) == "number" and recipe.sanity < 0 then
        self.sanity:SetColour(1, 0, 0, 1)
        self.sanity:SetPosition(-76, 53, 0)
    else
        self.sanity:SetColour(1, 1, 1, 1)
    end

    self.health:SetPosition(84, 54, 0)
    self.health:SetString(FormatStat(recipe.unlocked, recipe.health))
    if recipe.unlocked and type(recipe.health) == "number" and recipe.health < 0 then
        self.health:SetPosition(81, 53, 0)
        self.health:SetColour(1, 0, 0, 1)
    else
        self.health:SetColour(1, 1, 1, 1)
    end
end

function FoodRecipePopup:_CreateLayout(wrapper, mix, is_min)
    local sequence = self:_BuildSequence(mix, {})
    if #sequence == 0 then
        return
    end
    local groups = self:_BuildGroups(sequence)
    local zoom, linewidth = self:_FindZoom(groups)

    local gwidth = SIZES.contw / zoom
    local left, top = 0, 0

    for _, group in ipairs(groups) do
        local offset = 0
        local component_size = 0

        if left + group.size > gwidth + EPSILON then
            left = 0
            top = top - SIZES.icon - SIZES.space
        end

        for _, component in ipairs(group.sequence) do
            if component == "(" or component == ")" then
                component_size = SIZES.bracket
            elseif component == "," then
                component_size = SIZES.alter
            elseif component == "_" then
                component_size = SIZES.space
            else
                component_size = SIZES.icon
            end
            offset = offset + component_size
            if component ~= "_" then
                self:_InsertComponent(wrapper, component, left + offset - (type(component) == "table" and component_size / 2 or 0), top - SIZES.icon / 2, is_min)
            end
        end

        left = left + group.size + SIZES.space
    end
    wrapper:SetPosition(wrapper:GetPosition() - Vector3(linewidth / 2, 0, 0))
    wrapper:SetScale(zoom, zoom, zoom)
end

function FoodRecipePopup:_BuildSequence(mix, arr)
    for _, conj in ipairs(mix) do
        if conj.amt then
            table.insert(arr, conj)
        else
            local brackets = (#arr ~= 0 or #mix == 0)
            if brackets then
                table.insert(arr, "(")
            end
            for aid, alt in ipairs(conj) do
                if aid > 1 then
                    table.insert(arr, ",")
                end
                if alt.amt then
                    table.insert(arr, alt)
                else
                    self:_BuildSequence(alt, arr)
                end
            end
            if brackets then
                table.insert(arr, ")")
            end
        end
    end
    return arr
end

function FoodRecipePopup:_BuildGroups(sequence)
    local groups = {}
    local group = { sequence = {}, size = 0 }
    local prev = "^"

    for _, symbol in ipairs(sequence) do
        if prev ~= "^" and (symbol ~= ")" and prev ~= "(") and symbol ~= "," then
            table.insert(groups, group)
            group = { sequence = {}, size = 0 }
        end

        table.insert(group.sequence, symbol)
        if symbol == "(" or symbol == ")" then
            group.size = group.size + SIZES.bracket
        elseif symbol == "," then
            group.size = group.size + SIZES.alter
        else
            group.size = group.size + SIZES.icon
        end

        prev = symbol
    end

    table.insert(groups, group)
    return groups
end

function FoodRecipePopup:_FindZoom(groups)
    local zoom, newzoom, maxwidth = 1, 0, 0
    local guard = 0

    while guard < 32 do
        guard = guard + 1
        local gwidth = SIZES.contw / zoom
        local gheight = SIZES.conth / zoom
        local width, height = 0, SIZES.icon

        newzoom, maxwidth = 0, 0

        local found = true
        local idx = 1

        while idx <= #groups do
            local group = groups[idx]
            width = width + group.size

            if width > gwidth + EPSILON then
                newzoom = math.max(newzoom, zoom * gwidth / width)
                width = 0
                height = height + SIZES.icon + SIZES.space
                if height > gheight + EPSILON then
                    newzoom = math.max(newzoom, zoom * gheight / height)
                    found = false
                    break
                end
            else
                maxwidth = math.max(maxwidth, zoom * width)
                width = width + SIZES.space
                idx = idx + 1
            end
        end

        if found or newzoom <= 0 or newzoom >= zoom then
            return zoom, maxwidth
        end
        zoom = newzoom
    end

    return zoom, maxwidth
end

function FoodRecipePopup:_InsertComponent(wrapper, component, left, top, is_min)
    local element
    if type(component) == "table" then
        element = FoodIngredientUI(component, is_min, self.owner)
        element:SetPosition(left, top, 0)
        table.insert(self.ingredients, element)
    else
        local fontsize = 73
        local fontfamily = UIFONT
        if component == "," then
            top = top - 8
            left = left + 2
            fontfamily = DEFAULTFONT
        else
            top = top - 8
        end
        element = self.contents:AddChild(Text(fontfamily, fontsize))
        element:SetString(component)
        element:SetPosition(left, top, 0)
    end
    wrapper:AddChild(element)
end

return FoodRecipePopup
