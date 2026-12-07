local Irrigation = {}

-- 正在灌溉的地块在此时间内不被其他雪球机瞄准（全服共享，每发刷新，避免多台雪球机重复浇同一块地）
local PENDING_TIME = 4
local CROP_MUST_TAGS = { "farmplantstress" } -- 仅作物，杂草不带此标签
local CROP_CANT_TAGS = { "FX", "INLIMBO", "burnt" }
local MAX_MOISTURE = TUNING.SOIL_MAX_MOISTURE_VALUE or 100

local pending_tiles = {}

function Irrigation.AddMoistureAt(x, y, z, amount)
    if TheWorld.components.farming_manager ~= nil then
        TheWorld.components.farming_manager:AddSoilMoistureAtPoint(x, y, z, amount)
    end
end

local function FindDryCropTile(inst, range)
    local farming_manager = TheWorld.components.farming_manager
    if farming_manager == nil then
        return nil
    end

    local map = TheWorld.Map
    local now = GetTime()
    local x, y, z = inst.Transform:GetWorldPosition()
    local checked = {}

    for _, crop in ipairs(TheSim:FindEntities(x, y, z, range, CROP_MUST_TAGS, CROP_CANT_TAGS)) do
        local cx, cy, cz = crop.Transform:GetWorldPosition()
        local tx, ty = map:GetTileCoordsAtPoint(cx, cy, cz)
        local key = tx * 10000 + ty
        if not checked[key] then
            checked[key] = true
            local expire = pending_tiles[key]
            if (expire == nil or expire < now) and not farming_manager:IsSoilMoistAtPoint(cx, cy, cz) then
                return key, Vector3(map:GetTileCenterPoint(tx, ty))
            end
        end
    end
    return nil
end

-- 由雪球机目标搜索调用：返回下一发灌溉弹的落点，无需灌溉时返回 nil
function Irrigation.NextShot(inst, range, amount)
    local state = inst._smart_fs
    local job = state.irrigate_job
    if job == nil then
        local key, pos = FindDryCropTile(inst, range)
        if key == nil then
            return nil
        end
        -- 地块变干时湿度为 0（原版只能判断干/湿），按每发补水量连续发射直至灌满，如每发 25 连发 4 次
        job = { key = key, pos = pos, remaining = math.ceil(MAX_MOISTURE / amount) }
        state.irrigate_job = job
    end

    job.remaining = job.remaining - 1
    if job.remaining <= 0 then
        state.irrigate_job = nil
    end
    pending_tiles[job.key] = GetTime() + PENDING_TIME
    return job.pos
end

-- 同原版雪球落地逻辑，仅把雪花特效换成水球的水花（含泼水音效）
local function OnHitIrrigate(inst)
    SpawnPrefab("waterballoon_splash").Transform:SetPosition(inst.Transform:GetWorldPosition())
    inst.components.wateryprotection:SpreadProtection(inst)
    inst:Remove()
end

-- 灌溉弹：浅蓝色，落地溅起水花并给所在农田地块加湿；不附加冰冻，避免冻住农田附近的蜜蜂、蝴蝶、友好果蝇等
function Irrigation.SetupProjectile(projectile, amount)
    -- 服务端设置的 AnimState 颜色会随网络实体同步到所有客户端
    projectile.AnimState:SetMultColour(0.55, 0.8, 1, 1)
    projectile.components.complexprojectile:SetOnHit(OnHitIrrigate)

    local wp = projectile.components.wateryprotection
    if wp == nil then
        return
    end
    wp.addcoldness = 0
    wp.onspreadprotectionfn = function(_, x, y, z)
        Irrigation.AddMoistureAt(x, y, z, amount)
    end
end

return Irrigation
