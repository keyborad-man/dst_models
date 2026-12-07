# DST Mods Collection

《饥荒联机版》（Don't Starve Together）实用模组合集，收录了以下 3 个独立模组的完整源码与资源。

## 模组一览

| 模组目录 | 模组名称 | 类型 | 版本 | 简介 |
| :--- | :--- | :---: | :---: | :--- |
| [`auto_attack_cancel`](./auto_attack_cancel/) | 自动走A · 取消后摇 (Auto Attack Cancel) | 客户端模组 | `1.1.0` | 按住触发键自动攻击并原地微步取消后摇，支持游戏内设置面板与拳击桩 DPS 对比 |
| [`craft_pot_plus`](./craft_pot_plus/) | 智能餐锅·增强版 (Craft Pot Plus) | 服务器模组（双端） | `1.0.0` | 基于 Craft Pot 深度优化，服务端权威同步预测各类 Mod 料理与自定义烹饪锅 |
| [`smart_firesuppressor`](./smart_firesuppressor/) | 智能雪球机 (Smart Flingomatic) | 服务器模组（双端） | `1.2.0` | 增强原版雪球机：雨雪自动蓄能、极低功耗智能待机、忽略玩家火源、范围扩展与农田自动灌溉 |

## 模组简介

### 1. 自动走A · 取消后摇 (`auto_attack_cancel`)
- **纯客户端生效**：无需服务器安装，进入任意房间均可启用。
- **精准出伤帧 & 防漂移**：按原版状态机适配近战、远程、旺达怀表、骑牛、伍迪变身及 Mod 武器，默认闭环往返微步防止越走越远，兼容开/关延迟补偿。
- **游戏内调参 & 测试统计**：默认按 `O` 打开配置面板即时修改并保存，支持在本地主机/管理员模式召唤拳击桩实时对比普通攻击与自动走A 的攻速和 DPS。
- 详细说明见 [`auto_attack_cancel/README.md`](./auto_attack_cancel/README.md)。

### 2. 智能餐锅·增强版 (`craft_pot_plus`)
- **服务端权威预测**：进入世界后同步服务端完整食材与菜谱元数据，满格由服务端权威计算预测结果，全面兼容大型内容 Mod 专属料理。
- **配方解析修复 & 多锅具适配**：修复原版配方反推 Bug、不再静默丢弃复杂动态菜谱，自动识别各类 Mod 烹饪锅与非 4 格锅具。
- **视觉与易用性增强**：缺失图标自动兜底、满格多候选显示权重概率、中英文自适应并联动官方烹饪指南。
- 详细说明见 [`craft_pot_plus/README.md`](./craft_pot_plus/README.md)。

### 3. 智能雪球机 (`smart_firesuppressor`)
- **雨雪自动蓄能 & 智能待机**：雨雪天气按降水强度自动补充燃料（避开树冠、防雨罩与洞穴酸雨），平时低功耗静音待机、侦测火情立即满速灭火。
- **冰块充能 & 忽略玩家火源**：支持手持冰块直接填充燃料，默认不熄灭营火、火坑等人工火源。
- **范围扩展 & 自动灌溉**：支持 `1.0x ~ 3.0x` 覆盖半径与双端蓝圈预览，可选开启农田自动灌溉功能，支持现有存档无缝启用。
- 详细说明见 [`smart_firesuppressor/README.md`](./smart_firesuppressor/README.md)。

## 安装与使用

1. 克隆本仓库或直接下载源码压缩包：
   ```bash
   git clone https://github.com/keyborad-man/dst_models.git
   ```
2. 将需要使用的模组子目录（`auto_attack_cancel`、`craft_pot_plus`、`smart_firesuppressor`）复制到《饥荒联机版》游戏安装目录下的 `mods` 文件夹中。
3. 启动游戏，在「模组」界面启用对应模组：
   - **客户端模组**：勾选启用 `自动走A · 取消后摇 (Auto Attack Cancel)`。
   - **服务器模组**：创建或管理世界时勾选启用 `智能餐锅·增强版 (Craft Pot Plus)`、`智能雪球机 (Smart Flingomatic)`。
   - 启用 `Craft Pot Plus` 前，请先在客户端模组中关闭原版 Craft Pot（`727774324`），避免界面重叠。

## 目录结构

```text
dst_models/
├── auto_attack_cancel/      # 自动走A · 取消后摇（客户端模组）
├── craft_pot_plus/          # 智能餐锅·增强版（服务器双端模组）
├── smart_firesuppressor/    # 智能雪球机（服务器双端模组）
├── .gitignore
└── README.md
```
