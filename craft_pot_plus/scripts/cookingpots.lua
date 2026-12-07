-- Define or redefine global variables to store cooking pots and exclusions
global("COOKINGPOTS")
COOKINGPOTS = COOKINGPOTS or {}

global("EXCLUDED_COOKINGPOTS")
EXCLUDED_COOKINGPOTS = EXCLUDED_COOKINGPOTS or {}

-- Public API to register cookpots for mod compatibility (preserved from original Craft Pot)
global("AddCookingPot")
AddCookingPot = function(cookpotname, config)
    if type(cookpotname) == "string" and cookpotname ~= "" then
        COOKINGPOTS[cookpotname] = config or COOKINGPOTS[cookpotname] or {}
    end
end

-- Public API to exclude non-cooking stewer containers (e.g. spicer stations)
global("ExcludeCookingPot")
ExcludeCookingPot = function(cookpotname)
    if type(cookpotname) == "string" and cookpotname ~= "" then
        EXCLUDED_COOKINGPOTS[cookpotname] = true
    end
end

-- Vanilla cooking pots
AddCookingPot("cookpot")
AddCookingPot("portablecookpot")
AddCookingPot("archive_cookpot")

-- Known modded cooking pots (kept for explicit compatibility; others are auto-detected)
AddCookingPot("deluxpot")
AddCookingPot("medal_cookpot")

-- Excluded non-cooking containers that also use the stewer component
ExcludeCookingPot("portablespicer")

global("IsExcludedCookingPot")
IsExcludedCookingPot = function(prefab)
    return prefab ~= nil and EXCLUDED_COOKINGPOTS[prefab] == true
end

global("IsSupportedCookingPot")
IsSupportedCookingPot = function(target, cookingModule)
    if target == nil then
        return false
    end

    local inst = target.inst or target
    if inst == nil or inst.prefab == nil then
        return false
    end

    local prefab = inst.prefab
    if EXCLUDED_COOKINGPOTS[prefab] then
        return false
    end

    -- Explicit registration always wins
    if COOKINGPOTS[prefab] ~= nil then
        return true
    end

    -- Auto-detect any entity with stewer tag/component or registered cooker recipes
    local has_stewer = (inst.HasTag ~= nil and inst:HasTag("stewer"))
        or (inst.components ~= nil and inst.components.stewer ~= nil)

    local has_recipes = false
    if cookingModule == nil and type(require) == "function" then
        local ok, mod = pcall(require, "cooking")
        if ok then
            cookingModule = mod
        end
    end
    if cookingModule ~= nil and cookingModule.recipes ~= nil and cookingModule.recipes[prefab] ~= nil then
        has_recipes = true
    end

    if not has_stewer and not has_recipes then
        return false
    end

    -- Verify it actually exposes a container interface
    local has_container = (target.GetItems ~= nil or target.GetNumSlots ~= nil)
        or (inst.components ~= nil and inst.components.container ~= nil)
        or (inst.replica ~= nil and inst.replica.container ~= nil)

    return has_container
end

global("GetCookerSlotCount")
GetCookerSlotCount = function(cooker)
    if cooker == nil then
        return 4
    end

    local container = cooker
    if container.GetNumSlots == nil and container.numslots == nil then
        if cooker.replica ~= nil and cooker.replica.container ~= nil then
            container = cooker.replica.container
        elseif cooker.components ~= nil and cooker.components.container ~= nil then
            container = cooker.components.container
        elseif cooker.inst ~= nil then
            if cooker.inst.replica ~= nil and cooker.inst.replica.container ~= nil then
                container = cooker.inst.replica.container
            elseif cooker.inst.components ~= nil and cooker.inst.components.container ~= nil then
                container = cooker.inst.components.container
            end
        end
    end

    local slots = nil
    if container ~= nil then
        if container.GetNumSlots ~= nil then
            slots = container:GetNumSlots()
        elseif type(container.numslots) == "number" then
            slots = container.numslots
        end
    end

    if type(slots) == "number" and slots > 0 then
        return slots
    end
    return 4
end
