local Config = {}

Config.AUTO_RESUME_PERCENT = 0.05
Config.SNOW_COLLECT_MULT = 1.5
Config.COLLECT_PERIOD = 1.0
Config.PLACER_SCALE = 1.55

Config.CAMPFIRE_PREFABS = {
    campfire = true,
    firepit = true,
    coldfire = true,
    coldfirepit = true,
    nightlight = true,
    dragonflyfurnace = true,
    cotl_tabernacle_level1 = true,
    cotl_tabernacle_level2 = true,
    cotl_tabernacle_level3 = true,
}

function Config.Load(GetModConfigData)
    local range_mult = tonumber(GetModConfigData("range_mult"))
    if range_mult == nil or range_mult < 0.5 then
        range_mult = 1.0
    elseif range_mult > 3.0 then
        range_mult = 3.0
    end

    local standby_fuel_rate = tonumber(GetModConfigData("standby_fuel_rate"))
    if standby_fuel_rate == nil or standby_fuel_rate < 0 then
        standby_fuel_rate = 0.05
    end

    local standby_cooldown = tonumber(GetModConfigData("standby_cooldown"))
    if standby_cooldown == nil or standby_cooldown < 1 then
        standby_cooldown = 5
    end

    local ignore_campfires = GetModConfigData("ignore_campfires")
    if ignore_campfires == nil then
        ignore_campfires = true
    end

    local collect_rate_mult = tonumber(GetModConfigData("collect_rate_mult"))
    if collect_rate_mult == nil or collect_rate_mult < 0 then
        collect_rate_mult = 1.0
    end

    local ice_fuel_percent = tonumber(GetModConfigData("ice_fuel_percent"))
    if ice_fuel_percent == nil or ice_fuel_percent < 0 then
        ice_fuel_percent = 0.10
    end

    local irrigate_amount = tonumber(GetModConfigData("irrigate_amount"))
    if irrigate_amount == nil or irrigate_amount < 0 then
        irrigate_amount = 0
    end

    local inspect_status = GetModConfigData("inspect_status")
    if inspect_status == nil then
        inspect_status = true
    end

    return {
        range_mult = range_mult,
        placer_scale = Config.PLACER_SCALE,
        standby_fuel_rate = standby_fuel_rate,
        standby_cooldown = standby_cooldown,
        ignore_campfires = ignore_campfires,
        collect_rate_mult = collect_rate_mult,
        ice_fuel_percent = ice_fuel_percent,
        irrigate_amount = irrigate_amount,
        inspect_status = inspect_status,
        auto_resume_percent = Config.AUTO_RESUME_PERCENT,
        snow_collect_mult = Config.SNOW_COLLECT_MULT,
        collect_period = Config.COLLECT_PERIOD,
        campfire_prefabs = Config.CAMPFIRE_PREFABS,
    }
end

return Config
