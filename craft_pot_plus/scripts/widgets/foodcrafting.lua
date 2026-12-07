require "class"

local Widget = require "widgets/widget"
local TileBG = require "widgets/tilebg"
local Image = require "widgets/image"
local ImageButton = require "widgets/imagebutton"
local FoodSlot = require "widgets/foodslot"
local FoodItem = require "widgets/fooditem"
local Sync = require "utils/craftpot_sync"

local FoodCrafting = Class(Widget, function(self, num_slots)
    Widget._ctor(self, "FoodCrafting")
    self.bg = self:AddChild(TileBG(HUD_ATLAS, "craft_slotbg.tex"))

    self.num_slots = num_slots
    self.foodslots = {}
    self.allfoods = {}
    self._foodMap = {}
    self.selfoods = {}
    self.shownfoods = {}
    self.focusItem = nil
    self.invIngs = nil
    self.cookerIngs = nil
    self._focused = false

    self._aliases = Sync.DEFAULT_ALIASES
    self._numCookerSlots = 4
    self._predictReqId = 0
    self._lastServerPrediction = nil

    self.idx = -1
    self._overflow = Input:ControllerAttached() and 3 or 1
    self._open = false
end)

function FoodCrafting:OnAfterLoad(config, owner)
    self.owner = owner
    self.knownfoods = self.owner.components.knownfoods
    self._config = config or {}
    self.CONTROL_SCROLL_UP = self._config.invert_controller and CONTROL_INVENTORY_DOWN or CONTROL_MOVE_DOWN
    self.CONTROL_SCROLL_DOWN = self._config.invert_controller and CONTROL_INVENTORY_UP or CONTROL_MOVE_UP

    self._ingredients = self.knownfoods:GetIngredients()
    self._tagweights = self:_GetTagWeights()

    local slot_bgs = {}
    for _ = 1, self.num_slots do
        table.insert(slot_bgs, self:AddChild(Image(nil)))
    end

    local recipes = self.knownfoods:GetKnownFoods()
    for _, recipe in pairs(recipes) do
        self:EnsureFoodItem(recipe)
    end

    for slot_idx = 1, self.num_slots do
        local foodslot = FoodSlot(self.owner, self, slot_idx, slot_bgs[slot_idx])
        table.insert(self.foodslots, foodslot)
        self:AddChild(foodslot)
    end

    self.downbutton = self:AddChild(ImageButton(HUD_ATLAS, "craft_end_normal.tex", "craft_end_normal_mouseover.tex", "craft_end_normal_disabled.tex"))
    self.upbutton = self:AddChild(ImageButton(HUD_ATLAS, "craft_end_normal.tex", "craft_end_normal_mouseover.tex", "craft_end_normal_disabled.tex"))
    self.downbutton:SetOnClick(function() self:ScrollDown() end)
    self.upbutton:SetOnClick(function() self:ScrollUp() end)

    self:SetOrientation(false)

    for _, foodslot in ipairs(self.foodslots) do
        foodslot:InitForeground()
    end
end

function FoodCrafting:EnsureFoodItem(recipe)
    if recipe == nil or recipe.name == nil then
        return nil
    end
    local existing = self._foodMap[recipe.name]
    if existing ~= nil then
        existing.recipe = recipe
        return existing
    end

    local fooditem = FoodItem(self.owner, self, recipe, self._config.has_popup, self._config.show_chance)
    self._foodMap[recipe.name] = fooditem
    table.insert(self.allfoods, fooditem)
    self:AddChild(fooditem)
    fooditem:Hide()
    return fooditem
end

-- Called when authoritative server catalog finishes syncing to this client
function FoodCrafting:OnCatalogUpdated()
    if self.knownfoods == nil then
        return
    end
    self._ingredients = self.knownfoods:GetIngredients()
    self._tagweights = self:_GetTagWeights()

    local recipes = self.knownfoods:GetKnownFoods()
    for _, recipe in pairs(recipes) do
        self:EnsureFoodItem(recipe)
    end

    if self._open then
        self:SortFoods()
    end
end

function FoodCrafting:SetOrientation(horizontal)
    self.horizontal = horizontal
    self.bg.horizontal = horizontal
    if horizontal then
        self.bg.sepim = "craft_sep_h.tex"
    else
        self.bg.sepim = "craft_sep.tex"
    end

    if not self.horizontal then
        if TheInput:ControllerAttached() then
            self:SetPosition(305, 0, 0)
        else
            self:SetPosition(280, 0, 0)
        end
    end

    self.bg:SetNumTiles(self.num_slots)
    local slot_w, slot_h = self.bg:GetSlotSize()

    for k, foodslot in ipairs(self.foodslots) do
        local slotpos = self.bg:GetSlotPos(k)
        foodslot:SetPosition(slotpos.x, slotpos.y, slotpos.z)
        foodslot.bgimage:SetPosition(slotpos.x, slotpos.y, slotpos.z)
    end

    local but_w, but_h = self.downbutton:GetSize()

    if horizontal then
        self.downbutton:SetRotation(90)
        self.downbutton:SetPosition(-self.bg.length / 2 - but_w / 2 + slot_w / 2, 0, 0)
        self.upbutton:SetRotation(-90)
        self.upbutton:SetPosition(self.bg.length / 2 + but_w / 2 - slot_w / 2, 0, 0)
    else
        self.upbutton:SetPosition(0, -self.bg.length / 2 - but_h / 2 + slot_h / 2, 0)
        self.downbutton:SetScale(Vector3(1, -1, 1))
        self.downbutton:SetPosition(0, self.bg.length / 2 + but_h / 2 - slot_h / 2, 0)
    end
end

function FoodCrafting:FoodFocus(slot_idx)
    local focusIdx = slot_idx + self.idx
    if focusIdx < 1 or focusIdx > #self.selfoods then
        return false
    end
    local focusItem = self.selfoods[focusIdx]
    if focusItem == self.focusItem then
        return
    end

    if self.focusItem then
        self.focusItem:HidePopup()
    end
    self.focusItem = focusItem
    self.focusItem:ShowPopup(self.cookerIngs)
    self.focusIdx = slot_idx
end

function FoodCrafting:IsViewingCooker(inst)
    if not self._open or self._cooker == nil or inst == nil then
        return false
    end
    local cur_ent = self._cooker.inst or self._cooker
    local target_ent = inst.inst or inst
    return cur_ent == target_ent
end

function FoodCrafting:Open(cooker_inst)
    self._cooker = cooker_inst
    self._cookerEnt = cooker_inst.inst or cooker_inst
    self._cookerName = (self._cookerEnt and self._cookerEnt.prefab) or cooker_inst.prefab or "cookpot"
    self._numCookerSlots = GetCookerSlotCount ~= nil and GetCookerSlotCount(cooker_inst) or 4
    self._lastServerPrediction = nil
    self._open = true
    self:Enable()
    self:Show()
    self:SortFoods()
    if TheInput:ControllerAttached() then
        self:FoodFocus(4)
    end
end

function FoodCrafting:IsOpen()
    return self._open
end

function FoodCrafting:Close(cooker_inst)
    self._open = false
    self._focused = false
    self._lastServerPrediction = nil
    if self.focusItem then
        self.focusItem:HidePopup()
        self.focusItem = nil
    end
    self:Disable()
    self:Hide()
end

function FoodCrafting:_SortAndFilterAllFoods()
    table.sort(self.allfoods, function(a, b)
        if a.recipe.correctCooker ~= b.recipe.correctCooker then
            return a.recipe.correctCooker
        end
        if a.recipe.readytocook ~= b.recipe.readytocook then
            return a.recipe.readytocook
        end
        if a.recipe.readytocook and b.recipe.readytocook then
            local ca = a.recipe.chance or 0
            local cb = b.recipe.chance or 0
            if ca ~= cb then
                return ca > cb
            end
        end
        if b.recipe.name == "wetgoop" then
            return true
        elseif a.recipe.name == "wetgoop" then
            return false
        end
        if (a.recipe.predict or 0) ~= (b.recipe.predict or 0) then
            return (a.recipe.predict or 0) > (b.recipe.predict or 0)
        end
        if (a.recipe.unfulfilled or 0) ~= (b.recipe.unfulfilled or 0) then
            return (a.recipe.unfulfilled or 0) < (b.recipe.unfulfilled or 0)
        end
        if (a.recipe.priority or 0) ~= (b.recipe.priority or 0) then
            return (a.recipe.priority or 0) > (b.recipe.priority or 0)
        end
        return a.recipe.name < b.recipe.name
    end)

    self:FilterFoods()
end

-- Called when pot opens or items inside pot change
function FoodCrafting:SortFoods()
    if not self._open then
        return
    end
    local cooker_ings = self:_GetCookerIngredients(self._cooker)
    local cooker_ingdata = self:_GetIngredientValues(cooker_ings)

    self.cookerIngs = cooker_ingdata
    self.invIngs = nil

    local num_ing = #cooker_ings
    local is_full = num_ing >= self._numCookerSlots

    self:_UpdateFoodStats(cooker_ingdata, num_ing, is_full)
    self:_SortAndFilterAllFoods()

    -- When pot is full, ask server for authoritative evaluation (100% accurate for all modded recipes)
    self._predictReqId = self._predictReqId + 1
    if is_full and CraftPotNet ~= nil and CraftPotNet.RequestPredict ~= nil then
        local prefabs = {}
        for _, entry in ipairs(cooker_ings) do
            table.insert(prefabs, entry.name)
        end
        CraftPotNet.RequestPredict(self._cookerEnt, self._predictReqId, self._cookerName, prefabs)
    end
end

-- Apply authoritative full-pot prediction results returned by MasterSim
function FoodCrafting:OnServerPrediction(req_id, cooker_name, results)
    if not self._open or req_id ~= self._predictReqId or cooker_name ~= self._cookerName then
        return
    end
    if type(results) ~= "table" or #results == 0 then
        return
    end

    local matched_map = {}
    for _, meta in ipairs(results) do
        local recipe = self.knownfoods:EnsureRecipeFromServer(meta, cooker_name)
        if recipe ~= nil then
            self:EnsureFoodItem(recipe)
            matched_map[recipe.name] = meta
        end
    end

    for _, fooditem in ipairs(self.allfoods) do
        local recipe = fooditem.recipe
        local meta = matched_map[recipe.name]
        recipe.unlocked = self.knownfoods:IsRecipeUnlocked(recipe)
        if meta ~= nil then
            recipe.correctCooker = true
            recipe.reqsmatch = true
            recipe.reqsmismatch = false
            recipe.readytocook = true
            recipe.chance = meta.chance
            recipe.hide = false
        else
            recipe.readytocook = false
            recipe.chance = nil
            recipe.hide = true
        end
    end

    self:_SortAndFilterAllFoods()
end

function FoodCrafting:FilterFoods()
    self.selfoods = {}
    for _, fooditem in ipairs(self.allfoods) do
        if not fooditem.recipe.hide then
            table.insert(self.selfoods, fooditem)
        end
    end
    self:UpdateFoodSlots()
end

function FoodCrafting:UpdateFoodSlots()
    for _, foodslot in ipairs(self.foodslots) do
        foodslot:ClearFood()
    end

    if self.idx > #self.selfoods - self.num_slots + self._overflow then
        self.idx = #self.selfoods - self.num_slots + self._overflow
    end

    if self.idx < -self._overflow then
        self.idx = -self._overflow
    end

    if self.idx > -self._overflow then
        self.downbutton:Enable()
    else
        self.downbutton:Disable()
    end

    if #self.selfoods < self.idx + self.num_slots + self._overflow then
        self.upbutton:Disable()
    else
        self.upbutton:Enable()
    end

    for idx = 1, self.num_slots do
        local foodidx = idx + self.idx
        if foodidx > 0 and foodidx <= #self.selfoods then
            self.foodslots[idx]:SetFood(self.selfoods[foodidx])
            self.selfoods[foodidx]:SetSlot(self.foodslots[idx])
        end
    end

    if self.focusItem then
        self.focusItem:HidePopup()
        local focusIdx = (self.focusIdx or 1) + self.idx
        if focusIdx > 0 and focusIdx <= #self.selfoods then
            self.focusItem = self.selfoods[focusIdx]
            self.focusItem:ShowPopup(self.cookerIngs)
        else
            self.focusItem = nil
        end
    end
end

function FoodCrafting:GetProduct()
    if #self.selfoods == 1 then
        return self.selfoods[1].recipe
    end
    return nil
end

function FoodCrafting:OnControl(control, down)
    if FoodCrafting._base.OnControl(self, control, down) then
        return true
    end

    if down then
        if self._focused then
            if control == CONTROL_MAP_ZOOM_IN then
                self:ScrollDown()
                return true
            elseif control == CONTROL_MAP_ZOOM_OUT then
                self:ScrollUp()
                return true
            end
        end
        if control == CONTROL_OPEN_INVENTORY then
            if self._focused then
                self._focused = false
                self.owner.HUD.controls:SetDark(false)
                SetPause(false)
                self:SetScale(Vector3(0.5, 0.5, 0.5))
            else
                self._focused = true
                self.owner.HUD.controls:SetDark(true)
                SetPause(true)
                self:SetScale(Vector3(0.6, 0.6, 0.6))
            end
        end
    else
        if control == CONTROL_CANCEL and self._focused then
            self._focused = false
        end
    end
end

function FoodCrafting:DoControl(control)
    if control == self.CONTROL_SCROLL_DOWN then
        self:ScrollDown()
    elseif control == self.CONTROL_SCROLL_UP then
        self:ScrollUp()
    end
end

function FoodCrafting:ScrollUp()
    local oldidx = self.idx
    self.idx = self.idx + 1
    self:UpdateFoodSlots()
    if self.idx ~= oldidx then
        self.owner.SoundEmitter:PlaySound("dontstarve/HUD/craft_up")
    end
end

function FoodCrafting:ScrollDown()
    local oldidx = self.idx
    self.idx = self.idx - 1
    self:UpdateFoodSlots()
    if self.idx ~= oldidx then
        self.owner.SoundEmitter:PlaySound("dontstarve/HUD/craft_down")
    end
end

function FoodCrafting:OnGainFocus()
    FoodCrafting._base.OnGainFocus(self)
    self._focused = true
end

function FoodCrafting:OnLoseFocus()
    FoodCrafting._base.OnLoseFocus(self)
    self._focused = false
end

function FoodCrafting:IsFocused()
    return self._focused
end

function FoodCrafting:_UpdateFoodStats(ingdata, num_ing, is_full)
    local cook_priority = -99999
    for _, fooditem in ipairs(self.allfoods) do
        local recipe = fooditem.recipe
        self.knownfoods:UpdateRecipe(recipe, ingdata, self._cookerName)
        recipe.correctCooker = (recipe.supportedCookers ~= nil and recipe.supportedCookers[self._cookerName] == true)
        if is_full and recipe.correctCooker and recipe.reqsmatch then
            recipe.readytocook = true
            local prio = recipe.priority or 0
            if prio > cook_priority then
                cook_priority = prio
            end
        end

        -- Hide incompatible cooker recipes when pot is non-empty, or mismatched recipes
        recipe.hide = (num_ing > 0 and (recipe.reqsmismatch or not recipe.correctCooker))
    end

    if is_full then
        local top = {}
        local total_weight = 0
        for _, fooditem in ipairs(self.allfoods) do
            local recipe = fooditem.recipe
            if recipe.readytocook then
                if (recipe.priority or 0) < cook_priority then
                    recipe.readytocook = false
                    recipe.hide = true
                else
                    recipe.hide = false
                    table.insert(top, recipe)
                    local w = (type(recipe.weight) == "number" and recipe.weight > 0) and recipe.weight or 1
                    total_weight = total_weight + w
                end
            else
                recipe.hide = true
            end
        end
        for _, recipe in ipairs(top) do
            local w = (type(recipe.weight) == "number" and recipe.weight > 0) and recipe.weight or 1
            recipe.chance = total_weight > 0 and (w / total_weight) or (1 / #top)
        end
    else
        for _, fooditem in ipairs(self.allfoods) do
            local recipe = fooditem.recipe
            recipe.predict = 0
            recipe.unfulfilled = 0
            if type(recipe.minlist) == "table" and #recipe.minlist > 0 then
                for _, minset in ipairs(recipe.minlist) do
                    local minnames = minset.names
                    local mintags = deepcopy(minset.tags)
                    local predict = 0
                    for name, name_amt in pairs(ingdata.names) do
                        local name_amt_used = 0
                        if minnames[name] then
                            name_amt_used = math.min(minnames[name], name_amt)
                            predict = predict + 3 * name_amt_used + 0.5
                        end

                        local name_amt_unused = name_amt - name_amt_used
                        local ing_def = self._ingredients and self._ingredients[name]
                        if name_amt_unused > 0 and ing_def ~= nil and type(ing_def.tags) == "table" then
                            for tag, tag_amt in pairs(ing_def.tags) do
                                if mintags[tag] then
                                    local tag_amt_used = math.min(mintags[tag], tag_amt * name_amt_unused)
                                    mintags[tag] = mintags[tag] - tag_amt_used
                                    local tw = self._tagweights[tag] or 1
                                    predict = predict + tag_amt_used * tw + 0.5
                                end
                            end
                        end
                    end

                    for tag, amt in pairs(mintags) do
                        local tw = self._tagweights[tag] or 1
                        recipe.unfulfilled = recipe.unfulfilled + amt * tw
                    end
                    recipe.predict = math.max(recipe.predict, predict)
                end
            elseif recipe.reqsmatch then
                -- Complex/unparsed recipe that already matches partial ingredients gets boosted
                recipe.predict = 2
            end
        end
    end
end

function FoodCrafting:_GetIngredientValues(ings)
    return Sync.BuildIngredientValues(ings, self._ingredients, self._aliases)
end

function FoodCrafting:_GetTagWeights()
    local tagweights = {}
    local tagdata = {}
    if type(self._ingredients) == "table" then
        for _, ing in pairs(self._ingredients) do
            if type(ing) == "table" and type(ing.tags) == "table" then
                for tag, amt in pairs(ing.tags) do
                    if type(amt) == "number" and amt > 0 then
                        tagdata[tag] = tagdata[tag]
                            and { max = math.max(tagdata[tag].max, amt), cnt = tagdata[tag].cnt + 1 }
                            or { max = amt, cnt = 1 }
                    end
                end
            end
        end
    end
    for tag, data in pairs(tagdata) do
        tagweights[tag] = math.max(1, 3 - math.pow(data.cnt, 1 / 4)) / data.max
    end
    return tagweights
end

-- Extract placed cooker items: 1 unit per occupied slot, matching DST's Stewer:StartCooking
function FoodCrafting:_GetCookerIngredients(cooker)
    local ings = {}
    if cooker == nil then
        return ings
    end

    local slots = cooker.GetItems and cooker:GetItems()
    if slots == nil and cooker.slots ~= nil then
        slots = cooker.slots
    end
    if slots == nil and cooker.components and cooker.components.container then
        slots = cooker.components.container.slots
    end
    if slots == nil and cooker.replica and cooker.replica.container then
        slots = cooker.replica.container:GetItems()
    end

    if type(slots) == "table" then
        for _, v in pairs(slots) do
            if v ~= nil and v.prefab ~= nil then
                table.insert(ings, { name = v.prefab, amt = 1 })
            end
        end
    end
    return ings
end

return FoodCrafting
