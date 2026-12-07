-- Core hit-frame lookup table and pure state-machine helpers for Auto Attack Cancel.
-- Hit frames are extracted directly from DST's vanilla SGwilson.lua / SGwilson_client.lua.

local M = {}

M.FRAMES = 1 / 30

-- Animations during which we must NEVER interrupt (e.g., slingshot charge-up, pillow/prop windup).
M.BLOCK_CANCEL_ANIMS = {
    slingshot_pre = true,
    slingshot_lag = true,
    slingshot_alt_pre = true,
    atk_pillow_pre = true,
    atk_pillow_hold = true,
    atk_prop_pre = true,
    atk_prop_lag = true,
}

-- Vanilla attack animation catalog.
-- mode = "elapsed": hit frame counted from attack start (matches SGwilson TimeEvent from onenter)
-- mode = "anim_time": hit frame counted directly in the current animation's timeline
-- mode = "post_pre": second half of a pre+main animation pair (fallback if entered mid-anim)
-- followup = true: pushed after the "_pre" animation of the same swing (never starts a swing)
M.ATTACK_ANIMS = {
    -- Standard melee / staves / tools / riding melee / beaver
    atk_pre = { hit_frames = 8, mode = "elapsed", supports_proj_delay = true, supports_beaver = true },
    atk = { hit_frames = 8, mode = "elapsed", supports_proj_delay = true, supports_beaver = true, followup = true },

    -- Riding ranged (staves/projectiles while mounted)
    player_atk_pre = { hit_frames = 8, mode = "elapsed", supports_proj_delay = true },
    player_atk = { hit_frames = 8, mode = "elapsed", supports_proj_delay = true, followup = true },

    -- Whip / Book / Wanda Alarming Clock (10 frames)
    whip_pre = { hit_frames = 10, mode = "elapsed" },
    whip = { hit_frames = 10, mode = "elapsed", followup = true },
    pocketwatch_atk_pre = { hit_frames = 10, mode = "elapsed" },
    pocketwatch_atk_pre_2 = { hit_frames = 10, mode = "elapsed" },
    pocketwatch_atk = { hit_frames = 10, mode = "elapsed", followup = true },
    attack_book = { hit_frames = 10, mode = "elapsed" },

    -- Woodie chop attack / Spear jab / Lance jab / Tool punch / Unarmed punch (8 frames)
    woodie_chop_pre = { hit_frames = 8, mode = "elapsed" },
    woodie_chop_atk_pre = { hit_frames = 8, mode = "elapsed" },
    woodie_chop_loop = { hit_frames = 8, mode = "elapsed", followup = true },
    spearjab_pre = { hit_frames = 8, mode = "elapsed" },
    spearjab = { hit_frames = 8, mode = "elapsed", followup = true },
    lancejab_pre = { hit_frames = 8, mode = "elapsed" },
    lancejab = { hit_frames = 8, mode = "elapsed", followup = true },
    toolpunch = { hit_frames = 8, mode = "elapsed" },
    punch = { hit_frames = 8, mode = "elapsed" },

    -- Weremoose punches & smash (7 frames)
    punch_a = { hit_frames = 7, mode = "elapsed" },
    punch_b = { hit_frames = 7, mode = "elapsed" },
    punch_c = { hit_frames = 7, mode = "elapsed" },
    moose_slam = { hit_frames = 7, mode = "elapsed" },

    -- Throwables (boomerang, waterballoon, etc.: 7 frames)
    throw_pre = { hit_frames = 7, mode = "elapsed" },
    throw = { hit_frames = 7, mode = "elapsed", followup = true },

    -- Blowdart: first shot starts at frame 0 and fires at frame 14; chained shot starts at frame 5
    -- and fires 9 frames later — i.e. BOTH align to dart_pre animation frame 14!
    dart_pre = { hit_frames = 14, mode = "anim_time", supports_proj_delay = true },
    dart = { hit_frames = 0, mode = "anim_time", followup = true },

    -- Walter's Slingshot: slingshot_shoot2 plays "slingshot" and fires at FrameEvent(4).
    slingshot = { hit_frames = 4, mode = "anim_time" },
}

-- Ordered list of known animations to probe via AnimState:IsCurrentAnimation(name)
M.ALL_KNOWN_ANIMS = {}
for anim_name in pairs(M.BLOCK_CANCEL_ANIMS) do
    M.ALL_KNOWN_ANIMS[#M.ALL_KNOWN_ANIMS + 1] = anim_name
end
for anim_name in pairs(M.ATTACK_ANIMS) do
    M.ALL_KNOWN_ANIMS[#M.ALL_KNOWN_ANIMS + 1] = anim_name
end
table.sort(M.ALL_KNOWN_ANIMS)

--- Detect the currently playing known attack animation name on an entity's AnimState.
function M.GetCurrentAttackAnim(animstate)
    if animstate == nil then
        return nil
    end
    for i = 1, #M.ALL_KNOWN_ANIMS do
        local name = M.ALL_KNOWN_ANIMS[i]
        if animstate:IsCurrentAnimation(name) then
            return name
        end
    end
    return nil
end

--- Compute required wait time (seconds) for an animation-based hit detection.
--- info: table with fields:
---   anim_name (string|nil)
---   anim_time (number)
---   anim_length (number)
---   attack_elapsed (number)
---   is_beaver (boolean)
---   projectile_delay (number)
---   cancel_delay_sec (number)
function M.IsHitFrameReachedByAnim(info)
    local anim_name = info.anim_name
    local delay_sec = info.cancel_delay_sec or 0

    if anim_name ~= nil and M.BLOCK_CANCEL_ANIMS[anim_name] then
        return false
    end

    local spec = anim_name ~= nil and M.ATTACK_ANIMS[anim_name] or nil
    if spec ~= nil then
        local hit_time = spec.hit_frames * M.FRAMES

        if spec.supports_beaver and info.is_beaver then
            hit_time = 6 * M.FRAMES
        end

        if spec.supports_proj_delay and (info.projectile_delay or 0) > 0 then
            local adjusted = hit_time - info.projectile_delay
            if adjusted > 2 * M.FRAMES then
                hit_time = adjusted
            else
                hit_time = 2 * M.FRAMES
            end
        end

        local target_time = math.max(0, hit_time + delay_sec)
        if spec.mode == "anim_time" then
            -- For "dart", dart_pre has already completed; apply non-negative delay_sec for safety.
            if spec.hit_frames == 0 then
                return (info.anim_time or 0) >= math.max(0, delay_sec)
            end
            return (info.anim_time or 0) >= target_time
        else
            return (info.attack_elapsed or 0) >= target_time
        end
    end

    -- Fallback for unknown modded weapon animations while entity has "attack" tag:
    -- Wait for min(10 frames, 55% of animation length), floored at 6 frames, plus user delay offset.
    local base_frames = 10 * M.FRAMES
    local anim_len = info.anim_length or 0
    if anim_len > 0 then
        base_frames = math.max(6 * M.FRAMES, math.min(10 * M.FRAMES, anim_len * 0.55))
    end
    local fallback_time = math.max(4 * M.FRAMES, base_frames + delay_sec)
    return (info.attack_elapsed or 0) >= fallback_time
end

--- Whether the observed attack animation belongs to a new swing rather than the previously tracked one:
--- it switched to a swing-starting animation, or the same animation restarted.
--- Unknown (modded) animations never count; callers should wait for the "attack" tag to drop instead.
function M.IsNewSwingAnim(prev_anim, prev_time, anim, anim_time)
    local spec = anim ~= nil and M.ATTACK_ANIMS[anim] or nil
    if spec == nil then
        return false
    end
    if anim == prev_anim then
        return (anim_time or 0) + M.FRAMES < (prev_time or 0)
    end
    return not spec.followup
end

--- Pick the effective single-step cancel direction with optional closed-loop drift prevention.
--- axis_offset: signed displacement along the camera right axis (for left/right) or down axis (for up/down).
--- flip_state: boolean toggled each swing as a secondary tiebreaker when near 0 offset.
function M.ResolveCancelDirection(cancel_dir, prevent_drift, axis_offset, flip_state)
    if not prevent_drift or cancel_dir == "wasd" then
        return cancel_dir
    end

    local deadband = 0.04
    if cancel_dir == "left" or cancel_dir == "right" then
        if axis_offset > deadband then
            return "left"
        elseif axis_offset < -deadband then
            return "right"
        end
        if flip_state then
            return cancel_dir == "left" and "right" or "left"
        end
        return cancel_dir
    elseif cancel_dir == "up" or cancel_dir == "down" then
        if axis_offset > deadband then
            return "up"
        elseif axis_offset < -deadband then
            return "down"
        end
        if flip_state then
            return cancel_dir == "up" and "down" or "up"
        end
        return cancel_dir
    end
    return cancel_dir
end

--- Compute virtual directional control overrides for a given cancel_dir config.
--- Returns (left, right, up, down)
function M.GetCancelMoveControls(cancel_dir, real_left, real_right, real_up, real_down, fallback_dir)
    if cancel_dir == "right" then
        return 0, 1, 0, 0
    elseif cancel_dir == "up" then
        return 0, 0, 1, 0
    elseif cancel_dir == "down" then
        return 0, 0, 0, 1
    elseif cancel_dir == "wasd" then
        local has_input = (real_left or 0) > 0 or (real_right or 0) > 0 or (real_up or 0) > 0 or (real_down or 0) > 0
        if has_input then
            return real_left or 0, real_right or 0, real_up or 0, real_down or 0
        end
        -- Fallback when no WASD key is held (respects anti-drift direction if provided)
        if fallback_dir == "right" then
            return 0, 1, 0, 0
        end
        return 1, 0, 0, 0
    end
    -- Default: screen left
    return 1, 0, 0, 0
end

--- Clamp anti-miss delay offset (ms) to a safe range (matches the modinfo option range).
function M.ClampDelayMs(ms)
    if ms < 0 then
        return 0
    elseif ms > 150 then
        return 150
    end
    return ms
end

return M
