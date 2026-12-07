local GLOBAL = GLOBAL
local require = GLOBAL.require
local xpcall = GLOBAL.xpcall
local traceback = GLOBAL.debug.traceback
local error = GLOBAL.error
local math = GLOBAL.math
local string = GLOBAL.string
local ipairs = GLOBAL.ipairs
local GetTime = GLOBAL.GetTime
local IsPaused = GLOBAL.IsPaused
local BufferedAction = GLOBAL.BufferedAction
local ACTIONS = GLOBAL.ACTIONS
local EQUIPSLOTS = GLOBAL.EQUIPSLOTS
local FRAMES = GLOBAL.FRAMES or (1 / 30)
local DEGREES = GLOBAL.DEGREES or (math.pi / 180)

local CONTROL_MOVE_LEFT = GLOBAL.CONTROL_MOVE_LEFT
local CONTROL_MOVE_RIGHT = GLOBAL.CONTROL_MOVE_RIGHT
local CONTROL_MOVE_UP = GLOBAL.CONTROL_MOVE_UP
local CONTROL_MOVE_DOWN = GLOBAL.CONTROL_MOVE_DOWN
local CONTROL_FORCE_ATTACK = GLOBAL.CONTROL_FORCE_ATTACK
local CONTROL_ATTACK = GLOBAL.CONTROL_ATTACK

local AttackFrames = require("auto_attack_cancel/attack_frames")
local BagStats = require("auto_attack_cancel/bag_stats")
local ConfigScreen = require("auto_attack_cancel/config_screen")

local function DetectChineseLocale()
    local code = nil
    if GLOBAL.LOC ~= nil and GLOBAL.LOC.GetLocaleCode ~= nil then
        code = GLOBAL.LOC.GetLocaleCode()
    elseif GLOBAL.LanguageTranslator ~= nil then
        code = GLOBAL.LanguageTranslator.defaultlang
    end
    return code == "zh" or code == "zhr" or code == "zht"
end

local is_zh = DetectChineseLocale()

-- Mod configuration (all mutable in-game via the settings panel)
local TRIGGER_KEY = GetModConfigData("trigger_key") or 120 -- KEY_X
local CONFIG_KEY = GetModConfigData("config_key") or 111 -- KEY_O
local CANCEL_DIR = GetModConfigData("cancel_dir") or "left"
local PREVENT_DRIFT = GetModConfigData("prevent_drift")
if PREVENT_DRIFT == nil then
    PREVENT_DRIFT = true
end

local runtime_delay_ms = AttackFrames.ClampDelayMs(GetModConfigData("cancel_delay_ms") or 30)

-- State constants
local STATE_IDLE = 0
local STATE_APPROACH = 1
local STATE_WAIT_HIT = 2
local STATE_CANCEL_MOVE = 3

-- Pulse & throttle timings (seconds)
local ATTACK_RESEND_INTERVAL = 0.08
local CANCEL_MIN_LOCAL = 0.02       -- 1 tick (0.033s) on host / prediction ON: crisp minimal micro-step
local CANCEL_MIN_REMOTE = 0.02      -- 1 tick for movement prediction OFF: the server runs each client tick's RPCs
                                    -- in its own tick (RPC_Timeline), so it always walks before it sees the stop
local CANCEL_MAX_DURATION = 0.14    -- hard upper bound so we never drift far or get stuck
local COOLDOWN_EPSILON = 0.005      -- float tolerance when comparing tick-aligned times
local RANGE_GUARD_MARGIN = 0.5      -- keep >= one cancel step (1 tick ~0.2-0.35) inside attack range
local ANCHOR_RESET_DIST_SQ = 1.5 * 1.5 -- reset anchor when chasing a moving target

local PUNCHINGBAG_PREFABS = {
    punchingbag = true,
    punchingbag_lunar = true,
    punchingbag_shadow = true,
}

local local_spawned_bag = nil
local bag_stats = BagStats.CreateTracker(is_zh)
bag_stats:SetDelayMs(runtime_delay_ms)

-- Timestamp of the last swing active under Auto Attack Cancel (used to attribute ranged projectile hits)
local last_aac_active_time = -100
local AAC_HIT_ATTRIBUTION_WINDOW = 0.65

local function SayLocal(msg)
    local player = GLOBAL.ThePlayer
    if player ~= nil and player.components ~= nil and player.components.talker ~= nil then
        player.components.talker:Say(msg, 2.0, true, true, true)
    end
end

local function IsInGameplay()
    local player = GLOBAL.ThePlayer
    local frontend = GLOBAL.TheFrontEnd
    if player == nil or frontend == nil or IsPaused() then
        return false
    end
    local screen = frontend:GetActiveScreen()
    if screen == nil or screen.name ~= "HUD" then
        return false
    end
    local hud = player.HUD
    if hud ~= nil then
        if (hud.IsChatInputScreenOpen and hud:IsChatInputScreenOpen())
            or (hud.IsConsoleScreenOpen and hud:IsConsoleScreenOpen())
            or (hud.HasInputFocus and hud:HasInputFocus()) then
            return false
        end
    end
    return true
end

local function CanPlayerAutoAttack(pc)
    local inst = pc.inst
    local input = GLOBAL.TheInput
    if inst == nil or inst ~= GLOBAL.ThePlayer or input == nil then
        return false
    end
    if pc.handler == nil or not pc:IsEnabled() then
        return false
    end
    if not IsInGameplay() then
        return false
    end
    if not input:IsKeyDown(TRIGGER_KEY) then
        return false
    end
    if inst:HasAnyTag("playerghost", "weregoose", "dead", "steeringboat", "rotatingboat") then
        return false
    end
    if inst.components.boatcannonuser ~= nil and inst.components.boatcannonuser:GetCannon() ~= nil then
        return false
    end
    local inventory = inst.replica and inst.replica.inventory
    if inventory ~= nil and (inventory:IsHeavyLifting() or inventory:IsFloaterHeld()) then
        return false
    end
    return true
end

local function IsInAttackAction(inst)
    -- Host / Lag Compensation ON: trust only the local SG (same as vanilla GetAttackTarget).
    -- On predicting clients the entity "attack" tag mirrors the server SG and lags ~1 RTT behind.
    if inst.sg ~= nil then
        return inst.sg:HasStateTag("attack")
    end
    if inst:HasTag("attack") then
        return true
    end
    -- Fallback for non-predicted clients before the server tag replicates
    if inst.AnimState ~= nil and not inst.AnimState:AnimDone() then
        local anim = AttackFrames.GetCurrentAttackAnim(inst.AnimState)
        if anim ~= nil then
            return true
        end
    end
    return false
end

--- Lag Compensation OFF: after a cancel, the server tag / animation keep showing the cancelled swing
--- for ~1 RTT. Only report a swing once it is really a new one (gap seen or animation restarted).
local function IsInNewAttack(inst, aac)
    local in_attack = IsInAttackAction(inst)
    if not aac.stale_swing then
        return in_attack
    end
    if not in_attack then
        aac.stale_swing = false
        return false
    end
    local anim = AttackFrames.GetCurrentAttackAnim(inst.AnimState)
    local anim_time = inst.AnimState ~= nil and inst.AnimState:GetCurrentAnimationTime() or 0
    if AttackFrames.IsNewSwingAnim(aac.stale_anim, aac.stale_anim_time, anim, anim_time) then
        aac.stale_swing = false
        return true
    end
    if anim ~= nil then
        aac.stale_anim = anim
        aac.stale_anim_time = anim_time
    end
    return false
end

-- Determine hit frame from AnimState + elapsed time (used when no reliable SG tag is available)
local function IsHitFrameReachedByAnim(inst, aac, now, anim_name, delay_sec)
    local animstate = inst.AnimState
    local anim_time = animstate ~= nil and animstate:GetCurrentAnimationTime() or 0
    local anim_length = animstate ~= nil and animstate:GetCurrentAnimationLength() or 0
    local equip = inst.replica and inst.replica.inventory and inst.replica.inventory:GetEquippedItem(EQUIPSLOTS.HANDS)
    local proj_delay = (equip ~= nil and equip.projectiledelay) or 0

    return AttackFrames.IsHitFrameReachedByAnim({
        anim_name = anim_name,
        anim_time = anim_time,
        anim_length = anim_length,
        attack_elapsed = now - (aac.attack_start_time or now),
        is_beaver = inst:HasTag("beaver"),
        projectile_delay = proj_delay,
        cancel_delay_sec = delay_sec,
    })
end

local function IsAttackHitComplete(pc, aac, now)
    local inst = pc.inst
    local delay_sec = runtime_delay_ms / 1000
    local animstate = inst.AnimState
    local anim_name = AttackFrames.GetCurrentAttackAnim(animstate)

    -- Never interrupt charge-up / windup animations (e.g., Walter's slingshot draw)
    if anim_name ~= nil and AttackFrames.BLOCK_CANCEL_ANIMS[anim_name] then
        return false
    end

    if inst.sg ~= nil then
        if inst.sg:HasStateTag("nointerrupt") then
            return false
        end

        local cur_state = inst.sg.currentstate
        local state_name = cur_state ~= nil and cur_state.name or nil

        -- Slingshot uses server_states and disables local movement prediction while firing;
        -- rely strictly on the "slingshot" firing animation reaching frame 4.
        if state_name == "slingshot_shoot" or anim_name == "slingshot" then
            if anim_name ~= "slingshot" then
                return false
            end
            local anim_time = animstate ~= nil and animstate:GetCurrentAnimationTime() or 0
            return anim_time >= math.max(0, 4 * FRAMES + delay_sec)
        end

        -- For predicted / host attacks: wait until abouttoattack is cleared so we never
        -- trigger SGwilson's onexit CancelAttack().
        if inst.sg:HasStateTag("abouttoattack") then
            aac.saw_abouttoattack = true
            aac.hit_reached_time = nil
            return false
        end

        -- Custom (modded) attack states that never set "abouttoattack": fall back to animation timing
        -- instead of cancelling right away.
        if not aac.saw_abouttoattack then
            return IsHitFrameReachedByAnim(inst, aac, now, anim_name, delay_sec)
        end

        if aac.hit_reached_time == nil then
            aac.hit_reached_time = now
        end

        local extra_wait = math.max(0, delay_sec)
        return (now - aac.hit_reached_time) >= extra_wait
    end

    -- Non-predicted client (Lag Compensation OFF): determine hit frame from AnimState + elapsed time
    return IsHitFrameReachedByAnim(inst, aac, now, anim_name, delay_sec)
end

local function FindNearbyPunchingBag(pc)
    local inst = pc.inst
    local sim = GLOBAL.TheSim
    local combat = inst.replica and inst.replica.combat
    if sim == nil or combat == nil then
        return nil
    end

    local x, y, z = inst.Transform:GetWorldPosition()
    local range = combat:GetAttackRangeWithWeapon() + 6
    local ents = sim:FindEntities(x, y, z, range, { "_combat" }, { "INLIMBO", "burnt" })
    local nearest = nil
    local nearest_dsq = math.huge
    for _, ent in ipairs(ents) do
        if ent ~= inst and ent:IsValid() and PUNCHINGBAG_PREFABS[ent.prefab] then
            local dsq = inst:GetDistanceSqToInst(ent)
            if dsq < nearest_dsq then
                nearest_dsq = dsq
                nearest = ent
            end
        end
    end
    return nearest
end

--- Returns (target, effective_force_attack)
local function FindAutoAttackTarget(pc, force_attack, aac)
    local saved_rc = nil
    if not pc.ismastersim and pc.locomotor == nil and pc.remote_controls ~= nil then
        saved_rc = pc.remote_controls[CONTROL_ATTACK]
        if (saved_rc or 0) > 0 then
            pc.remote_controls[CONTROL_ATTACK] = nil
        else
            saved_rc = nil
        end
    end

    local target = nil
    local effective_force = force_attack

    -- Lag Compensation OFF: after a cancel the replicated server "attack" tag lingers ~1 RTT and vanilla
    -- GetAttackTarget refuses to target while it is set. Its isretarget branch runs before that check,
    -- so keep the previous target (the server re-validates range when it receives the attack).
    if aac ~= nil and aac.stale_swing and aac.target ~= nil and aac.target:IsValid() then
        effective_force = force_attack or aac.target_force
        target = pc:GetAttackTarget(effective_force, aac.target, true)
    end

    if target == nil then
        effective_force = force_attack
        target = pc:GetAttackTarget(force_attack, nil, false)
    end

    -- Convenience for training: if no hostile target is found, allow hitting nearby Punching Bags
    -- without needing to hold Ctrl.
    if target == nil and not force_attack then
        local bag = FindNearbyPunchingBag(pc)
        if bag ~= nil then
            target = pc:GetAttackTarget(true, bag, false)
            if target ~= nil then
                effective_force = true
            end
        end
    end

    if saved_rc ~= nil then
        pc.remote_controls[CONTROL_ATTACK] = saved_rc
    end
    return target, effective_force
end

local function IssueAttack(pc, target, force_attack)
    local inst = pc.inst
    if pc.ismastersim then
        if pc.locomotor ~= nil then
            pc.locomotor:PushAction(BufferedAction(inst, target, ACTIONS.ATTACK), true)
        end
        return true
    end

    if pc.locomotor == nil then
        -- Lag Compensation OFF: pass isreleased = true so server & client don't lock remote_controls
        if ACTIONS.ATTACK.pre_action_cb ~= nil then
            ACTIONS.ATTACK.pre_action_cb(BufferedAction(inst, target, ACTIONS.ATTACK))
        end
        pc:RemoteAttackButton(target, force_attack, false, true)
        return true
    end

    -- Lag Compensation ON
    if pc:CanLocomote() then
        local buffaction = BufferedAction(inst, target, ACTIONS.ATTACK)
        buffaction.preview_cb = function()
            pc:RemoteAttackButton(target, force_attack, false, true)
        end
        pc.locomotor:PreviewAction(buffaction, true)
        return true
    end
    return false
end

local function ResetAAC(aac)
    aac.state = STATE_IDLE
    aac.attack_start_time = nil
    aac.hit_reached_time = nil
    aac.cancel_start_time = nil
    aac.has_target = false
    aac.pending_attack = false
    aac.anchor_x = nil
    aac.anchor_z = nil
    aac.step_flip = false
    aac.active_cancel_dir = nil
    aac.target = nil
    aac.target_force = false
    aac.stale_swing = false
end

local function EnterWaitHit(aac, now)
    aac.state = STATE_WAIT_HIT
    aac.attack_start_time = now
    aac.hit_reached_time = nil
    aac.saw_abouttoattack = false
    aac.last_swing_time = now
end

--- Range guard: vanilla approach stops right at the attack range edge, so a lateral / backward
--- cancel step would leave range and the next swing would first walk back (costing 1-2 ticks).
--- Returns a unit world vector toward the target when the player is too close to the edge, else nil.
local function GetRangeGuardDirection(inst, target)
    local combat = inst.replica and inst.replica.combat
    if target == nil or combat == nil or not target:IsValid() then
        return nil
    end
    local px, _, pz = inst.Transform:GetWorldPosition()
    local tx, _, tz = target.Transform:GetWorldPosition()
    local dx = tx - px
    local dz = tz - pz
    local dist = math.sqrt(dx * dx + dz * dz)
    -- Same reach as server Combat:CalcAttackRangeSq (attack range + target physics radius)
    local range = combat:GetAttackRangeWithWeapon() + target:GetPhysicsRadius(0)
    -- Predicting clients approach via combat_replica:LocomotorCanAttack, which stops 0.5 short of that reach
    if inst.components.combat == nil and inst.components.locomotor ~= nil then
        range = range - 0.5
    end
    if dist < 0.01 or dist <= range - RANGE_GUARD_MARGIN then
        return nil
    end
    return dx / dist, dz / dist
end

local function ChooseCancelStepDirection(inst, aac)
    local target = (inst.sg ~= nil and inst.sg.statemem.attacktarget) or aac.target
    local gx, gz = GetRangeGuardDirection(inst, target)
    if gx ~= nil then
        aac.cancel_vx = gx
        aac.cancel_vz = gz
        return "target"
    end

    if not PREVENT_DRIFT then
        return CANCEL_DIR
    end

    local px, _, pz = inst.Transform:GetWorldPosition()
    if aac.anchor_x == nil or aac.anchor_z == nil then
        aac.anchor_x = px
        aac.anchor_z = pz
    else
        local dx = px - aac.anchor_x
        local dz = pz - aac.anchor_z
        if (dx * dx + dz * dz) > ANCHOR_RESET_DIST_SQ then
            -- Target moved and player chased it; re-anchor at current combat position
            aac.anchor_x = px
            aac.anchor_z = pz
        end
    end

    local cam = GLOBAL.TheCamera
    local axis_offset = 0
    local base_dir = CANCEL_DIR == "wasd" and "left" or CANCEL_DIR

    if cam ~= nil then
        local dx = px - aac.anchor_x
        local dz = pz - aac.anchor_z
        if base_dir == "up" or base_dir == "down" then
            local down = cam:GetDownVec()
            axis_offset = dx * down.x + dz * down.z
        else
            local right = cam:GetRightVec()
            axis_offset = dx * right.x + dz * right.z
        end
    end

    local chosen = AttackFrames.ResolveCancelDirection(base_dir, true, axis_offset, aac.step_flip)
    aac.step_flip = not aac.step_flip
    return chosen
end

local function UpdatePre(pc)
    local aac = pc._aac
    if aac == nil then
        return
    end

    if not CanPlayerAutoAttack(pc) then
        if aac.state ~= STATE_IDLE then
            ResetAAC(aac)
        end
        return
    end

    local inst = pc.inst
    local now = GetTime()
    local in_attack = IsInNewAttack(inst, aac)
    aac.pending_attack = false

    if aac.state ~= STATE_IDLE or in_attack then
        last_aac_active_time = now
    end

    if aac.state == STATE_CANCEL_MOVE then
        local cancel_elapsed = now - (aac.cancel_start_time or now)
        local cancel_done = false

        if inst.sg ~= nil then
            -- Host or Lag Compensation ON: wait >= 1 tick and until SG exits "attack"
            cancel_done = (cancel_elapsed >= CANCEL_MIN_LOCAL and not inst.sg:HasStateTag("attack"))
                or cancel_elapsed >= CANCEL_MAX_DURATION
        else
            -- Lag Compensation OFF: no need to wait ~1 RTT for the server to confirm; the next attack
            -- sent together with the stop is held by the server locomotor until the cooldown ends.
            cancel_done = cancel_elapsed >= CANCEL_MIN_REMOTE
        end

        if cancel_done then
            if inst.sg == nil then
                aac.stale_swing = true
                aac.stale_anim = AttackFrames.GetCurrentAttackAnim(inst.AnimState)
                aac.stale_anim_time = inst.AnimState ~= nil and inst.AnimState:GetCurrentAnimationTime() or 0
            end
            aac.state = STATE_APPROACH
            aac.cancel_start_time = nil
            aac.attack_start_time = nil
            aac.hit_reached_time = nil
            aac.active_cancel_dir = nil
            aac.last_attack_send_time = 0 -- allow immediate next swing after stop
            aac.pending_attack = true
        end
        return
    end

    if aac.state == STATE_WAIT_HIT then
        if not in_attack then
            -- Attack ended or was interrupted externally; immediately look for next swing
            aac.state = STATE_APPROACH
            aac.attack_start_time = nil
            aac.hit_reached_time = nil
            aac.pending_attack = true
            return
        end

        if IsAttackHitComplete(pc, aac, now) then
            aac.state = STATE_CANCEL_MOVE
            aac.cancel_start_time = now
            aac.active_cancel_dir = ChooseCancelStepDirection(inst, aac)
        end
        return
    end

    -- STATE_IDLE or STATE_APPROACH
    if in_attack then
        if aac.anchor_x == nil then
            local px, _, pz = inst.Transform:GetWorldPosition()
            aac.anchor_x = px
            aac.anchor_z = pz
        end
        EnterWaitHit(aac, now)
        aac.has_target = true
        return
    end

    local force_attack = GLOBAL.TheInput:IsControlPressed(CONTROL_FORCE_ATTACK)
    local target = FindAutoAttackTarget(pc, force_attack, aac)
    if target ~= nil then
        aac.has_target = true
        aac.state = STATE_APPROACH
        aac.pending_attack = true
    elseif aac.stale_swing then
        -- Lag Compensation OFF: the cancelled swing's server tag still blocks targeting; wait for it to clear
        -- (resetting here would drop stale_swing and re-detect the cancelled swing as a new one)
        return
    else
        -- No target in range: stay idle and let the player move freely
        ResetAAC(aac)
    end
end

local function UpdatePost(pc)
    local aac = pc._aac
    if aac == nil or not aac.pending_attack then
        return
    end
    aac.pending_attack = false

    if aac.state ~= STATE_APPROACH or not CanPlayerAutoAttack(pc) then
        return
    end

    local inst = pc.inst
    local now = GetTime()
    if IsInNewAttack(inst, aac) then
        EnterWaitHit(aac, now)
        return
    end

    -- Respect combat cooldown on host / predicted clients to avoid empty bounce into attack state
    local combat = inst.replica and inst.replica.combat
    if inst.sg ~= nil and combat ~= nil and combat:InCooldown() then
        return
    end

    -- Predicted clients: the server re-checks the cooldown on its own clock with zero tolerance,
    -- so keep at least 1 tick (or the anti-miss delay) past the local cooldown to absorb jitter.
    if not pc.ismastersim and inst.sg ~= nil and combat ~= nil and aac.last_swing_time ~= nil then
        local ready_time = aac.last_swing_time + combat:MinAttackPeriod()
            + math.max(FRAMES, runtime_delay_ms / 1000)
        if now + COOLDOWN_EPSILON < ready_time then
            return
        end
    end

    if (now - (aac.last_attack_send_time or 0)) < ATTACK_RESEND_INTERVAL then
        return
    end

    local force_attack = GLOBAL.TheInput:IsControlPressed(CONTROL_FORCE_ATTACK)
    local target, effective_force = FindAutoAttackTarget(pc, force_attack, aac)
    if target == nil then
        if not aac.stale_swing then
            ResetAAC(aac)
        end
        return
    end

    if IssueAttack(pc, target, effective_force) then
        aac.target = target
        aac.target_force = effective_force
        aac.last_attack_send_time = now
        last_aac_active_time = now
        if IsInNewAttack(inst, aac) then
            EnterWaitHit(aac, now)
        end
    end
end

--- Convert a world-space unit direction into virtual move-control values
--- (inverse of playercontroller's GetWorldControllerVector).
local function WorldDirToMoveControls(vx, vz)
    local cam = GLOBAL.TheCamera
    if cam == nil then
        return 1, 0, 0, 0
    end
    local right = cam:GetRightVec()
    local down = cam:GetDownVec()
    local xdir = vx * right.x + vz * right.z
    local ydir = -(vx * down.x + vz * down.z)
    return math.max(0, -xdir), math.max(0, xdir), math.max(0, ydir), math.max(0, -ydir)
end

local function RunDirectWalkingWithOverride(pc, old_fn, dt, mode)
    local input = GLOBAL.TheInput
    if input == nil then
        old_fn(pc, dt)
        return
    end

    local orig_get = input.GetAnalogControlValue
    -- Usually nil (class method); restoring it keeps later class-level hooks from other mods working
    local orig_field = GLOBAL.rawget(input, "GetAnalogControlValue")
    local vl, vr, vu, vd = 0, 0, 0, 0

    if mode == "cancel" then
        local aac = pc._aac
        local rl = orig_get(input, CONTROL_MOVE_LEFT)
        local rr = orig_get(input, CONTROL_MOVE_RIGHT)
        local ru = orig_get(input, CONTROL_MOVE_UP)
        local rd = orig_get(input, CONTROL_MOVE_DOWN)
        local toward_target = aac ~= nil and aac.active_cancel_dir == "target"
        if CANCEL_DIR == "wasd" then
            local has_wasd = (rl or 0) > 0 or (rr or 0) > 0 or (ru or 0) > 0 or (rd or 0) > 0
            if has_wasd and aac ~= nil then
                local px, _, pz = pc.inst.Transform:GetWorldPosition()
                aac.anchor_x = px
                aac.anchor_z = pz
            end
            if toward_target and not has_wasd then
                -- Held WASD always wins; the range guard only replaces the automatic fallback step
                vl, vr, vu, vd = WorldDirToMoveControls(aac.cancel_vx, aac.cancel_vz)
            else
                vl, vr, vu, vd = AttackFrames.GetCancelMoveControls("wasd", rl, rr, ru, rd, aac and aac.active_cancel_dir or "left")
            end
        elseif toward_target then
            vl, vr, vu, vd = WorldDirToMoveControls(aac.cancel_vx, aac.cancel_vz)
        else
            local step_dir = (aac ~= nil and aac.active_cancel_dir) or CANCEL_DIR
            vl, vr, vu, vd = AttackFrames.GetCancelMoveControls(step_dir, rl, rr, ru, rd)
        end
    end
    -- mode == "block" leaves vl, vr, vu, vd = 0, 0, 0, 0

    input.GetAnalogControlValue = function(input_self, control)
        if control == CONTROL_MOVE_LEFT then
            return vl
        elseif control == CONTROL_MOVE_RIGHT then
            return vr
        elseif control == CONTROL_MOVE_UP then
            return vu
        elseif control == CONTROL_MOVE_DOWN then
            return vd
        end
        return orig_get(input_self, control)
    end

    local ok, err = xpcall(function() old_fn(pc, dt) end, traceback)
    input.GetAnalogControlValue = orig_field
    if not ok then
        error(err, 0) -- err already carries the original traceback
    end
end

AddComponentPostInit("playercontroller", function(self)
    self._aac = {
        state = STATE_IDLE,
        attack_start_time = nil,
        hit_reached_time = nil,
        cancel_start_time = nil,
        last_attack_send_time = 0,
        has_target = false,
        pending_attack = false,
        anchor_x = nil,
        anchor_z = nil,
        step_flip = false,
        active_cancel_dir = nil,
        saw_abouttoattack = false,
        last_swing_time = nil,
        target = nil,
        target_force = false,
        cancel_vx = 0,
        cancel_vz = 0,
        stale_swing = false,
        stale_anim = nil,
        stale_anim_time = 0,
    }

    local old_OnUpdate = self.OnUpdate
    self.OnUpdate = function(pc, dt)
        UpdatePre(pc)
        old_OnUpdate(pc, dt)
        UpdatePost(pc)
    end

    local old_DoDirectWalking = self.DoDirectWalking
    self.DoDirectWalking = function(pc, dt)
        local aac = pc._aac
        if aac ~= nil and aac.state ~= STATE_IDLE and pc.inst == GLOBAL.ThePlayer then
            if aac.state == STATE_CANCEL_MOVE then
                RunDirectWalkingWithOverride(pc, old_DoDirectWalking, dt, "cancel")
                return
            elseif aac.state == STATE_WAIT_HIT or (aac.state == STATE_APPROACH and aac.has_target) then
                -- Suppress accidental WASD during windup/approach so hits are never whiffed
                RunDirectWalkingWithOverride(pc, old_DoDirectWalking, dt, "block")
                return
            end
        end
        old_DoDirectWalking(pc, dt)
    end
end)

--- Training Punching Bag availability for the settings panel:
--- "spawn" / "remove" on host worlds, "toggle" for dedicated-server admins (state unknown), nil if not allowed.
local function GetTrainingBagMode()
    local world = GLOBAL.TheWorld
    if world ~= nil and world.ismastersim then
        return (local_spawned_bag ~= nil and local_spawned_bag:IsValid()) and "remove" or "spawn"
    end
    local net = GLOBAL.TheNet
    if net ~= nil and net:GetIsServerAdmin() then
        return "toggle"
    end
    return nil
end

-- Spawn or remove a vanilla training Punching Bag right in front of the player (from the settings panel)
local function ToggleTrainingPunchingBag()
    local player = GLOBAL.ThePlayer
    local world = GLOBAL.TheWorld
    if player == nil or world == nil or GetTrainingBagMode() == nil then
        return
    end

    local x, y, z = player.Transform:GetWorldPosition()
    local rot = player.Transform:GetRotation() * DEGREES
    local bx = x + math.cos(rot) * 2.5
    local bz = z - math.sin(rot) * 2.5

    if world.ismastersim then
        if local_spawned_bag ~= nil and local_spawned_bag:IsValid() then
            local px, py, pz = local_spawned_bag.Transform:GetWorldPosition()
            local fx = GLOBAL.SpawnPrefab("small_puff")
            if fx ~= nil then
                fx.Transform:SetPosition(px, py, pz)
            end
            local_spawned_bag:Remove()
            local_spawned_bag = nil
            bag_stats:SetPinned(false)
            SayLocal(is_zh and "已移除测试拳击桩" or "Training Punching Bag removed")
            return
        end

        local bag = GLOBAL.SpawnPrefab("punchingbag")
        if bag ~= nil then
            -- Temporary training prop: not saved with the world, and hammering it gives no free materials
            bag.persists = false
            if bag.components.lootdropper ~= nil then
                bag.components.lootdropper.droprecipeloot = false
            end
            bag.Transform:SetPosition(bx, 0, bz)
            local fx = GLOBAL.SpawnPrefab("small_puff")
            if fx ~= nil then
                fx.Transform:SetPosition(bx, 0, bz)
            end
            local_spawned_bag = bag
            bag:ListenForEvent("onremove", function()
                if local_spawned_bag == bag then
                    local_spawned_bag = nil
                    bag_stats:SetPinned(false)
                end
            end)
            bag_stats:SetPinned(true)
            SayLocal(is_zh and "已生成测试拳击桩（普通攻击 vs 走A 实时对比已开启，可在设置面板中移除）"
                or "Training Punching Bag spawned (Normal vs AAC DPS tracker active, remove it in the settings panel)")
        end
        return
    end

    -- Dedicated server: works if player has server admin privileges (checked by GetTrainingBagMode)
    local cmd = string.format(
        "local p = LookupPlayerInstByUserID(%q); if p then " ..
        "if p._aac_bag and p._aac_bag:IsValid() then " ..
        "local fx=SpawnPrefab('small_puff'); if fx then fx.Transform:SetPosition(p._aac_bag.Transform:GetWorldPosition()) end; " ..
        "p._aac_bag:Remove(); p._aac_bag=nil " ..
        "else " ..
        "local b=SpawnPrefab('punchingbag'); if b then b.persists=false; " ..
        "if b.components.lootdropper then b.components.lootdropper.droprecipeloot=false end; " ..
        "b.Transform:SetPosition(%.2f,0,%.2f); " ..
        "local fx=SpawnPrefab('small_puff'); if fx then fx.Transform:SetPosition(%.2f,0,%.2f) end; p._aac_bag=b end " ..
        "end end",
        player.userid or "", bx, bz, bx, bz
    )
    GLOBAL.TheNet:SendRemoteExecute(cmd, bx, bz)
    SayLocal(is_zh and "已切换测试拳击桩（管理员模式）" or "Toggled Training Punching Bag (Admin)")
end

-- Track Punching Bag hits (both spawned and player-built bags) on host worlds for live DPS & hit comparison
local function IsHitFromAutoAttack(now)
    local input = GLOBAL.TheInput
    if input ~= nil then
        if input:IsKeyDown(TRIGGER_KEY) then
            return true
        end
        if input:IsControlPressed(CONTROL_ATTACK) or input:IsControlPressed(GLOBAL.CONTROL_PRIMARY) then
            return false
        end
    end
    return (now - last_aac_active_time) <= AAC_HIT_ATTRIBUTION_WINDOW
end

local function AttachPunchingBagTracker(inst)
    if GLOBAL.TheWorld == nil or not GLOBAL.TheWorld.ismastersim then
        return
    end
    inst:ListenForEvent("healthdelta", function(_, data)
        if data == nil or data.overtime or data.amount == nil or data.amount >= 0 then
            return
        end
        local player = GLOBAL.ThePlayer
        if player == nil or data.afflicter ~= player then
            return
        end
        local now = GetTime()
        local is_aac = IsHitFromAutoAttack(now)
        bag_stats:RecordHit(is_aac, math.abs(data.amount), now)
    end)
end

for bag_prefab in GLOBAL.pairs(PUNCHINGBAG_PREFABS) do
    AddPrefabPostInit(bag_prefab, AttachPunchingBagTracker)
end

-- In-game settings panel: read / apply / persist options (names match modinfo configuration_options)
local function GetSetting(name)
    if name == "trigger_key" then
        return TRIGGER_KEY
    elseif name == "config_key" then
        return CONFIG_KEY
    elseif name == "cancel_delay_ms" then
        return runtime_delay_ms
    elseif name == "cancel_dir" then
        return CANCEL_DIR
    elseif name == "prevent_drift" then
        return PREVENT_DRIFT
    end
    return nil
end

local function SetSetting(name, value)
    if name == "trigger_key" then
        TRIGGER_KEY = value
    elseif name == "config_key" then
        CONFIG_KEY = value
    elseif name == "cancel_delay_ms" then
        runtime_delay_ms = AttackFrames.ClampDelayMs(value)
        bag_stats:SetDelayMs(runtime_delay_ms)
    elseif name == "cancel_dir" then
        CANCEL_DIR = value
    elseif name == "prevent_drift" then
        PREVENT_DRIFT = value
    end
end

local function LoadConfigOptions()
    local modindex = GLOBAL.KnownModIndex
    local config = modindex ~= nil and modindex:LoadModConfigurationOptions(modname, true) or nil
    return type(config) == "table" and config or nil
end

-- Persist to the same file as the main-menu mod config screen (mirrors ModConfigurationScreen:Apply)
local function SaveSettings()
    local config = LoadConfigOptions()
    if config == nil then
        return
    end
    local settings = {}
    for _, opt in ipairs(config) do
        local value = GetSetting(opt.name)
        if value == nil then
            value = opt.saved
        end
        settings[#settings + 1] = { name = opt.name, label = opt.label, options = opt.options, default = opt.default, saved = value }
    end
    GLOBAL.KnownModIndex:SaveConfigurationOptions(function() end, modname, settings, true)
end

local function ToggleConfigScreen()
    local frontend = GLOBAL.TheFrontEnd
    local active = frontend ~= nil and frontend:GetActiveScreen() or nil
    if active ~= nil and active.name == ConfigScreen.SCREEN_NAME then
        active:Close()
    elseif IsInGameplay() then
        frontend:PushScreen(ConfigScreen({
            is_zh = is_zh,
            config_options = LoadConfigOptions(),
            get = GetSetting,
            set = SetSetting,
            save = SaveSettings,
            get_bag_mode = GetTrainingBagMode,
            toggle_bag = ToggleTrainingPunchingBag,
        }))
    end
end

-- Register keyboard handler safely (checks CONFIG_KEY at press time so in-game rebinding works)
local input = GLOBAL.TheInput
if input ~= nil then
    input:AddKeyHandler(function(key, down)
        if down and key == CONFIG_KEY then
            ToggleConfigScreen()
        end
    end)
end
