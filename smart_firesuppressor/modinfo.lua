local is_zh = (locale == "zh" or locale == "zhr" or locale == "zht")

name = is_zh and "智能雪球机 (Smart Flingomatic)" or "Smart Flingomatic"
author = "键盘侠"
version = "1.2.0"

description = is_zh and
    "【饥荒联机版 · 智能雪球机模组】\n" ..
    "直接增强原版雪球发射器，支持现有存档无缝启用（双端自动下载，所有玩家均可看到同步缩放后的保护范围蓝圈）。\n\n" ..
    "★ 核心特性：\n" ..
    "1. 雨雪自动蓄能：下雨（含洞穴普通雨）与下雪时按降水强度自动收集燃料；下雪速率 1.5 倍；避开遮雨树冠、防雨罩与洞穴酸雨；玩家远离休眠期间后台照常蓄能。空油停机后蓄能至 5% 自动恢复智能待机，手动关闭则仅蓄能不自启。\n" ..
    "2. 起火自动灭火 + 极低待机耗油：开机即进入静音亮绿灯待机（默认仅 5% 耗油，满油可待机 100 天）；侦测到着火、冒烟或植物枯萎立刻全速工作灭火，灭完短暂冷却后自动切回待机；手动关闭则彻底停机零耗油。\n" ..
    "3. 智能忽略玩家火源：默认不瞄准、不溅灭玩家营火、火坑、吸热火坑、暗影灯等人工火源。\n" ..
    "4. 冰块直接充能：可直接用手持冰块为雪球机补充燃料（默认每块 10%）。\n" ..
    "5. 悬停与检视状态提示：鼠标悬停或检查雪球机即可实时查看当前运行模式、雨雪蓄能状态与剩余燃料百分比。\n" ..
    "6. 覆盖范围自由扩展：支持 1.0x ~ 3.0x 范围倍数调节，同步适配远距离雪球飞行速度与所有玩家的蓝圈范围预览。\n" ..
    "7. 自动灌溉农田（默认关闭，需在模组设置中开启）：范围内种有作物的农田地块变干时自动连续发射浅蓝色灌溉雪球，直至湿度灌满 100（每发补水量可选，不浇只有杂草的地块），火情优先，玩家远离时后台照常灌溉。"
    or
    "[Don't Starve Together · Smart Flingomatic]\n" ..
    "Directly enhances the vanilla Ice Flingomatic and works seamlessly with existing saves (syncs scaled placement range rings to all clients).\n\n" ..
    "Key Features:\n" ..
    "1. Auto Rain & Snow Fueling: Collects rain (including normal cave rain) and snow scaled by precipitation rate (1.5x faster in snow). Respects shade canopies, rain domes, and ignores cave acid rain. Works while asleep; auto-resumes at 5% fuel if stopped by empty fuel (manual turn-off stays off).\n" ..
    "2. Auto Extinguish + Ultra-Low Standby Drain: Turning on enters silent green-light standby (5% drain by default = 100 days). Automatically wakes at full power for fires, smoldering, or withering plants, then cools down back to standby. Manual turn-off fully stops the machine (0% drain).\n" ..
    "3. Ignore Player Campfires: Skips and avoids splashing player campfires, firepits, endothermic fires, and similar light sources.\n" ..
    "4. Ice Refueling: Use Ice directly on the Flingomatic to restore fuel (default 10% per ice).\n" ..
    "5. Hover & Inspect Status: Shows current mode, rain/snow fueling state, and fuel percentage directly on hover and inspect.\n" ..
    "6. Configurable Range Multiplier: Scale protection radius from 1.0x up to 3.0x with matched projectile speed and synced range rings.\n" ..
    "7. Auto Irrigate Farms (disabled by default, enable in mod config): Keeps flinging light-blue snowballs at each dry farm tile with crops in range until soil moisture is refilled to 100 (configurable moisture per shot, weed-only tiles skipped). Fires take priority; keeps watering while players are away."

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

all_clients_require_mod = true
client_only_mod = false

server_filter_tags = { "smart_firesuppressor", "firesuppressor" }

configuration_options = {
    {
        name = "range_mult",
        label = is_zh and "灭火覆盖范围倍数" or "Protection Range Multiplier",
        hover = is_zh and "放大雪球机检测与灭火半径（原版半径 15 格 ≈ 3.75 地皮），同步适配雪球飞行速度与蓝圈预览" or "Scale detection and extinguishing radius (vanilla radius = 15 units), with matched snowball speed and range ring.",
        options = {
            { description = is_zh and "1.0x (原版 · 3.75 地皮)" or "1.0x (Vanilla)", data = 1.0 },
            { description = is_zh and "1.25x (4.7 地皮)" or "1.25x", data = 1.25 },
            { description = is_zh and "1.5x (5.6 地皮)" or "1.5x", data = 1.5 },
            { description = is_zh and "2.0x (7.5 地皮 · 4倍面积)" or "2.0x (4x Area)", data = 2.0 },
            { description = is_zh and "2.5x (9.4 地皮)" or "2.5x", data = 2.5 },
            { description = is_zh and "3.0x (11.25 地皮 · 9倍面积)" or "3.0x (9x Area)", data = 3.0 },
        },
        default = 1.0,
    },
    {
        name = "standby_fuel_rate",
        label = is_zh and "待机燃料消耗倍率" or "Standby Fuel Drain Rate",
        hover = is_zh and "开启但未灭火时的待机耗油率（原版满油为 5 天，5% 即满油可待机 100 天）" or "Fuel consumption multiplier while in standby (vanilla full tank = 5 days; 5% = 100 days).",
        options = {
            { description = is_zh and "0% (待机不耗油)" or "0% (No Standby Drain)", data = 0 },
            { description = is_zh and "1% (满油待机 500 天)" or "1% (500 Days)", data = 0.01 },
            { description = is_zh and "5% (默认推荐 · 100 天)" or "5% (Default · 100 Days)", data = 0.05 },
            { description = is_zh and "10% (满油待机 50 天)" or "10% (50 Days)", data = 0.10 },
            { description = is_zh and "20% (满油待机 25 天)" or "20% (25 Days)", data = 0.20 },
        },
        default = 0.05,
    },
    {
        name = "standby_cooldown",
        label = is_zh and "灭完火切回待机冷却" or "Return-to-Standby Cooldown",
        hover = is_zh and "最后一次检测到火情后等待多久切回静默待机" or "Seconds without fire after extinguishing before returning to standby.",
        options = {
            { description = is_zh and "3 秒" or "3s", data = 3 },
            { description = is_zh and "5 秒 (默认推荐)" or "5s (Default)", data = 5 },
            { description = is_zh and "10 秒" or "10s", data = 10 },
            { description = is_zh and "15 秒" or "15s", data = 15 },
        },
        default = 5,
    },
    {
        name = "ignore_campfires",
        label = is_zh and "忽略玩家营火/火坑" or "Ignore Player Campfires",
        hover = is_zh and "开启后不会瞄准或溅灭营火、火坑、吸热火坑等玩家人工火源" or "Avoid targeting or splashing player campfires, firepits, endothermic fires, etc.",
        options = {
            { description = is_zh and "开启 (默认推荐)" or "Enabled (Default)", data = true },
            { description = is_zh and "关闭 (与原版一致)" or "Disabled (Vanilla)", data = false },
        },
        default = true,
    },
    {
        name = "collect_rate_mult",
        label = is_zh and "雨雪自动收集速率" or "Rain & Snow Collection Rate",
        hover = is_zh and "基准速率：满强度雨 1 天回满 100%，下雪 1.5 倍速（约 0.67 天回满）" or "Base rate: 100% per day at full rain, 1.5x faster in snow.",
        options = {
            { description = is_zh and "关闭" or "Disabled", data = 0 },
            { description = is_zh and "0.5x (慢充 · 满雨 2 天)" or "0.5x (Slow · 2 Days)", data = 0.5 },
            { description = is_zh and "1.0x (默认 · 满雨 1 天 / 雪 0.67 天)" or "1.0x (Default · 1d Rain / 0.67d Snow)", data = 1.0 },
            { description = is_zh and "2.0x (快充 · 满雨半天)" or "2.0x (Fast · 0.5 Day)", data = 2.0 },
        },
        default = 1.0,
    },
    {
        name = "ice_fuel_percent",
        label = is_zh and "冰块直接充能" or "Refuel With Ice",
        hover = is_zh and "允许手持冰块点击雪球机补充燃料，每块冰恢复的燃料比例" or "Allow using Ice directly on Flingomatics to restore fuel.",
        options = {
            { description = is_zh and "关闭" or "Disabled", data = 0 },
            { description = is_zh and "每块 5% (20 块满油)" or "5% per Ice (20 to Full)", data = 0.05 },
            { description = is_zh and "每块 10% (默认 · 10 块满油)" or "10% per Ice (Default)", data = 0.10 },
            { description = is_zh and "每块 20% (5 块满油)" or "20% per Ice (5 to Full)", data = 0.20 },
        },
        default = 0.10,
    },
    {
        name = "irrigate_amount",
        label = is_zh and "自动灌溉农田" or "Auto Irrigate Farms",
        hover = is_zh and "范围内种有作物的农田地块变干（湿度归零）时，按每发补水量连续发射雪球直至灌满 100（浇水壶每次 25）" or "When a farm tile with crops in range dries out, keep flinging snowballs at it until soil moisture is refilled to 100 (Watering Can = 25).",
        options = {
            { description = is_zh and "关闭 (默认)" or "Disabled (Default)", data = 0 },
            { description = is_zh and "每发 +25 (同浇水壶 · 连发 4 次灌满)" or "+25 per Shot (4 Shots to Fill)", data = 25 },
            { description = is_zh and "每发 +50 (推荐 · 连发 2 次灌满)" or "+50 per Shot (Recommended · 2 Shots)", data = 50 },
            { description = is_zh and "每发 +100 (1 次灌满)" or "+100 per Shot (1 Shot)", data = 100 },
        },
        default = 0,
    },
    {
        name = "inspect_status",
        label = is_zh and "悬停/检视显示状态与燃料" or "Show Status On Hover & Inspect",
        hover = is_zh and "鼠标悬停或检查雪球机时显示当前工作模式、雨雪蓄能状态与剩余燃料百分比" or "Show current operating mode, rain/snow fueling state, and fuel percentage on hover and inspect.",
        options = {
            { description = is_zh and "开启 (默认推荐)" or "Enabled (Default)", data = true },
            { description = is_zh and "关闭" or "Disabled", data = false },
        },
        default = true,
    },
}
