local Sync = {}

Sync.RPC_NAMESPACE = "CraftPotPlus"
Sync.CHUNK_SIZE = 800

Sync.DEFAULT_ALIASES = {
    cookedsmallmeat = "smallmeat_cooked",
    cookedmonstermeat = "monstermeat_cooked",
    cookedmeat = "meat_cooked",
}

local function CopyTags(tags)
    local out = {}
    if type(tags) == "table" then
        for k, v in pairs(tags) do
            if type(v) == "number" then
                out[k] = v
            end
        end
    end
    return out
end

-- Build { names = ..., tags = ... } aligned with DST's cooking.GetIngredientValues.
-- Unlike original Craft Pot, ALL placed prefabs are counted in `names` even if absent from `ingredients`.
function Sync.BuildIngredientValues(prefablist, ingredients, aliases)
    local names = {}
    local tags = {}
    local alias_map = aliases or Sync.DEFAULT_ALIASES
    local ing_map = ingredients or {}

    if type(prefablist) == "table" then
        for _, entry in pairs(prefablist) do
            local raw_name, amt
            if type(entry) == "table" then
                raw_name = entry.name
                amt = entry.amt or 1
            else
                raw_name = entry
                amt = 1
            end

            if type(raw_name) == "string" and raw_name ~= "" then
                local name = alias_map[raw_name] or raw_name
                names[name] = (names[name] or 0) + amt

                local data = ing_map[name]
                if data ~= nil and type(data.tags) == "table" then
                    for tag, val in pairs(data.tags) do
                        if type(val) == "number" then
                            tags[tag] = (tags[tag] or 0) + val * amt
                        end
                    end
                end
            end
        end
    end

    return { names = names, tags = tags }
end

local function SerializeRecipeMeta(foodName, recipe)
    return {
        name = recipe.name or foodName,
        priority = type(recipe.priority) == "number" and recipe.priority or 0,
        weight = type(recipe.weight) == "number" and recipe.weight or 1,
        health = type(recipe.health) == "number" and recipe.health or nil,
        hunger = type(recipe.hunger) == "number" and recipe.hunger or nil,
        sanity = type(recipe.sanity) == "number" and recipe.sanity or nil,
        cooktime = type(recipe.cooktime) == "number" and recipe.cooktime or nil,
        perishtime = type(recipe.perishtime) == "number" and recipe.perishtime or nil,
        foodtype = type(recipe.foodtype) == "string" and recipe.foodtype or nil,
        cookbook_atlas = type(recipe.cookbook_atlas) == "string" and recipe.cookbook_atlas or nil,
        cookbook_tex = type(recipe.cookbook_tex) == "string" and recipe.cookbook_tex or nil,
        overridebuild = type(recipe.overridebuild) == "string" and recipe.overridebuild or nil,
    }
end

-- Server-authoritative full-pot prediction.
-- Evaluates every recipe registered for `cookerName` using real `recipe.test(cookerName, names, tags)`
-- and computes exact weight-based probabilities across all tied top-priority candidates.
function Sync.EvaluateCookerPrediction(cookerName, prefablist, cookingModule, aliases)
    if type(cookerName) ~= "string" or cookingModule == nil then
        return {}
    end

    local ingdata = Sync.BuildIngredientValues(prefablist, cookingModule.ingredients, aliases)
    local recipes = cookingModule.recipes and cookingModule.recipes[cookerName]
    local candidates = {}

    if type(recipes) == "table" then
        for foodName, recipe in pairs(recipes) do
            if type(recipe) == "table" and type(recipe.test) == "function" then
                local ok, matched = pcall(recipe.test, cookerName, ingdata.names, ingdata.tags)
                if ok and matched then
                    table.insert(candidates, { foodName = foodName, recipe = recipe })
                end
            end
        end
    end

    local top_candidates = {}
    if #candidates > 0 then
        table.sort(candidates, function(a, b)
            local pa = type(a.recipe.priority) == "number" and a.recipe.priority or 0
            local pb = type(b.recipe.priority) == "number" and b.recipe.priority or 0
            if pa ~= pb then
                return pa > pb
            end
            return (a.recipe.name or a.foodName) < (b.recipe.name or b.foodName)
        end)

        local top_priority = type(candidates[1].recipe.priority) == "number" and candidates[1].recipe.priority or 0
        for _, item in ipairs(candidates) do
            local p = type(item.recipe.priority) == "number" and item.recipe.priority or 0
            if p < top_priority then
                break
            end
            table.insert(top_candidates, item)
        end
    elseif type(cookingModule.CalculateRecipe) == "function" then
        -- Fallback for heavily customized mods that override cooking.CalculateRecipe directly
        local ok, product, cooktime = pcall(cookingModule.CalculateRecipe, cookerName, prefablist)
        if ok and type(product) == "string" and product ~= "" then
            local fallback_recipe = (cookingModule.GetRecipe and cookingModule.GetRecipe(cookerName, product))
                or (recipes and recipes[product])
                or { name = product, cooktime = cooktime, weight = 1, priority = 0 }
            table.insert(top_candidates, { foodName = product, recipe = fallback_recipe })
        end
    end

    if #top_candidates == 0 then
        return {}
    end

    table.sort(top_candidates, function(a, b)
        local wa = type(a.recipe.weight) == "number" and a.recipe.weight or 1
        local wb = type(b.recipe.weight) == "number" and b.recipe.weight or 1
        if wa ~= wb then
            return wa > wb
        end
        return (a.recipe.name or a.foodName) < (b.recipe.name or b.foodName)
    end)

    local total_weight = 0
    for _, item in ipairs(top_candidates) do
        local w = type(item.recipe.weight) == "number" and item.recipe.weight or 1
        if w > 0 then
            total_weight = total_weight + w
        end
    end

    local results = {}
    for _, item in ipairs(top_candidates) do
        local meta = SerializeRecipeMeta(item.foodName, item.recipe)
        local w = meta.weight > 0 and meta.weight or 0
        if total_weight > 0 then
            meta.chance = w / total_weight
        else
            meta.chance = 1 / #top_candidates
        end
        table.insert(results, meta)
    end

    return results
end

-- Collect compact JSON-serializable server cooking catalog (ingredients + recipes metadata + cookers).
function Sync.CollectServerCatalog(cookingModule, excludedCookers)
    local catalog = {
        ingredients = {},
        recipes = {},
        cookers = {},
    }
    if cookingModule == nil then
        return catalog
    end

    local excluded = excludedCookers or { portablespicer = true }

    if type(cookingModule.ingredients) == "table" then
        for name, data in pairs(cookingModule.ingredients) do
            if type(name) == "string" and type(data) == "table" then
                catalog.ingredients[name] = CopyTags(data.tags)
            end
        end
    end

    if type(cookingModule.recipes) == "table" then
        for cookerName, cookerRecipes in pairs(cookingModule.recipes) do
            if type(cookerName) == "string" and not excluded[cookerName] and type(cookerRecipes) == "table" then
                catalog.cookers[cookerName] = true
                for foodName, recipe in pairs(cookerRecipes) do
                    if type(foodName) == "string" and type(recipe) == "table" then
                        local key = recipe.name or foodName
                        local entry = catalog.recipes[key]
                        if entry == nil then
                            entry = SerializeRecipeMeta(foodName, recipe)
                            entry.supportedCookers = {}
                            catalog.recipes[key] = entry
                        end
                        entry.supportedCookers[cookerName] = true
                    end
                end
            end
        end
    end

    return catalog
end

-- Split a large serialized payload into RPC-safe chunks.
function Sync.ChunkString(str, maxLen)
    local limit = maxLen or Sync.CHUNK_SIZE
    local chunks = {}
    if type(str) ~= "string" or #str == 0 then
        return { "" }
    end
    local pos = 1
    local len = #str
    while pos <= len do
        table.insert(chunks, string.sub(str, pos, pos + limit - 1))
        pos = pos + limit
    end
    return chunks
end

-- Reassemble chunked payloads on the client.
function Sync.CreateChunkAssembler()
    local buffers = {}
    return {
        Push = function(_, syncId, seq, total, chunk)
            if type(syncId) ~= "number" or type(seq) ~= "number" or type(total) ~= "number" or total < 1 then
                return nil
            end
            local entry = buffers[syncId]
            if entry == nil or entry.total ~= total then
                entry = { total = total, count = 0, parts = {} }
                buffers[syncId] = entry
            end
            if entry.parts[seq] == nil then
                entry.parts[seq] = chunk or ""
                entry.count = entry.count + 1
            end
            if entry.count >= entry.total then
                local out = {}
                for i = 1, entry.total do
                    if entry.parts[i] == nil then
                        return nil
                    end
                    out[i] = entry.parts[i]
                end
                buffers[syncId] = nil
                return table.concat(out)
            end
            return nil
        end,
        Clear = function(_)
            buffers = {}
        end,
    }
end

return Sync
