local is_zh = (locale == "zh" or locale == "zhr" or locale == "zht")

name = is_zh and "自动走A · 取消后摇 (Auto Attack Cancel)" or "Auto Attack Cancel"
author = "键盘侠"
version = "1.1.0"

description = is_zh and
    "【饥荒联机版 · 纯客户端自动走A / 取消后摇模组】\n" ..
    "按住自定义快捷键（默认 X），自动循环执行「攻击 → 命中判定帧后原地微步取消后摇 → 立即衔接下一刀」，松开即停，进任何服务器均可开启！\n\n" ..
    "★ 核心特性：\n" ..
    "1. 智能出伤帧判定：对照原版状态机精准适配近战、远程（吹箭/弹弓/法杖/回旋镖）、旺达怀表、鞭子、书本、骑牛、伍迪变身及 Mod 武器通用兜底，最大程度避免吞刀。\n" ..
    "2. 原地往返防漂移：默认开启闭环左右往返微步取消，长时间连打稳守原地，绝不越走越远（追击移动怪时自动更新站位；贴近攻击距离边缘时自动改为朝目标微移，不会走出范围再回走；也可切换为单向或跟随 WASD）。\n" ..
    "3. 开/关延迟补偿双兼容：同时支持本地主机、开预测客机与关预测客机。\n" ..
    "4. 原版 F 键索敌：自动锁定最近敌对目标（按住 Ctrl 强制攻击中立生物），无目标时原地待命，不乱走也不空挥；聊天/开界面/死亡自动防误触。\n" ..
    "5. 游戏内设置面板：按设置面板按键（默认 O）随时打开，触发键、防吞刀延迟、取消方向、防漂移即改即生效并自动保存，无需退回大厅。\n" ..
    "6. 测试拳击桩 & DPS 对比：本地建房/管理员可在设置面板中一键召唤或移除原版拳击袋，屏幕上方自动显示「普通攻击 vs 自动走A」实时攻击次数、总伤、单刀伤害、攻速（次/秒）与 DPS 提升百分比！"
    or
    "[Don't Starve Together - Client-Only Auto Attack Cancel]\n" ..
    "Hold a custom hotkey (default: X) to automatically loop Attack -> micro-step recovery cancel after the hit frame -> next attack. Release to stop. Works on any server!\n\n" ..
    "Key Features:\n" ..
    "1. Smart Hit-Frame Detection: Accurately matches vanilla SGwilson hit frames for melee, ranged (blowdart/slingshot/staves/boomerang), Wanda's Alarming Clock, whips, books, beefalo riding, Woodie forms, plus a safe fallback for modded weapons.\n" ..
    "2. Closed-Loop Anti-Drift: Alternates micro-steps around your anchor point so long combos stay firmly in place without drifting away. Near the edge of attack range it steps toward the target instead, so it never walks out of range and back (also supports single direction or Follow WASD).\n" ..
    "3. Works With or Without Lag Compensation: Fully supports host, movement prediction ON, and movement prediction OFF.\n" ..
    "4. Vanilla F-Key Targeting: Targets the nearest hostile (hold Ctrl to force-attack neutrals) and stays idle when no target is in range.\n" ..
    "5. In-Game Settings Panel: Press the panel key (default: O) to change the hotkey, anti-miss delay, cancel direction and drift prevention on the fly. Changes apply instantly and are saved automatically.\n" ..
    "6. Training Punching Bag & Live DPS Comparison: Spawn or remove a vanilla Punching Bag (host/admin) from the settings panel, with an automatic HUD overlay comparing Normal Attacks vs Auto-AAC hits, total damage, APS, and DPS gain!"

forumthread = ""
api_version = 10
api_version_dst = 10

dont_starve_compatible = false
reign_of_giants_compatible = false
shipwrecked_compatible = false
hamlet_compatible = false
porkland_compatible = false
dst_compatible = true

icon_atlas = "modicon.xml"
icon = "modicon.tex"

all_clients_require_mod = false
client_only_mod = true

server_filter_tags = {}

local key_options = {
    {description = "X", data = 120},
    {description = "C", data = 99},
    {description = "V", data = 118},
    {description = "Z", data = 122},
    {description = "G", data = 103},
    {description = "R", data = 114},
    {description = "T", data = 116},
    {description = "B", data = 98},
    {description = "O", data = 111},
    {description = "P", data = 112},
    {description = "K", data = 107},
    {description = "L", data = 108},
    {description = "J", data = 106},
    {description = "H", data = 104},
    {description = "CapsLock", data = 301},
    {description = "F1", data = 282},
    {description = "F2", data = 283},
    {description = "F3", data = 284},
    {description = "F4", data = 285},
}

local delay_options = {}
-- No negative values: host / predicted paths never cancel before the hit frame anyway
for ms = 0, 150, 10 do
    local label = (ms > 0 and ("+" .. ms) or ("" .. ms)) .. " ms"
    if ms > 0 then
        -- Effective wait rounds up to whole 30Hz ticks (no math lib in the modinfo sandbox)
        local frames = 0
        while frames * 1000 < ms * 30 do
            frames = frames + 1
        end
        label = label .. (is_zh and (" (约" .. frames .. "帧") or (" (~" .. frames .. "f"))
        if ms == 30 then
            label = label .. (is_zh and "·推荐" or ", Recommended")
        end
        label = label .. ")"
    elseif ms == 0 then
        label = is_zh and "0 ms (本地/极低延迟)" or "0 ms (Local/Zero Ping)"
    end
    delay_options[#delay_options + 1] = {description = label, data = ms}
end

configuration_options = {
    {
        name = "trigger_key",
        label = is_zh and "自动走A触发按键" or "Auto Attack Hotkey",
        hover = is_zh and "按住该按键持续自动走A，松开即停（默认 X）" or "Hold this key to auto attack-cancel, release to stop (default: X).",
        options = key_options,
        default = 120, -- KEY_X
    },
    {
        name = "config_key",
        label = is_zh and "设置面板按键" or "Settings Panel Key",
        hover = is_zh and "游戏内按该键打开/关闭设置面板：调整走A参数、生成测试拳击桩（默认 O）" or "Press in-game to open/close the settings panel: tune options and spawn the Punching Bag (default: O).",
        options = key_options,
        default = 111, -- KEY_O
    },
    {
        name = "cancel_delay_ms",
        label = is_zh and "防吞刀延迟偏移" or "Anti-Miss Delay Offset",
        hover = is_zh and "出伤帧之后额外等待的时间；出现吞刀（空挥无伤害）时调大，追求更快攻速时调小" or "Extra wait time after the hit frame. Increase if attacks whiff on high-ping servers.",
        options = delay_options,
        default = 30,
    },
    {
        name = "cancel_dir",
        label = is_zh and "取消后摇移动方向" or "Cancel Step Direction",
        hover = is_zh and "攻击出伤后微移取消后摇的方向（配合下方防漂移开关可自动往返不偏移；贴近攻击距离边缘时会自动朝目标微移）" or "Direction of the micro-step used to cancel attack recovery (near the edge of attack range it steps toward the target instead).",
        options = {
            {description = is_zh and "默认左移 (屏幕左方)" or "Screen Left (Default)", data = "left"},
            {description = is_zh and "右移 (屏幕右方)" or "Screen Right", data = "right"},
            {description = is_zh and "上移 (屏幕上方)" or "Screen Up", data = "up"},
            {description = is_zh and "下移 (屏幕下方)" or "Screen Down", data = "down"},
            {description = is_zh and "跟随 WASD (未按时左移)" or "Follow WASD (Left Fallback)", data = "wasd"},
        },
        default = "left",
    },
    {
        name = "prevent_drift",
        label = is_zh and "防越走越远 (原地往返微步)" or "Prevent Drift (Oscillate in Place)",
        hover = is_zh and "开启后左右/上下自动交替往返取消后摇，长时间连打也不会漂离原地" or "Alternate opposite cancel steps around your anchor point so long combos stay in place.",
        options = {
            {description = is_zh and "开启 (默认推荐)" or "Enabled (Recommended)", data = true},
            {description = is_zh and "关闭 (保持单向移动)" or "Disabled (Single Direction)", data = false},
        },
        default = true,
    },
}
