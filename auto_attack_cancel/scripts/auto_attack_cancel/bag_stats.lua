-- Training Punching Bag damage & attack-count comparison tracker + lightweight HUD overlay.
-- Compares Normal Attacks vs Auto Attack Cancel side-by-side in real time.

local Widget = require("widgets/widget")
local Image = require("widgets/image")
local Text = require("widgets/text")

local M = {}

local IDLE_RESET_SECONDS = 3.0      -- Idle gap before starting a fresh burst for the same mode
local AUTO_HIDE_SECONDS = 12.0      -- Auto-hide timeout when hitting a non-spawned punching bag

local function NewBucket()
    return {
        hits = 0,
        total_damage = 0,
        last_damage = 0,
        first_time = nil,
        last_time = nil,
    }
end

local function RecordIntoBucket(bucket, damage, now)
    if bucket.last_time ~= nil and (now - bucket.last_time) > IDLE_RESET_SECONDS then
        bucket.hits = 0
        bucket.total_damage = 0
        bucket.last_damage = 0
        bucket.first_time = nil
        bucket.last_time = nil
    end

    bucket.hits = bucket.hits + 1
    bucket.total_damage = bucket.total_damage + damage
    bucket.last_damage = damage
    if bucket.first_time == nil then
        bucket.first_time = now
    end
    bucket.last_time = now
end

--- Compute unbiased APS (attacks per second) and DPS from a bucket.
--- Uses (hits - 1) / (last_time - first_time) to avoid off-by-one inflation on short bursts.
function M.ComputeMetrics(bucket)
    if bucket == nil or bucket.hits <= 0 then
        return {
            hits = 0,
            total_damage = 0,
            last_damage = 0,
            duration = 0,
            aps = nil,
            dps = nil,
        }
    end

    local duration = (bucket.last_time or 0) - (bucket.first_time or 0)
    local aps = nil
    local dps = nil
    if bucket.hits >= 2 and duration > 0.05 then
        aps = (bucket.hits - 1) / duration
        dps = (bucket.total_damage / bucket.hits) * aps
    end

    return {
        hits = bucket.hits,
        total_damage = bucket.total_damage,
        last_damage = bucket.last_damage,
        duration = duration,
        aps = aps,
        dps = dps,
    }
end

local function FormatRow(label, metrics, is_zh)
    if metrics.hits == 0 then
        return is_zh
            and string.format("%s: 尚未攻击", label)
            or string.format("%s: --", label)
    end

    local total_str = string.format("%.0f", metrics.total_damage)
    local last_str = string.format("%.0f", metrics.last_damage)

    if metrics.aps == nil then
        return is_zh
            and string.format("%s: %d次 | 总伤 %s (单刀 %s) | 攻速 -- | DPS --", label, metrics.hits, total_str, last_str)
            or string.format("%s: %d hits | Dmg %s (last %s) | APS -- | DPS --", label, metrics.hits, total_str, last_str)
    end

    return is_zh
        and string.format("%s: %d次 | 总伤 %s (单刀 %s) | %.2f次/秒 | DPS %.1f",
            label, metrics.hits, total_str, last_str, metrics.aps, metrics.dps)
        or string.format("%s: %d hits | Dmg %s (last %s) | %.2f/s | DPS %.1f",
            label, metrics.hits, total_str, last_str, metrics.aps, metrics.dps)
end

local function FormatCompare(normal_m, aac_m, delay_ms, is_zh)
    local sign = delay_ms > 0 and "+" or ""
    local delay_tag = is_zh
        and string.format("防吞刀延迟: %s%dms", sign, delay_ms)
        or string.format("Delay: %s%dms", sign, delay_ms)

    if normal_m.aps ~= nil and aac_m.aps ~= nil and normal_m.aps > 0 and normal_m.dps > 0 then
        local aps_pct = ((aac_m.aps - normal_m.aps) / normal_m.aps) * 100
        local dps_pct = ((aac_m.dps - normal_m.dps) / normal_m.dps) * 100
        local aps_sign = aps_pct >= 0 and "+" or ""
        local dps_sign = dps_pct >= 0 and "+" or ""
        local text = is_zh
            and string.format("走A对比普通: 攻速 %s%.1f%% | DPS %s%.1f%%  (%s)", aps_sign, aps_pct, dps_sign, dps_pct, delay_tag)
            or string.format("AAC vs Normal: APS %s%.1f%% | DPS %s%.1f%%  (%s)", aps_sign, aps_pct, dps_sign, dps_pct, delay_tag)
        return text, dps_pct >= 0
    end

    local hint = is_zh
        and string.format("分别用普通攻击与走A各打 >=2 刀显示对比  (%s)", delay_tag)
        or string.format("Hit >=2 times with both modes to compare  (%s)", delay_tag)
    return hint, nil
end

function M.CreateTracker(is_zh)
    local tracker = {
        is_zh = is_zh,
        normal = NewBucket(),
        aac = NewBucket(),
        pinned = false,
        delay_ms = 30,
        widget = nil,
        owner_hud = nil,
        hide_task = nil,
    }

    local function EnsureWidget()
        local player = ThePlayer
        if player == nil or player.HUD == nil or player.HUD.overlayroot == nil then
            return nil
        end

        if tracker.widget ~= nil and tracker.owner_hud == player.HUD then
            return tracker.widget
        end

        -- HUD changed (e.g. respawn / world reload): rebuild cleanly
        if tracker.widget ~= nil then
            tracker.widget:Kill()
            tracker.widget = nil
        end

        local root = player.HUD.overlayroot:AddChild(Widget("aac_bag_stats_panel"))
        root:SetHAnchor(ANCHOR_MIDDLE)
        root:SetVAnchor(ANCHOR_TOP)
        root:SetScaleMode(SCALEMODE_PROPORTIONAL)
        root:SetPosition(0, -82, 0)
        root:SetClickable(false)

        local bg = root:AddChild(Image("images/global.xml", "square.tex"))
        bg:SetSize(610, 126)
        bg:SetTint(0.05, 0.06, 0.08, 0.72)
        bg:SetClickable(false)

        local font = CHATFONT or BODYTEXTFONT or DEFAULTFONT

        local title = root:AddChild(Text(font, 22))
        title:SetPosition(0, 40, 0)
        title:SetColour(1, 0.90, 0.55, 1)
        title:SetString(is_zh
            and "拳击桩伤害统计  (停手3秒自动重计本组)"
            or "Punching Bag DPS Tracker  (3s idle resets group)")

        local line_normal = root:AddChild(Text(font, 21))
        line_normal:SetPosition(0, 13, 0)
        line_normal:SetColour(0.94, 0.94, 0.94, 1)

        local line_aac = root:AddChild(Text(font, 21))
        line_aac:SetPosition(0, -14, 0)
        line_aac:SetColour(0.55, 0.96, 0.72, 1)

        local line_compare = root:AddChild(Text(font, 20))
        line_compare:SetPosition(0, -41, 0)
        line_compare:SetColour(0.85, 0.85, 0.85, 1)

        root._line_normal = line_normal
        root._line_aac = line_aac
        root._line_compare = line_compare
        root:Hide()

        tracker.widget = root
        tracker.owner_hud = player.HUD
        return root
    end

    local function CancelHideTask()
        if tracker.hide_task ~= nil then
            tracker.hide_task:Cancel()
            tracker.hide_task = nil
        end
    end

    function tracker:RefreshUI()
        local w = EnsureWidget()
        if w == nil then
            return
        end

        local normal_m = M.ComputeMetrics(self.normal)
        local aac_m = M.ComputeMetrics(self.aac)

        w._line_normal:SetString(FormatRow(self.is_zh and "普通攻击" or "Normal  ", normal_m, self.is_zh))
        w._line_aac:SetString(FormatRow(self.is_zh and "自动走A " or "Auto-AAC", aac_m, self.is_zh))

        local cmp_str, positive = FormatCompare(normal_m, aac_m, self.delay_ms, self.is_zh)
        w._line_compare:SetString(cmp_str)
        if positive == true then
            w._line_compare:SetColour(0.45, 1.0, 0.55, 1)
        elseif positive == false then
            w._line_compare:SetColour(1.0, 0.65, 0.35, 1)
        else
            w._line_compare:SetColour(0.82, 0.84, 0.88, 1)
        end
    end

    function tracker:Reset()
        self.normal = NewBucket()
        self.aac = NewBucket()
        self:RefreshUI()
    end

    function tracker:SetDelayMs(ms)
        self.delay_ms = ms
        if self.widget ~= nil and self.widget.shown then
            self:RefreshUI()
        end
    end

    function tracker:SetPinned(pinned)
        self.pinned = pinned and true or false
        CancelHideTask()
        local w = EnsureWidget()
        if self.pinned then
            self:Reset()
            if w ~= nil then
                w:Show()
            end
        else
            self:Reset()
            if w ~= nil then
                w:Hide()
            end
        end
    end

    function tracker:RecordHit(is_aac, damage, now)
        if damage == nil or damage <= 0 then
            return
        end
        if is_aac then
            RecordIntoBucket(self.aac, damage, now)
        else
            RecordIntoBucket(self.normal, damage, now)
        end

        local w = EnsureWidget()
        self:RefreshUI()
        if w ~= nil then
            w:Show()
        end

        CancelHideTask()
        if not self.pinned and ThePlayer ~= nil then
            self.hide_task = ThePlayer:DoTaskInTime(AUTO_HIDE_SECONDS, function()
                self.hide_task = nil
                if not self.pinned and self.widget ~= nil then
                    self.widget:Hide()
                end
            end)
        end
    end

    return tracker
end

return M
