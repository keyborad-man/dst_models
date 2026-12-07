local is_zh = (locale == "zh" or locale == "zhr" or locale == "zht")

name = "智能餐锅·增强版 (Craft Pot Plus)"
author = "键盘侠"
version = "1.0.0"

description = is_zh and
    "【饥荒联机版 · 双端智能餐锅增强版】\n" ..
    "基于经典模组 Craft Pot (727774324，原作者 IvanX) 深度优化，彻底解决原版无法预测各类大型 Mod 专属料理的问题！\n\n" ..
    "★ 核心特性：\n" ..
    "1. 服务端权威预测与数据同步：自动同步服务端全部 Mod 食材与菜谱，放满食材 100% 精准预测所有 Mod 专属料理（兼容棱镜、能力勋章、永不妥协、神话书说、海难/岛屿冒险等）。\n" ..
    "2. 修复配方解析器 & 永不丢弃复杂菜谱：修复原版算术报错与空锅具名 Bug，复杂/动态 Mod 菜谱不再被静默丢弃。\n" ..
    "3. 自动识别 Mod 烹饪锅与非 4 格大锅：自动适配各类自定义烹饪锅与格数（自动排除便携香料站），并兼容原版 AddCookingPot 接口。\n" ..
    "4. 贴图兜底 & 实用增强：支持 cookbook_atlas 与未知标签文字徽章兜底、满格多候选权重概率显示、中英文自适应，以及「锁定未烹饪」联动官方烹饪指南。\n\n" ..
    "★ 使用提醒：\n" ..
    "• 本模组为【服务器模组】（需房主/服务器启用，所有客户端自动下载）。\n" ..
    "• 启用本模组前，请在客户端模组中关闭原版 Craft Pot (727774324)，避免两个界面重叠。"
    or
    "[Don't Starve Together · Server/Client Enhanced Craft Pot]\n" ..
    "Built upon the classic Craft Pot (Workshop ID 727774324 by IvanX), deeply redesigned to support modded ingredients, modded exclusive dishes, and custom cookpots.\n\n" ..
    "Key Features:\n" ..
    "1. Server-Authoritative Sync & Prediction: Syncs full server-side modded ingredients and recipes so full-pot predictions are 100% accurate for all modded dishes (Legion, Functional Medal, Uncompromising Mode, Myth Words, Island Adventures, etc.).\n" ..
    "2. Fixed Recipe Parser & Zero Dropped Recipes: Fixes original arithmetic/cooker-name bugs and never drops complex or dynamic modded recipes.\n" ..
    "3. Auto-Detected Modded Cookpots & Slot Counts: Works with custom cookpots and non-4-slot pots automatically (excluding spicer stations) while keeping the AddCookingPot API.\n" ..
    "4. Polished Visuals & QoL: Icon/tag fallbacks with automatic 64x64 scaling, weight-based cook chance display for tied candidates, ZH/EN localization, and DST Cookbook unlock sync.\n\n" ..
    "Notes:\n" ..
    "- This is a Server Mod (all_clients_require_mod = true).\n" ..
    "- Please disable the original client-only Craft Pot (727774324) to avoid overlapping UIs."

-- Load after content mods so all modded ingredients, recipes, and cookpots are registered
priority = -10000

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

-- Server/client mod so server can sync authoritative modded cooking data and predictions
all_clients_require_mod = true
client_only_mod = false

server_filter_tags = {"craftpot", "cooking"}

configuration_options =
{
    {
        name = "lock_uncooked",
        label = is_zh and "锁定未烹饪料理" or "Lock Uncooked",
        hover = is_zh and "开启后未制作过的料理会显示为锁定状态（自动同步官方烹饪指南）" or "Lock dishes until cooked at least once (syncs with DST Cookbook).",
        options =
        {
            {description = is_zh and "关闭" or "Off", data = false},
            {description = is_zh and "开启" or "On", data = true},
        },
        default = false
    },
    {
        name = "invert_controller",
        label = is_zh and "反转手柄滚动方向" or "Invert Controller",
        hover = is_zh and "反转手柄浏览食谱列表的上下滚动方向" or "Invert controller scroll direction for the recipe list.",
        options =
        {
            {description = is_zh and "关闭" or "Off", data = false},
            {description = is_zh and "开启" or "On", data = true},
        },
        default = false
    },
    {
        name = "has_popup",
        label = is_zh and "配方详情弹窗" or "Ingredient Popup",
        hover = is_zh and "鼠标悬停料理图标时显示所需食材、限制条件与三围属性" or "Show ingredient requirements, limits, and stats on hover.",
        options =
        {
            {description = is_zh and "显示" or "Show", data = true},
            {description = is_zh and "隐藏" or "Hide", data = false},
        },
        default = true
    },
    {
        name = "show_chance",
        label = is_zh and "显示多候选产出概率" or "Show Cook Chance",
        hover = is_zh and "放满食材命中多个同优先级料理时，显示各料理的权重产出概率" or "Display weight-based probabilities when multiple top-priority dishes match.",
        options =
        {
            {description = is_zh and "显示" or "Show", data = true},
            {description = is_zh and "隐藏" or "Hide", data = false},
        },
        default = true
    },
}
