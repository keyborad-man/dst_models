local GetInventoryItemAtlas = require "utils/getinventoryitematlas"
local SanitizeAssets = require "utils/sanitizeassets"

local FALLBACK_ATLASES = {
    "images/inventoryimages.xml",
    "images/inventoryimages1.xml",
    "images/inventoryimages2.xml",
    "images/inventoryimages3.xml",
}

local function TryAtlas(atlas, tex)
    if type(atlas) ~= "string" or atlas == "" or type(tex) ~= "string" or tex == "" then
        return nil, nil
    end
    local resolved = resolvefilepath(atlas)
    if resolved and TheSim ~= nil and TheSim:AtlasContains(resolved, tex) then
        return tex, resolved
    end
    return nil, nil
end

local function EnsureTexSuffix(name)
    if type(name) ~= "string" or name == "" then
        return nil
    end
    if string.sub(name, -4) == ".tex" then
        return name
    end
    return name .. ".tex"
end

-- Resolve 64x64 inventory item icons first, then fall back to cookbook_atlas (256x256) if needed.
return function(prefab, recipe)
    local localized_name = (STRINGS and STRINGS.NAMES and STRINGS.NAMES[string.upper(prefab)]) or prefab
    local item_tex, atlas

    -- 1. Manually registered via Craft Pot mod API (highest explicit priority)
    if GetFoodAtlas ~= nil then
        local reg_img, reg_atlas = GetFoodAtlas(prefab)
        item_tex, atlas = TryAtlas(reg_atlas, EnsureTexSuffix(reg_img))
        if atlas then
            return item_tex, atlas, localized_name
        end
    end

    -- 2. DST registered 64x64 inventory item atlas lookup (covers vanilla + RegisterInventoryItemAtlas mods)
    local direct_tex = EnsureTexSuffix(prefab)
    local inv_atlas = GetInventoryItemAtlas(direct_tex)
    item_tex, atlas = TryAtlas(inv_atlas, direct_tex)
    if atlas then
        return item_tex, atlas, localized_name
    end

    -- 3. Recipe overridebuild / cookbook_tex via inventory atlas registry (64x64)
    if type(recipe) == "table" then
        for _, candidate in ipairs({ recipe.cookbook_tex, recipe.overridebuild }) do
            local cand_tex = EnsureTexSuffix(candidate)
            if cand_tex then
                local cand_atlas = GetInventoryItemAtlas(cand_tex)
                item_tex, atlas = TryAtlas(cand_atlas, cand_tex)
                if atlas then
                    return item_tex, atlas, localized_name
                end
            end
        end
    end

    -- 4. Inspect Prefabs[prefab].assets (both direct and quagmire_ migrated assets)
    local prefabData = Prefabs and Prefabs[prefab]
    if prefabData and type(prefabData.assets) == "table" then
        local found_tex = direct_tex
        local found_atlas = nil
        for _, asset in ipairs(prefabData.assets) do
            if asset.type == "INV_IMAGE" then
                found_tex = EnsureTexSuffix(asset.file)
                found_atlas = GetInventoryItemAtlas(found_tex) or found_atlas
                item_tex, atlas = TryAtlas(found_atlas, found_tex)
                if atlas then
                    return item_tex, atlas, localized_name
                end
            elseif asset.type == "ATLAS" then
                found_atlas = asset.file
                item_tex, atlas = TryAtlas(found_atlas, found_tex)
                if atlas then
                    return item_tex, atlas, localized_name
                end
                item_tex, atlas = TryAtlas(found_atlas, direct_tex)
                if atlas then
                    return item_tex, atlas, localized_name
                end
            end
        end

        for _, asset in ipairs(prefabData.assets) do
            if asset.type == "INV_IMAGE" then
                local q_tex = "quagmire_" .. EnsureTexSuffix(asset.file)
                local q_atlas = GetInventoryItemAtlas(q_tex)
                item_tex, atlas = TryAtlas(q_atlas, q_tex)
                if atlas then
                    return item_tex, atlas, localized_name
                end
            end
        end
    end

    -- 5. Scan standard vanilla inventory atlases
    for _, fb_atlas in ipairs(FALLBACK_ATLASES) do
        item_tex, atlas = TryAtlas(fb_atlas, direct_tex)
        if atlas then
            return item_tex, atlas, localized_name
        end
    end

    -- 6. Fallback to recipe's explicit atlas / cookbook_atlas (often 256x256, auto-scaled in FoodItem)
    if type(recipe) == "table" then
        if type(recipe.atlas) == "string" and recipe.atlas ~= "" then
            item_tex, atlas = TryAtlas(recipe.atlas, EnsureTexSuffix(recipe.image or prefab))
            if atlas then
                return item_tex, atlas, localized_name
            end
        end
        if type(recipe.cookbook_atlas) == "string" and recipe.cookbook_atlas ~= "" then
            local cb_tex = EnsureTexSuffix(recipe.cookbook_tex) or direct_tex
            item_tex, atlas = TryAtlas(recipe.cookbook_atlas, cb_tex)
            if atlas then
                return item_tex, atlas, localized_name
            end
            item_tex, atlas = TryAtlas(recipe.cookbook_atlas, direct_tex)
            if atlas then
                return item_tex, atlas, localized_name
            end
        end
    end

    return SanitizeAssets(nil, nil, localized_name)
end
