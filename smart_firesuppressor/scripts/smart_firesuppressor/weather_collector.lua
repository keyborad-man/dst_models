local WeatherCollector = {}

local CANOPY_TAGS = { "shadecanopy" }
local CANOPY_SMALL_TAGS = { "shadecanopysmall" }

local function IsUnderCanopy(inst, x, z)
    local range = TUNING.SHADE_CANOPY_RANGE or 28
    if TheSim:CountEntities(x, 0, z, range, CANOPY_TAGS) > 0 then
        return true
    end
    local small_range = TUNING.SHADE_CANOPY_RANGE_SMALL or 22
    if TheSim:CountEntities(x, 0, z, small_range, CANOPY_SMALL_TAGS) > 0 then
        return true
    end
    return false
end

local function IsSheltered(inst)
    if inst.components.rainimmunity ~= nil then
        return true
    end

    local x, _, z = inst.Transform:GetWorldPosition()

    if GetRainDomesAtXZ ~= nil then
        local domes = GetRainDomesAtXZ(x, z)
        if domes ~= nil and #domes > 0 then
            return true
        end
    end

    if IsUnderCanopy(inst, x, z) then
        return true
    end

    return false
end

local function GetActivePrecipitation()
    local worldstate = TheWorld ~= nil and TheWorld.state or nil
    if worldstate == nil then
        return nil, 0
    end

    if worldstate.isacidraining then
        return nil, 0
    end

    local rate = worldstate.precipitationrate or 0
    if rate <= 0 then
        return nil, 0
    end

    if worldstate.issnowing then
        return "snow", rate
    elseif worldstate.israining then
        return "rain", rate
    end

    return nil, 0
end

local function SetCollectingState(inst, state, is_collecting, precip_kind)
    if state.is_collecting ~= is_collecting or state.precip_kind ~= precip_kind then
        state.is_collecting = is_collecting
        state.precip_kind = precip_kind
        if inst._smart_fs_refresh_ui ~= nil then
            inst._smart_fs_refresh_ui(inst)
        end
    end
end

function WeatherCollector.CollectStep(inst, dt, cfg)
    local state = inst._smart_fs
    local fueled = inst.components.fueled
    if state == nil or fueled == nil or dt <= 0 or cfg.collect_rate_mult <= 0 then
        if state ~= nil then
            SetCollectingState(inst, state, false, nil)
        end
        return
    end

    if inst:HasTag("burnt") then
        SetCollectingState(inst, state, false, nil)
        return
    end

    local precip_kind, precip_rate = GetActivePrecipitation()
    if precip_kind == nil then
        SetCollectingState(inst, state, false, nil)
        return
    end

    if IsSheltered(inst) then
        SetCollectingState(inst, state, false, nil)
        return
    end

    if fueled:GetPercent() >= 1 then
        SetCollectingState(inst, state, false, nil)
        return
    end

    local day_time = TUNING.TOTAL_DAY_TIME or 480
    local base_rate = fueled.maxfuel / day_time
    local kind_mult = (precip_kind == "snow") and cfg.snow_collect_mult or 1.0
    local delta = base_rate * kind_mult * cfg.collect_rate_mult * precip_rate * dt

    if delta <= 0 then
        SetCollectingState(inst, state, false, nil)
        return
    end

    SetCollectingState(inst, state, true, precip_kind)

    fueled:DoDelta(delta)

    if not inst.on and not state.manual_off and fueled:GetPercent() >= cfg.auto_resume_percent then
        if inst.components.machine ~= nil then
            inst.components.machine:TurnOn()
        end
    end
end

function WeatherCollector.Attach(inst, cfg)
    if cfg.collect_rate_mult <= 0 then
        return
    end

    local state = inst._smart_fs
    if state.collect_task ~= nil then
        state.collect_task:Cancel()
    end

    local period = cfg.collect_period
    state.collect_task = inst:DoPeriodicTask(period, function(target)
        WeatherCollector.CollectStep(target, period, cfg)
    end, math.random() * period)

    local old_longupdate = inst.OnLongUpdate
    inst.OnLongUpdate = function(target, dt)
        if old_longupdate ~= nil then
            old_longupdate(target, dt)
        end
        if dt ~= nil and dt > 0 then
            WeatherCollector.CollectStep(target, dt, cfg)
        end
    end
end

return WeatherCollector
