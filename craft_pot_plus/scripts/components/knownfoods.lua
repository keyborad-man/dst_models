local Sync = require "utils/craftpot_sync"

local MAX_SEARCH_STEPS = 256

local function IsSpicedFoodName(foodName)
    return type(foodName) == "string" and string.find(foodName, "_spice_", 1, true) ~= nil
end

local function PickSampleCooker(recipe, fallback)
    if recipe and type(recipe.supportedCookers) == "table" then
        if recipe.supportedCookers["cookpot"] then
            return "cookpot"
        end
        for cookerName, supported in pairs(recipe.supportedCookers) do
            if supported then
                return cookerName
            end
        end
    end
    return fallback or "cookpot"
end

local KnownFoods = Class(function(self)
    self._dtag = 0.25
    self._basicCooker = "cookpot"
    self._cooker = {}
    self._cookerName = self._basicCooker
    self._config = {}
    self._knownfoods = {}
    self._loadedfoods = {}
    self._cookerRecipes = {}
    self._ingredients = {}
    self._alltags = {}
    self._allnames = {}
    self._SPICE_PREFIX = "spice_"
    self._loaded = false
    self._pendingCatalog = nil

    self._aliases = Sync.DEFAULT_ALIASES

    if TheNet ~= nil and not TheNet:IsDedicated() then
        local session = TheNet.GetSessionIdentifier and TheNet:GetSessionIdentifier() or "LOCAL"
        local userid = TheNet.GetUserID and TheNet:GetUserID() or "LOCAL_USER"
        self._name = "craftpotplus_" .. tostring(session) .. "_" .. tostring(userid) .. "_knownfoods_data"
        self:OnLoad()
    end
end)

function KnownFoods:OnSave()
    local data = { knownfoods = {} }
    for foodname, recipe in pairs(self._loadedfoods) do
        if type(recipe) == "table" then
            data.knownfoods[foodname] = { times_cooked = recipe.times_cooked or 0 }
        end
    end
    for foodname, recipe in pairs(self._knownfoods) do
        data.knownfoods[foodname] = { times_cooked = recipe.times_cooked or 0 }
    end

    if self._name ~= nil and TheSim ~= nil and TheSim.SetPersistentString ~= nil and json ~= nil then
        local ok, str = pcall(json.encode, data)
        if ok and str then
            TheSim:SetPersistentString(self._name, str, true)
        end
    end
    return data
end

function KnownFoods:OnLoad(data)
    if data == nil and self._name ~= nil and TheSim ~= nil and TheSim.GetPersistentString ~= nil and json ~= nil then
        TheSim:GetPersistentString(self._name, function(success, strdata)
            if success and strdata then
                local ok, decoded = pcall(json.decode, strdata)
                if ok and type(decoded) == "table" then
                    data = decoded
                end
            end
        end)
    end

    if data and type(data.knownfoods) == "table" then
        self._loadedfoods = data.knownfoods
    end
end

function KnownFoods:SetCooker(inst)
    self._cooker = inst
    self._cookerName = inst and inst.prefab or self._basicCooker
end

function KnownFoods:GetIngredients()
    return self._ingredients
end

-- pcall wrapper for recipe.test(cooker, names, tags)
-- returns: 1 success, 0 fail, -1 compare error, -2 arithmetic error, -3 unknown error
function KnownFoods:_ptest(test, names, tags, cookerName)
    if type(test) ~= "function" then
        return 0
    end
    local st, res = pcall(test, cookerName or self._cookerName or self._basicCooker, names, tags)
    if st then
        return res and 1 or 0
    end
    local err = tostring(res or "")
    if string.find(err, "compare", 1, true) then
        return -1
    elseif string.find(err, "arith", 1, true) then
        return -2
    end
    return -3
end

function KnownFoods:_Composition(list)
    local mix = {}
    local sets = {}
    for idx, recipe in ipairs(list) do
        for name, amt in pairs(recipe.names) do
            local key = "n_" .. tostring(name) .. "_" .. tostring(amt)
            local used = sets[key] and sets[key].used or {}
            table.insert(used, idx)
            sets[key] = { mix = { name = name, amt = amt }, used = used }
        end
        for tag, amt in pairs(recipe.tags) do
            local key = "t_" .. tostring(tag) .. "_" .. tostring(amt)
            local used = sets[key] and sets[key].used or {}
            table.insert(used, idx)
            sets[key] = { mix = { tag = tag, amt = amt }, used = used }
        end
    end

    local uniques = {}
    for _, data in pairs(sets) do
        if #data.used == #list then
            table.insert(mix, data.mix)
        else
            table.insert(uniques, data)
        end
    end

    if #uniques > 0 then
        local alt = {}
        for _, data in ipairs(uniques) do
            for _, uidx in ipairs(data.used) do
                if not alt[uidx] then
                    alt[uidx] = data.mix
                elseif alt[uidx].amt then
                    alt[uidx] = { alt[uidx], data.mix }
                else
                    table.insert(alt[uidx], data.mix)
                end
            end
        end
        table.insert(mix, alt)
    end

    return mix
end

function KnownFoods:_Decomposition(minmix)
    local recipe = { minnames = {}, mintags = {} }
    local list = {}
    self:_DecompositionStep(minmix, recipe, list)
    return list
end

function KnownFoods:_DecompositionStep(mix, recipe, list)
    for i = 1, #mix do
        local last = table.remove(mix)
        if last.amt then
            if last.name then
                recipe.minnames[last.name] = recipe.minnames[last.name] and (recipe.minnames[last.name] + last.amt) or last.amt
            elseif last.tag then
                recipe.mintags[last.tag] = recipe.mintags[last.tag] and (recipe.mintags[last.tag] + last.amt) or last.amt
            end
        else
            for _, branch in ipairs(last) do
                table.insert(mix, branch)
                self:_DecompositionStep(mix, deepcopy(recipe), list)
                table.remove(mix)
            end
            return
        end
    end
    table.insert(list, recipe)
end

local function MergeMetaFields(dst, src)
    if type(src) ~= "table" then
        return
    end
    for k, v in pairs(src) do
        if k == "supportedCookers" and type(v) == "table" then
            dst.supportedCookers = dst.supportedCookers or {}
            for cookerName, supported in pairs(v) do
                if supported then
                    dst.supportedCookers[cookerName] = true
                end
            end
        elseif dst[k] == nil or k == "health" or k == "hunger" or k == "sanity"
            or k == "priority" or k == "weight" or k == "cooktime" or k == "perishtime"
            or k == "cookbook_atlas" or k == "cookbook_tex" or k == "overridebuild" then
            if v ~= nil then
                dst[k] = v
            end
        end
    end
end

function KnownFoods:_BuildFallbackRecipe(foodName, rawMeta)
    local recipe = {
        name = foodName,
        parsed = false,
        times_cooked = 0,
        minnames = {},
        mintags = {},
        maxnames = {},
        maxtags = {},
        minlist = {},
        minmix = {},
        maxmix = {},
        supportedCookers = {},
    }
    MergeMetaFields(recipe, rawMeta)
    recipe.priority = type(recipe.priority) == "number" and recipe.priority or 0
    recipe.weight = type(recipe.weight) == "number" and recipe.weight or 1
    return recipe
end

function KnownFoods:_ApplyLoadedStats(foodName, target)
    local saved = self._loadedfoods[foodName]
    if type(saved) == "table" then
        for k, v in pairs(saved) do
            target[k] = v
        end
    end
end

function KnownFoods:_BuildKnownFoodEntry(foodName, sourceRecipe)
    if IsSpicedFoodName(foodName) then
        return nil
    end

    -- Skip recipes that only belong to excluded cookers (like portablespicer)
    local hasValidCooker = false
    if type(sourceRecipe.supportedCookers) == "table" then
        for cookerName, supported in pairs(sourceRecipe.supportedCookers) do
            if supported and not (IsExcludedCookingPot ~= nil and IsExcludedCookingPot(cookerName)) and cookerName ~= "portablespicer" then
                hasValidCooker = true
                break
            end
        end
    end
    if not hasValidCooker then
        return nil
    end

    local sampleCooker = PickSampleCooker(sourceRecipe, self._basicCooker)
    local built = nil

    if type(sourceRecipe.test) == "function" then
        local rawRecipe = self:_SmartSearch(sourceRecipe.test, sampleCooker)
        if rawRecipe and self:MinimizeRecipe(foodName, rawRecipe, sampleCooker) then
            rawRecipe.parsed = true
            built = rawRecipe
        end
    end

    -- Never drop a valid modded recipe even if static reverse-engineering fails
    if built == nil then
        built = self:_BuildFallbackRecipe(foodName, sourceRecipe)
    end

    self:_ApplyLoadedStats(foodName, built)
    return built
end

function KnownFoods:OnAfterLoad(config)
    self._config = config or {}
    self._Cooking = self._Cooking or require("cooking")

    -- Copy ingredients so server merges never mutate DST's shared cooking.ingredients unexpectedly
    self._ingredients = {}
    if self._Cooking and type(self._Cooking.ingredients) == "table" then
        for name, data in pairs(self._Cooking.ingredients) do
            local tags_copy = {}
            if type(data) == "table" and type(data.tags) == "table" then
                for tag, val in pairs(data.tags) do
                    tags_copy[tag] = val
                end
            end
            self._ingredients[name] = { tags = tags_copy }
        end
    end
    self:_FillIngredients()

    self._cookerRecipes = {}
    if self._Cooking and type(self._Cooking.recipes) == "table" then
        for cookerName, recipes in pairs(self._Cooking.recipes) do
            local excluded = (IsExcludedCookingPot ~= nil and IsExcludedCookingPot(cookerName)) or cookerName == "portablespicer"
            if not excluded and type(recipes) == "table" then
                if AddCookingPot ~= nil then
                    AddCookingPot(cookerName)
                end
                for foodName, recipe in pairs(recipes) do
                    if type(recipe) == "table" and not IsSpicedFoodName(foodName) then
                        local key = recipe.name or foodName
                        if self._cookerRecipes[key] == nil then
                            local copy = {}
                            for k, v in pairs(recipe) do
                                copy[k] = v
                            end
                            copy.name = key
                            copy.supportedCookers = {}
                            self._cookerRecipes[key] = copy
                        end
                        self._cookerRecipes[key].supportedCookers[cookerName] = true
                    end
                end
            end
        end
    end

    self._knownfoods = {}
    for foodName, recipe in pairs(self._cookerRecipes) do
        local entry = self:_BuildKnownFoodEntry(foodName, recipe)
        if entry ~= nil then
            self._knownfoods[foodName] = entry
        end
    end

    self._loaded = true

    if self._pendingCatalog ~= nil then
        local pending = self._pendingCatalog
        self._pendingCatalog = nil
        self:MergeServerCatalog(pending)
    end
end

-- Merge authoritative server catalog (ingredients, cookers, and recipes including server-only ones).
function KnownFoods:MergeServerCatalog(catalog)
    if type(catalog) ~= "table" then
        return false
    end

    if not self._loaded then
        self._pendingCatalog = catalog
        return false
    end

    local changed = false
    local newIngredients = false

    if type(catalog.cookers) == "table" and AddCookingPot ~= nil then
        for cookerName, enabled in pairs(catalog.cookers) do
            if enabled and not (IsExcludedCookingPot ~= nil and IsExcludedCookingPot(cookerName)) and cookerName ~= "portablespicer" then
                AddCookingPot(cookerName)
            end
        end
    end

    if type(catalog.ingredients) == "table" then
        for name, tags in pairs(catalog.ingredients) do
            if type(name) == "string" and type(tags) == "table" then
                if self._ingredients[name] == nil then
                    newIngredients = true
                end
                local copy = {}
                for tag, val in pairs(tags) do
                    if type(val) == "number" then
                        copy[tag] = val
                    end
                end
                self._ingredients[name] = { tags = copy }
            end
        end
        self:_FillIngredients()
    end

    if type(catalog.recipes) == "table" then
        for foodName, meta in pairs(catalog.recipes) do
            if type(foodName) == "string" and type(meta) == "table" and not IsSpicedFoodName(foodName) then
                local existingRaw = self._cookerRecipes[foodName]
                if existingRaw == nil then
                    local copy = {}
                    MergeMetaFields(copy, meta)
                    copy.name = copy.name or foodName
                    self._cookerRecipes[foodName] = copy
                    existingRaw = copy
                else
                    MergeMetaFields(existingRaw, meta)
                end

                local existingKnown = self._knownfoods[foodName]
                if existingKnown == nil then
                    local entry = self:_BuildKnownFoodEntry(foodName, existingRaw)
                    if entry ~= nil then
                        self._knownfoods[foodName] = entry
                        changed = true
                    end
                else
                    MergeMetaFields(existingKnown, meta)
                    -- Retry parsing if previously unparsed and new server ingredients arrived
                    if newIngredients and not existingKnown.parsed and type(existingRaw.test) == "function" then
                        local retried = self:_BuildKnownFoodEntry(foodName, existingRaw)
                        if retried ~= nil then
                            retried.times_cooked = existingKnown.times_cooked or retried.times_cooked
                            self._knownfoods[foodName] = retried
                            changed = true
                        end
                    end
                end
            end
        end
    end

    return changed or newIngredients
end

-- Ensure any recipe returned dynamically at runtime by the server exists in _knownfoods.
function KnownFoods:EnsureRecipeFromServer(meta, cookerName)
    if type(meta) ~= "table" or type(meta.name) ~= "string" then
        return nil, false
    end
    local foodName = meta.name
    local existing = self._knownfoods[foodName]
    if existing ~= nil then
        MergeMetaFields(existing, meta)
        if cookerName ~= nil then
            existing.supportedCookers = existing.supportedCookers or {}
            existing.supportedCookers[cookerName] = true
        end
        return existing, false
    end

    local raw = self._cookerRecipes[foodName] or {}
    MergeMetaFields(raw, meta)
    raw.name = foodName
    raw.supportedCookers = raw.supportedCookers or {}
    if cookerName ~= nil then
        raw.supportedCookers[cookerName] = true
    end
    self._cookerRecipes[foodName] = raw

    local entry = self:_BuildFallbackRecipe(foodName, raw)
    self:_ApplyLoadedStats(foodName, entry)
    self._knownfoods[foodName] = entry
    return entry, true
end

-- Perform bounded iterative search to reverse-engineer static recipe requirements.
function KnownFoods:_SmartSearch(test, cookerName)
    local tags = {}
    local names = {}

    local tags_proxy = {}
    local names_proxy = {}

    local access_list = {}
    local isSpicedFoodRecipe = false

    setmetatable(names_proxy, {
        __index = function(_, field)
            if type(field) ~= "string" then
                return nil
            end
            if self._ingredients[field] ~= nil then
                table.insert(access_list, { type = "names", field = field })
                return names[field]
            elseif string.find(field, self._SPICE_PREFIX, 1, true) == 1 or self._cookerRecipes[field] ~= nil then
                isSpicedFoodRecipe = true
                return nil
            else
                -- Allow modded recipes referencing cross-mod or dynamic ingredients without failing immediately
                table.insert(access_list, { type = "names", field = field })
                return names[field]
            end
        end
    })

    setmetatable(tags_proxy, {
        __index = function(_, field)
            if type(field) ~= "string" then
                return nil
            end
            table.insert(access_list, { type = "tags", field = field })
            return tags[field]
        end
    })

    local steps = 0
    while steps < MAX_SEARCH_STEPS do
        steps = steps + 1
        access_list = {}
        local result = self:_ptest(test, names_proxy, tags_proxy, cookerName)

        if isSpicedFoodRecipe then
            return false
        elseif result == 1 then
            return self:_RawToSimple(names, tags)
        elseif result == -3 or #access_list == 0 then
            return false
        elseif result == -2 then
            -- Fixed original Craft Pot bug: initialize actual names/tags to a valid non-nil positive value
            -- (in DST cooking, missing ingredients/tags are nil, never 0) and stop at idx=1.
            local found = false
            for idx = #access_list, 1, -1 do
                local acc = access_list[idx]
                local target = acc.type == "tags" and tags or names
                if target[acc.field] == nil then
                    target[acc.field] = (acc.type == "tags") and self._dtag or 1
                    found = true
                    break
                end
            end
            if not found then
                return false
            end
        else
            -- result == 0 or -1: increment the last accessed field
            local access = table.remove(access_list)
            if access == nil then
                return false
            end
            if access.type == "tags" then
                tags[access.field] = (tags[access.field] or 0) + self._dtag
                if tags[access.field] > 4 then
                    return false
                end
            elseif access.type == "names" then
                names[access.field] = (names[access.field] or 0) + 1
                if names[access.field] > 4 then
                    return false
                end
            end
        end
    end

    return false
end

function KnownFoods:_RawToSimple(names, tags)
    local recipe = {
        minnames = {},
        mintags = {},
        maxnames = {},
        maxtags = {},
    }

    for name, amount in pairs(names) do
        if amount < 1000 then
            recipe.maxnames[name] = amount
        end
        if amount > 0 then
            recipe.minnames[name] = amount
        end
    end

    for tag, amount in pairs(tags) do
        if amount < 1000 then
            recipe.maxtags[tag] = amount
        end
        if amount > 0 then
            recipe.mintags[tag] = amount
        end
    end

    return recipe
end

function KnownFoods:MinimizeRecipe(foodname, recipe, cookerName)
    recipe.name = foodname
    recipe.times_cooked = 0
    for k, v in pairs(self._cookerRecipes[foodname]) do
        recipe[k] = v
    end
    recipe.priority = type(recipe.priority) == "number" and recipe.priority or 0
    recipe.weight = type(recipe.weight) == "number" and recipe.weight or 1

    local names = {}
    local tags = {}
    local test = recipe.test

    for name, amount in pairs(recipe.minnames) do
        names[name] = amount
    end
    for tag, amount in pairs(recipe.mintags) do
        tags[tag] = amount
    end

    if self:_ptest(test, names, tags, cookerName) ~= 1 then
        return false
    end

    local buffer = nil

    -- find minnames
    for name, amount in pairs(names) do
        names[name] = nil
        if self:_ptest(test, names, tags, cookerName) == 1 then
            recipe.minnames[name] = nil
        else
            names[name] = amount - 1
            if self:_ptest(test, names, tags, cookerName) ~= 1 then
                names[name] = amount
            else
                names[name] = 1
                while self:_ptest(test, names, tags, cookerName) ~= 1 and names[name] <= 4 do
                    names[name] = names[name] + 1
                end
                recipe.minnames[name] = names[name]
            end
        end
    end

    -- find mintags
    for tag, amount in pairs(tags) do
        tags[tag] = nil
        if self:_ptest(test, names, tags, cookerName) == 1 then
            recipe.mintags[tag] = nil
        else
            tags[tag] = amount - self._dtag
            if self:_ptest(test, names, tags, cookerName) ~= 1 then
                tags[tag] = amount
            else
                tags[tag] = self._dtag
                while self:_ptest(test, names, tags, cookerName) ~= 1 and tags[tag] < 1001 do
                    tags[tag] = tags[tag] + self._dtag
                end
                recipe.mintags[tag] = tags[tag]
            end
        end
    end

    -- find maxnames
    local maxtest
    for name, _ in pairs(self._allnames) do
        buffer = names[name] or nil
        maxtest = math.max(recipe.minnames[name] and recipe.minnames[name] + 1 or 0, recipe.maxnames[name] and recipe.maxnames[name] + 1 or 0, 1)
        names[name] = maxtest
        if self:_ptest(test, names, tags, cookerName) == 1 then
            names[name] = 4
            if self:_ptest(test, names, tags, cookerName) == 1 then
                recipe.maxnames[name] = nil
            else
                names[name] = maxtest + 1
                while self:_ptest(test, names, tags, cookerName) == 1 and names[name] <= 4 do
                    names[name] = names[name] + 1
                end
                recipe.maxnames[name] = names[name] - 1
            end
        else
            repeat
                names[name] = names[name] - 1
            until names[name] <= 0 or self:_ptest(test, names, tags, cookerName) == 1
            recipe.maxnames[name] = names[name]
        end
        names[name] = buffer
    end

    -- find maxtags
    for tag, _ in pairs(self._alltags) do
        buffer = tags[tag] or nil
        maxtest = math.max(recipe.mintags[tag] and recipe.mintags[tag] + self._dtag or 0, recipe.maxtags[tag] and recipe.maxtags[tag] + self._dtag or 0, self._dtag)
        tags[tag] = maxtest
        if self:_ptest(test, names, tags, cookerName) == 1 then
            tags[tag] = 1000
            if self:_ptest(test, names, tags, cookerName) == 1 then
                recipe.maxtags[tag] = nil
            else
                tags[tag] = maxtest + self._dtag
                while self:_ptest(test, names, tags, cookerName) == 1 and tags[tag] < 1001 do
                    tags[tag] = tags[tag] + self._dtag
                end
                recipe.maxtags[tag] = tags[tag] - self._dtag
            end
        else
            repeat
                tags[tag] = tags[tag] - self._dtag
            until tags[tag] <= 0 or self:_ptest(test, names, tags, cookerName) == 1
            recipe.maxtags[tag] = tags[tag]
        end
        tags[tag] = buffer
    end

    -- analog recipe finder
    local minnames = recipe.minnames
    local mintags = recipe.mintags
    local minnames_list = deepcopy(minnames)
    local mintags_list = deepcopy(mintags)

    recipe.minlist = { { names = minnames_list, tags = mintags_list } }

    for minname, _ in pairs(minnames_list) do
        buffer = minnames[minname]
        minnames[minname] = minnames[minname] > 1 and minnames[minname] - 1 or nil

        for name, _ in pairs(self._allnames) do
            if name ~= minname then
                minnames[name] = minnames[name] and minnames[name] + 1 or 1
                if self:_ptest(test, minnames, mintags, cookerName) == 1 then
                    table.insert(recipe.minlist, { names = deepcopy(minnames), tags = deepcopy(mintags) })
                end
                minnames[name] = minnames[name] > 1 and minnames[name] - 1 or nil
            end
        end

        for tag, _ in pairs(self._alltags) do
            mintags[tag] = mintags[tag] and mintags[tag] + 1 or 1
            if self:_ptest(test, minnames, mintags, cookerName) == 1 then
                table.insert(recipe.minlist, { names = deepcopy(minnames), tags = deepcopy(mintags) })
            end
            mintags[tag] = mintags[tag] > 1 and mintags[tag] - 1 or nil
        end

        minnames[minname] = buffer
    end

    for mintag, _ in pairs(mintags_list) do
        buffer = mintags[mintag]
        mintags[mintag] = mintags[mintag] > 1 and mintags[mintag] - 1 or nil

        for name, _ in pairs(self._allnames) do
            minnames[name] = minnames[name] and minnames[name] + 1 or 1
            if self:_ptest(test, minnames, mintags, cookerName) == 1 then
                table.insert(recipe.minlist, { names = deepcopy(minnames), tags = deepcopy(mintags) })
            end
            minnames[name] = minnames[name] > 1 and minnames[name] - 1 or nil
        end

        for tag, _ in pairs(self._alltags) do
            if tag ~= mintag then
                mintags[tag] = mintags[tag] and mintags[tag] + 1 or 1
                if self:_ptest(test, minnames, mintags, cookerName) == 1 then
                    table.insert(recipe.minlist, { names = deepcopy(minnames), tags = deepcopy(mintags) })
                end
                mintags[tag] = mintags[tag] > 1 and mintags[tag] - 1 or nil
            end
        end

        mintags[mintag] = buffer
    end

    recipe.minmix = self:_Composition(recipe.minlist)
    recipe.maxmix = self:_Composition({ { names = recipe.maxnames, tags = recipe.maxtags } })

    for _, minset in ipairs(recipe.minlist) do
        for name, name_amt in pairs(minset.names) do
            local ing = self._ingredients[name]
            if ing and type(ing.tags) == "table" then
                for tag, tag_amt in pairs(ing.tags) do
                    if minset.tags[tag] then
                        minset.tags[tag] = minset.tags[tag] - tag_amt * name_amt
                        if minset.tags[tag] <= 0 then
                            minset.tags[tag] = nil
                        end
                    end
                end
            end
        end
    end

    return true
end

function KnownFoods:_Test(foodname, names, tags, cookerName)
    local raw = self._cookerRecipes[foodname]
    if raw and type(raw.test) == "function" then
        return self:_ptest(raw.test, names, tags, cookerName) == 1
    end
    return false
end

function KnownFoods:_TestMax(foodname, names, tags)
    local recipe = self._knownfoods[foodname]
    if not recipe then
        return false
    end
    -- Complex/server-only unparsed recipes should not be prematurely disqualified while pot is partially filled
    if recipe.parsed == false then
        return true
    end

    for name, amt in pairs(names) do
        if recipe.maxnames[name] and amt > recipe.maxnames[name] then
            return false
        end
    end

    for tag, amt in pairs(tags) do
        if recipe.maxtags[tag] and amt > recipe.maxtags[tag] then
            return false
        end
    end

    return true
end

function KnownFoods:_FillIngredients(num_names)
    self._allnames = {}
    self._alltags = {}
    for name, data in pairs(self._ingredients) do
        self._allnames[name] = num_names or 4
        if type(data) == "table" and type(data.tags) == "table" then
            for tag, _ in pairs(data.tags) do
                if not self._alltags[tag] then
                    self._alltags[tag] = 1000
                end
            end
        end
    end
end

function KnownFoods:IncrementCookCounter(foodname)
    if foodname and self._knownfoods[foodname] then
        local times_cooked = self._knownfoods[foodname].times_cooked or 0
        self._knownfoods[foodname].times_cooked = times_cooked + 1
        self:OnSave()
    end
end

function KnownFoods:IsRecipeUnlocked(recipe)
    if not self._config.lock_uncooked then
        return true
    end
    if recipe.times_cooked and recipe.times_cooked > 0 then
        return true
    end
    if TheCookbook ~= nil and TheCookbook.IsUnlocked ~= nil then
        local ok, unlocked = pcall(TheCookbook.IsUnlocked, TheCookbook, recipe.name)
        if ok and unlocked then
            return true
        end
    end
    return false
end

function KnownFoods:GetKnownFoods()
    return self._knownfoods
end

function KnownFoods:UpdateRecipe(recipe, ingdata, cookerName)
    recipe.reqsmatch = false
    recipe.reqsmismatch = false
    recipe.readytocook = false
    recipe.chance = nil
    recipe.unlocked = self:IsRecipeUnlocked(recipe)

    if not self:_TestMax(recipe.name, ingdata.names, ingdata.tags) then
        recipe.reqsmismatch = true
    end
    if self:_Test(recipe.name, ingdata.names, ingdata.tags, cookerName) then
        recipe.reqsmatch = true
    end
end

return KnownFoods
