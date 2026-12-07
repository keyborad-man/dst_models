local easing = require("easing")
local WeatherCollector = require("smart_firesuppressor/weather_collector")
local Irrigation = require("smart_firesuppressor/irrigation")

local SmartController = {}

local WARNING_COLOURS = {
    green = { 163 / 255, 255 / 255, 186 / 255 },
    yellow = { 255 / 255, 228 / 255, 81 / 255 },
    red = { 255 / 255, 146 / 255, 146 / 255 },
}

local DETECTOR_NOTAGS = {
    "FX", "NOCLICK", "DECOR", "INLIMBO", "burnt",
    "player", "monster", "shadow_fire", "gestaltflame",
}

local DETECTOR_NOTAGS_IGNORE_CAMPFIRE = {
    "FX", "NOCLICK", "DECOR", "INLIMBO", "burnt",
    "player", "monster", "shadow_fire", "gestaltflame", "campfire",
}

local NONEMERGENCY_TAGS = { "witherable", "fire", "smolder" }
local NONEMERGENCY_FIREONLY_TAGS = { "fire", "smolder" }
local TURN_ON_DELAY = 13 * FRAMES
local UpdateHoverName

local function IsChineseHost()
    if LOC ~= nil and LOC.GetLocaleCode ~= nil then
        local code = LOC.GetLocaleCode()
        if code == "zh" or code == "zhr" or code == "zht" then
            return true
        end
    end
    if LanguageTranslator ~= nil and LanguageTranslator.defaultlang ~= nil then
        local lang = LanguageTranslator.defaultlang
        if lang == "zh" or lang == "zhr" or lang == "zht" then
            return true
        end
    end
    return false
end

local function SetLight(inst, anim)
    anim = anim or "off"
    if inst._warninglevel ~= anim then
        inst._warninglevel = anim
        local colour = WARNING_COLOURS[anim]
        if colour ~= nil then
            inst.Light:SetColour(unpack(colour))
            inst.Light:Enable(true)
            if inst._glow ~= nil and inst._glow:IsValid() then
                inst._glow.AnimState:PlayAnimation(anim, true)
                inst._glow._ison:set(true)
            end
        else
            inst.Light:Enable(false)
            if inst._glow ~= nil and inst._glow:IsValid() then
                inst._glow._ison:set(false)
            end
        end
    end
end

local function CancelCooldown(state)
    if state.cooldown_task ~= nil then
        state.cooldown_task:Cancel()
        state.cooldown_task = nil
    end
end

local function EnterStandby(inst, instant)
    local state = inst._smart_fs
    if state == nil or not inst.on then
        return
    end

    CancelCooldown(state)
    state.mode = "standby"

    if inst.components.fueled ~= nil then
        inst.components.fueled.rate_modifiers:SetModifier(inst, state.cfg.standby_fuel_rate, "smart_standby")
    end

    SetLight(inst, "green")
    if UpdateHoverName ~= nil then
        UpdateHoverName(inst)
    end

    if inst.sg ~= nil then
        if instant then
            inst.sg:GoToState("smart_standby")
        elseif not inst.sg:HasStateTag("busy") and inst.sg.currentstate ~= nil then
            local cur = inst.sg.currentstate.name
            if cur ~= "turn_on" and cur ~= "place" and cur ~= "smart_standby" then
                inst.sg:GoToState("smart_standby")
            end
        end
    end
end

local function ScheduleStandbyCheck(inst, delay)
    local state = inst._smart_fs
    if state == nil then
        return
    end

    CancelCooldown(state)
    state.cooldown_task = inst:DoTaskInTime(delay, function(target)
        local s = target._smart_fs
        if s == nil then
            return
        end
        s.cooldown_task = nil

        if not target.on or s.mode ~= "active" then
            return
        end

        if target.sg ~= nil and (target.sg:HasStateTag("busy") or target.sg:HasStateTag("shooting")) then
            ScheduleStandbyCheck(target, 1.0)
            return
        end

        EnterStandby(target, false)
    end)
end

local function EnterActive(inst, kind)
    local state = inst._smart_fs
    if state == nil or not inst.on then
        return
    end

    state.mode = "active"
    state.active_kind = kind

    if inst.components.fueled ~= nil then
        inst.components.fueled.rate_modifiers:RemoveModifier(inst, "smart_standby")
    end

    SetLight(inst, "yellow")
    if UpdateHoverName ~= nil then
        UpdateHoverName(inst)
    end
    ScheduleStandbyCheck(inst, state.cfg.standby_cooldown)
end

local function SpreadProtectionAtPoint(inst, firePos)
    if inst.components.wateryprotection ~= nil then
        inst.components.wateryprotection:SpreadProtectionAtPoint(firePos:Get())
    end
end

local function OnFindFire(inst, firePos)
    if not inst.on then
        return
    end

    EnterActive(inst, "fire")

    if inst:IsAsleep() then
        inst:DoTaskInTime(1 + math.random(), SpreadProtectionAtPoint, firePos)
    else
        inst:PushEvent("putoutfire", { firePos = firePos })
    end
end

local function OnFindDryFarm(inst, pos, amount)
    if not inst.on then
        return
    end

    EnterActive(inst, "irrigate")

    if inst:IsAsleep() then
        Irrigation.AddMoistureAt(pos.x, 0, pos.z, amount)
    else
        -- 标记随 putoutfire → spin_up → shoot 传递到 LaunchProjectile，用于区分灌溉弹
        pos.smart_irrigate_amount = amount
        inst:PushEvent("putoutfire", { firePos = pos })
    end
end

local function CheckTargetScore(target)
    if not target:IsValid() then
        return 0
    elseif target.components.burnable ~= nil then
        if target.components.burnable:IsBurning() then
            return 10, true
        elseif target.components.burnable:IsSmoldering() then
            return 9
        end
    end
    if target.components.witherable == nil or target.components.witherable:IsProtected() then
        return 0
    elseif target.components.witherable:CanWither() then
        return 8
    elseif target.components.witherable:CanRejuvenate() then
        return 7
    end
    return 0
end

local function PatchFireDetector(inst, cfg)
    local detector = inst.components.firedetector
    if detector == nil then
        return
    end

    detector:SetOnFindFireFn(OnFindFire)

    if cfg.ignore_campfires and inst.components.wateryprotection ~= nil then
        inst.components.wateryprotection:AddIgnoreTag("campfire")
    end

    -- 忽略营火与自动灌溉都需要接管目标搜索；两者都关闭时沿用原版检测
    if not cfg.ignore_campfires and cfg.irrigate_amount <= 0 then
        return
    end

    local notags = cfg.ignore_campfires and DETECTOR_NOTAGS_IGNORE_CAMPFIRE or DETECTOR_NOTAGS

    local function OnDetectedItemTimeOut(_, self, target)
        self.detectedItems[target] = nil
    end

    local function RegisterDetectedItem(target_inst, self, target)
        self.detectedItems[target] = target_inst:DoTaskInTime(2, OnDetectedItemTimeOut, self, target)
    end

    local function LookForTargets(target_inst, self, force)
        -- 休眠时状态图不推进、可能停在 busy；休眠期间灭火与灌溉都直接生效，不受其限制
        if not force and not target_inst:IsAsleep() and target_inst.sg ~= nil and target_inst.sg:HasStateTag("busy") then
            return
        end

        local x, y, z = target_inst.Transform:GetWorldPosition()
        local anytags = self.fireOnly and NONEMERGENCY_FIREONLY_TAGS or NONEMERGENCY_TAGS
        local ents = TheSim:FindEntities(x, y, z, self.range, nil, notags, anytags)

        local best_target = nil
        local best_score = 0
        for _, v in ipairs(ents) do
            if not self.detectedItems[v] and not (cfg.ignore_campfires and cfg.campfire_prefabs[v.prefab]) then
                local score, is_burning = CheckTargetScore(v)
                if is_burning then
                    best_target = v
                    best_score = score
                    break
                elseif score > best_score then
                    best_score = score
                    best_target = v
                end
            end
        end

        -- 优先级：着火(10)/冒烟(9) > 农田灌溉 > 防枯萎(8)/枯萎复苏(7)
        -- 夏季范围内的草丛几乎不停地需要防枯萎，灌溉若排在其后会一直轮不到
        if best_score < 9 and cfg.irrigate_amount > 0 then
            local pos = Irrigation.NextShot(target_inst, self.range, cfg.irrigate_amount)
            if pos ~= nil then
                OnFindDryFarm(target_inst, pos, cfg.irrigate_amount)
                return
            end
        end

        if best_target ~= nil then
            RegisterDetectedItem(target_inst, self, best_target)
            if self.onfindfire ~= nil then
                self.onfindfire(target_inst, best_target:GetPosition())
            end
        end
    end

    detector.Activate = function(self, randomizedStartTime)
        if self.detectTask ~= nil then
            self.detectTask:Cancel()
            self.detectTask = nil
        end
        self.emergencyBurnt = nil
        self.emergency = false
        self:Deactivate()
        local delay = randomizedStartTime and (TURN_ON_DELAY + math.random() * self.detectPeriod) or TURN_ON_DELAY
        self.detectTask = self.inst:DoPeriodicTask(self.detectPeriod, LookForTargets, delay, self)
    end

    detector.DetectFire = function(self)
        if self.detectTask ~= nil and not self.emergency and self.emergencyBurnt == nil then
            LookForTargets(self.inst, self, true)
        end
    end
end

local function UpdateFillableTag(inst)
    local fueled = inst.components.fueled
    if fueled == nil or inst.components.fillable == nil then
        return
    end
    local needs_fuel = (fueled:GetPercent() < 0.999) and not inst:HasTag("burnt")
    inst:AddOrRemoveTag("fillable", needs_fuel)
end

local function SetupIceRefueling(inst, cfg)
    if cfg.ice_fuel_percent <= 0 then
        return
    end

    if inst.components.fillable == nil then
        inst:AddComponent("fillable")
    end

    inst.components.fillable.Fill = function(self, from_object)
        if from_object == nil or from_object.prefab ~= "ice" then
            return false
        end

        local fueled = self.inst.components.fueled
        if fueled == nil or fueled:GetPercent() >= 0.999 then
            UpdateFillableTag(self.inst)
            return false
        end

        if from_object.components.watersource ~= nil then
            from_object.components.watersource:Use()
        elseif from_object.components.stackable ~= nil and from_object.components.stackable:IsStack() then
            from_object.components.stackable:Get():Remove()
        else
            from_object:Remove()
        end

        fueled:DoDelta(fueled.maxfuel * cfg.ice_fuel_percent)
        self.inst.SoundEmitter:PlaySound("dontstarve_DLC001/common/machine_fuel")

        if not self.inst.on and self.inst.components.machine ~= nil then
            self.inst.components.machine:TurnOn()
        end

        UpdateFillableTag(self.inst)
        return true
    end

    inst:ListenForEvent("percentusedchange", UpdateFillableTag)
    UpdateFillableTag(inst)
end

local function BuildStatusLine(inst)
    local state = inst._smart_fs
    local fueled = inst.components.fueled
    if state == nil or fueled == nil then
        return nil
    end

    local is_zh = IsChineseHost()
    local pct = math.floor(fueled:GetPercent() * 100 + 0.5)

    local mode_text
    if fueled:IsEmpty() then
        mode_text = is_zh and "燃料耗尽" or "Out of Fuel"
    elseif not inst.on then
        mode_text = state.manual_off
            and (is_zh and "已手动关闭" or "Manually Off")
            or (is_zh and "待机恢复中" or "Auto-Resuming")
    elseif state.mode == "active" and state.active_kind == "irrigate" then
        mode_text = is_zh and "灌溉工作中" or "Irrigating"
    elseif state.mode == "active" then
        mode_text = is_zh and "灭火工作中" or "Extinguishing"
    else
        mode_text = is_zh and "智能待机中" or "Smart Standby"
    end

    local collect_text = ""
    if state.is_collecting then
        if state.precip_kind == "snow" then
            collect_text = is_zh and " · 降雪蓄能中" or " · Collecting Snow"
        else
            collect_text = is_zh and " · 雨水蓄能中" or " · Collecting Rain"
        end
    end

    if is_zh then
        return string.format("[%s%s · 燃料 %d%%]", mode_text, collect_text, pct)
    else
        return string.format("[%s%s · Fuel %d%%]", mode_text, collect_text, pct)
    end
end

UpdateHoverName = function(inst)
    local state = inst._smart_fs
    if state == nil or not state.cfg.inspect_status then
        return
    end
    if inst.components.named == nil then
        return
    end

    local base_name = (STRINGS ~= nil and STRINGS.NAMES ~= nil and STRINGS.NAMES.FIRESUPPRESSOR) or "Ice Flingomatic"
    if inst:HasTag("burnt") then
        if state.last_hover_name ~= base_name then
            state.last_hover_name = base_name
            inst.components.named:SetName(base_name)
        end
        return
    end

    local status_line = BuildStatusLine(inst)
    local full_name = status_line ~= nil and (base_name .. "\n" .. status_line) or base_name
    if state.last_hover_name ~= full_name then
        state.last_hover_name = full_name
        inst.components.named:SetName(full_name)
    end
end

local function SetupInspectStatus(inst, cfg)
    if not cfg.inspect_status then
        return
    end

    -- 悬停名称提示（纯服务端通过原生 replicated named 组件同步到所有客机）
    if inst.components.named == nil then
        inst:AddComponent("named")
    end
    inst.components.named.OnSave = function()
        return nil
    end
    inst._smart_fs_refresh_ui = UpdateHoverName
    inst:ListenForEvent("percentusedchange", UpdateHoverName)
    UpdateHoverName(inst)

    -- 点击「检查」时的台词提示
    if inst.components.inspectable ~= nil then
        local inspectable = inst.components.inspectable
        local old_getdescription = inspectable.GetDescription
        inspectable.GetDescription = function(self, viewer)
            local desc, filter_context, author = old_getdescription(self, viewer)
            if desc ~= nil and not self.inst:HasTag("burnt") and viewer ~= nil and not viewer:HasTag("mime") then
                local status_line = BuildStatusLine(self.inst)
                if status_line ~= nil then
                    desc = desc .. "\n" .. status_line
                end
            end
            return desc, filter_context, author
        end
    end
end

function SmartController.PatchStateGraph(sg)
    if sg == nil or sg.states == nil then
        return
    end

    if sg.states.smart_standby == nil then
        sg.states.smart_standby = State{
            name = "smart_standby",
            tags = { "idle", "light" },

            onenter = function(inst)
                if inst.sg.mem.soundtask ~= nil then
                    inst.sg.mem.soundtask:Cancel()
                    inst.sg.mem.soundtask = nil
                end
                inst.SoundEmitter:KillSound("firesuppressor_idle")
                inst.AnimState:PlayAnimation("idle_light_loop", true)
            end,
        }
    end

    local function RedirectIdleOnToStandby(state_def)
        if state_def == nil or state_def.events == nil or state_def.events.animover == nil then
            return
        end
        local old_fn = state_def.events.animover.fn
        state_def.events.animover.fn = function(inst, data)
            local s = inst._smart_fs
            if s ~= nil and inst.on and s.mode == "standby" then
                inst.sg:GoToState("smart_standby")
                return
            end
            if old_fn ~= nil then
                old_fn(inst, data)
            end
        end
    end

    RedirectIdleOnToStandby(sg.states.turn_on)
    RedirectIdleOnToStandby(sg.states.turn_on_light)
    RedirectIdleOnToStandby(sg.states.place)
    RedirectIdleOnToStandby(sg.states.spin_down)
    RedirectIdleOnToStandby(sg.states.hit)
end

local function LaunchScaledProjectile(inst, targetpos)
    local x, y, z = inst.Transform:GetWorldPosition()

    local projectile = SpawnPrefab("snowball")
    projectile.Transform:SetPosition(x, y, z)

    local dx = targetpos.x - x
    local dz = targetpos.z - z
    local rangesq = dx * dx + dz * dz
    local vanilla_max = TUNING.FIRE_DETECTOR_RANGE or 15
    local vanilla_speed = easing.linear(math.min(rangesq, vanilla_max * vanilla_max), 15, 3, vanilla_max * vanilla_max)
    local dist = math.sqrt(rangesq)
    -- 15 格内沿用原版抛射速度，超过 15 格平滑提速使远距离约 0.95 秒内落地
    local speed = math.min(50, math.max(vanilla_speed, dist / 0.95))

    if targetpos.smart_irrigate_amount ~= nil then
        Irrigation.SetupProjectile(projectile, targetpos.smart_irrigate_amount)
    end

    projectile.components.complexprojectile:SetHorizontalSpeed(speed)
    projectile.components.complexprojectile:SetGravity(-25)
    projectile.components.complexprojectile:Launch(targetpos, inst, inst)
end

function SmartController.AttachClientVisuals(inst, cfg)
    if cfg.range_mult == 1.0 then
        return
    end
    if inst.components.deployhelper == nil then
        return
    end

    -- DST 中 ANIM_ORIENTATION.OnGround 的 Transform:SetScale 对渲染半径呈平方关系 (s^2)，因此需乘 sqrt(range_mult)
    local target_scale = cfg.placer_scale * math.sqrt(cfg.range_mult)
    local old_onenablehelper = inst.components.deployhelper.onenablehelper
    inst.components.deployhelper.onenablehelper = function(target, enabled, ...)
        if old_onenablehelper ~= nil then
            old_onenablehelper(target, enabled, ...)
        end
        if enabled and target.helper ~= nil and target.helper:IsValid() then
            target.helper.Transform:SetScale(target_scale, target_scale, target_scale)
        end
    end
end

function SmartController.PatchPlacer(inst, cfg)
    if cfg.range_mult == 1.0 then
        return
    end

    -- 外层蓝圈为 OnGround 呈平方缩放，子实体雪球机模型为普通朝向呈线性缩放，取 1 / target_scale 抵消
    local target_scale = cfg.placer_scale * math.sqrt(cfg.range_mult)
    inst.Transform:SetScale(target_scale, target_scale, target_scale)

    if inst.components.placer ~= nil and inst.components.placer.linked ~= nil then
        local inv_scale = 1 / target_scale
        for _, ent in ipairs(inst.components.placer.linked) do
            if ent ~= nil and ent:IsValid() then
                ent.Transform:SetScale(inv_scale, inv_scale, inv_scale)
            end
        end
    end
end

function SmartController.Attach(inst, cfg)
    if not TheWorld.ismastersim then
        return
    end

    if cfg.range_mult ~= 1.0 then
        if inst.components.firedetector ~= nil then
            inst.components.firedetector.range = (TUNING.FIRE_DETECTOR_RANGE or 15) * cfg.range_mult
        end
    end
    -- 15 格内 LaunchScaledProjectile 与原版抛射速度完全一致，灌溉需借此给雪球打标记
    if cfg.range_mult > 1.0 or cfg.irrigate_amount > 0 then
        inst.LaunchProjectile = LaunchScaledProjectile
    end

    local state = {
        cfg = cfg,
        mode = "off",
        active_kind = nil,
        irrigate_job = nil,
        manual_off = false,
        fuel_empty_turning_off = false,
        cooldown_task = nil,
        collect_task = nil,
        is_collecting = false,
        precip_kind = nil,
        last_hover_name = nil,
    }
    inst._smart_fs = state

    -- 手动关闭即彻底停机（不进入原版紧急模式），移除该标签使右键显示为「关闭 / 开启」
    inst:RemoveTag("hasemergencymode")

    local function TurnOn(target, instant)
        local s = target._smart_fs
        s.manual_off = false
        target.on = true

        if target.components.firedetector ~= nil then
            target.components.firedetector:Activate(POPULATING)
        end

        if target.components.fueled ~= nil then
            target.components.fueled:StartConsuming()
            target.components.fueled.rate_modifiers:SetModifier(target, cfg.standby_fuel_rate, "smart_standby")
        end

        CancelCooldown(s)
        s.mode = "standby"
        SetLight(target, "green")
        UpdateHoverName(target)

        if target.sg ~= nil then
            if instant or POPULATING then
                target.sg:GoToState("smart_standby")
            elseif target.sg.currentstate == nil or target.sg.currentstate.name ~= "place" then
                target.sg:GoToState("turn_on", false)
            end
        end
    end

    local function TurnOff(target, instant)
        local s = target._smart_fs
        if s.fuel_empty_turning_off then
            s.fuel_empty_turning_off = false
            s.manual_off = false
        else
            s.manual_off = true
        end

        CancelCooldown(s)
        s.mode = "off"
        s.irrigate_job = nil
        target.on = false

        if target.components.firedetector ~= nil then
            local det = target.components.firedetector
            if det.detectTask ~= nil then
                det.detectTask:Cancel()
                det.detectTask = nil
            end
            det.emergencyBurnt = nil
            det:Deactivate()
        end

        if target.components.fueled ~= nil then
            target.components.fueled.rate_modifiers:RemoveModifier(target, "smart_standby")
            target.components.fueled:StopConsuming()
        end

        SetLight(target, "off")
        UpdateHoverName(target)

        if target.sg ~= nil then
            target.sg:GoToState((instant or POPULATING) and "idle_off" or "turn_off")
        end
    end

    local function OnFuelEmpty(target)
        local s = target._smart_fs
        if s ~= nil then
            s.fuel_empty_turning_off = true
        end
        if target.components.machine ~= nil then
            target.components.machine:TurnOff()
        end
    end

    if inst.components.machine ~= nil then
        inst.components.machine.turnonfn = TurnOn
        inst.components.machine.turnofffn = TurnOff
    end

    if inst.components.fueled ~= nil then
        inst.components.fueled:SetDepletedFn(OnFuelEmpty)
    end

    PatchFireDetector(inst, cfg)
    SetupIceRefueling(inst, cfg)
    SetupInspectStatus(inst, cfg)
    WeatherCollector.Attach(inst, cfg)

    -- 刚创建时原版 fn() 末尾已执行过 TurnOn()，这里将其平滑同步到智能待机状态
    if inst.on then
        TurnOn(inst, true)
    end

    local old_onsave = inst.OnSave
    inst.OnSave = function(target, data)
        if old_onsave ~= nil then
            old_onsave(target, data)
        end
        if target._smart_fs ~= nil then
            data.smart_fs_manual_off = target._smart_fs.manual_off
        end
    end

    local old_onload = inst.OnLoad
    inst.OnLoad = function(target, data)
        if old_onload ~= nil then
            old_onload(target, data)
        end
        local s = target._smart_fs
        if s == nil then
            return
        end

        if data ~= nil and data.smart_fs_manual_off ~= nil then
            s.manual_off = data.smart_fs_manual_off
        else
            -- 老存档兼容：若读档时处于关机且仍有燃料，视为玩家原本手动关闭
            local fueled = target.components.fueled
            s.manual_off = (not target.on) and (fueled ~= nil and not fueled:IsEmpty())
        end

        if target.on then
            EnterStandby(target, true)
        else
            CancelCooldown(s)
            s.mode = "off"
            if target.components.firedetector ~= nil then
                local det = target.components.firedetector
                if det.detectTask ~= nil then
                    det.detectTask:Cancel()
                    det.detectTask = nil
                end
                det.emergencyBurnt = nil
                det:Deactivate()
            end
            SetLight(target, "off")
            if target.sg ~= nil then
                target.sg:GoToState("idle_off")
            end
        end

        UpdateFillableTag(target)
        UpdateHoverName(target)
    end

    inst:ListenForEvent("onremove", function(target)
        local s = target._smart_fs
        if s ~= nil then
            CancelCooldown(s)
            if s.collect_task ~= nil then
                s.collect_task:Cancel()
                s.collect_task = nil
            end
        end
    end)
end

return SmartController
