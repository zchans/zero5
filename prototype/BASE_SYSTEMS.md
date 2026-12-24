# 基础系统验收与开发入口

更新日期：2026-10-25。当前工作副本：`/root/workspace/rockman_zero5_fangame`。

## 本轮范围

本轮完成可独立试玩、可继续接入关卡的基础层：Zero 的移动与剑枪战斗、通用场景物件、中文菜单、设置保存、检查点保存与恢复。Ferric 的三房间流程和旧动作训练场保留；新增的交互训练场用于组件验收，不是新主线关卡。

这不等同于完成整款 Zero 5。八关、正式 Boss、剧情、任务结算、成长与解锁体系（Rod/Shield、EX 技能、芯片、电子精灵等）仍属于后续玩法/内容系统；当前菜单没有用未实现的日版图标伪装这些功能。

## 从哪里开始试玩

在项目根目录执行 `./prototype/run_prototype.sh`，进入中文标题菜单。

- **动作训练**：旧四屏测试房，验证跑跳、墙跳、冲刺与剑枪战斗。
- **场景交互训练**：依次体验终端、梯子与单向平台、补给箱、检查点、水区、移动平台、尖刺与回程传送站。
- **Ferric 示例关卡**：已有三房间原型。
- **继续游戏**：读取最后保存的检查点；没有有效存档时禁用。右侧简报卡同步显示存档关卡、P 罐余量与当前装备方案。
- **资料档案**：查阅行动手册、世界档案、任务简报与通讯记录（含已交互的场内终端归档）。
- **设置**：标题中只提供操作、系统、声音三页。

默认操作：方向键移动，Z 跳跃，C 冲刺，X 光剑，S 爆破枪，Q 切换装备方案，Esc/Enter 暂停。上键交互、抓梯；下键下梯；**下 + 跳**穿过单向平台。梯上不按上键时按跳跃脱离。X/S 长按蓄力，松开释放。R 检查点重试。F1/F2 在原有训练场分别显示调试信息、碰撞箱。

菜单：方向键移动，Z/空格/Enter 确认，Esc 返回，Q/E 翻页；亦支持鼠标悬停、左键确认/滑块定位、右键返回与滚轮滚动（鼠标静止时不抢占键盘/手柄光标）。手柄支持 D-pad/左摇杆、A 确认、B 返回、LB/RB 翻页，Start 暂停。键盘绑定可修改，冲突时自动交换；保留 Esc 与标准 UI 导航作为返回路径。提示文字随绑定和当前设备变化，见[按键提示对照表](INPUT_PROMPTS.md)。

蓄力按攻击键的持续按住状态计时：跑动挥剑切换冲刺、跳跃，以及空中挥剑落地/贴墙，都保留已累计蓄力；在上一击尚未结束时重新长按也能蓄力。剑、枪分别计时，40 Tick 半蓄力、120 Tick 满蓄力，松开释放。受伤仍中断当前攻击和蓄力，但恢复后只要按键仍按住便自动重新计时，不需要松开再按。死亡、换装和菜单确认的输入保护仍保留。

## 完整度检查

| 部分 | 当前能力 | 验收依据 |
| --- | --- | --- |
| 地面移动 | 原作起步、跑速、短跳、跳跃、冲刺、冲跳、离台重力、冲刺转向、数字式摇杆输入 | feel_smoke_test、foundation_test |
| 墙面与窄通道 | 墙滑、普通/冲刺墙跳、转身动画、低通道身形恢复检查 | wall_motion_test、feel_lab_layout_test |
| 梯子 | 对齐、进入/登顶动作、每帧 2px、松手停帧、跳离、梯上剑枪和蓄力动作 | foundation_test；DM007/013/029/102 |
| 战斗 | 剑三连、移动/空中/墙面/梯子动作、枪弹与蓄力、枪口、逐 Tick 多矩形剑判定 | combat_charge_test、saber_walk_test、saber_effect_resource_test 等 |
| 伤害与重生 | 受伤禁止起手、无敌到期后的持续接触伤害、死亡反馈、深坑强制死亡、检查点场景重建 | foundation_test、checkpoint_restore_test |
| 平台与危险区 | 单向平台穿降、移动平台承载、水中半重力/落速、持续伤害、尖刺、深坑 | foundation_test |
| 通用物件 | 箱子可被剑枪破坏、生命补给、满血溢出存储能罐、门防夹人、终端对话与自动归档、传送 | foundation_test、gameplay_components_test、menu_ui_upgrade_test |
| 菜单 | RMZ3 像素画风中文标题、暂停五页（原作 7 槽位双列电路装备与头/胸/脚三部位装甲芯片、补给与 P 罐、操作、系统、声音）、游戏内资料阅读器、全关卡暂停接入与鼠标/手柄光标交互 | initial_menu_test、settings_menu_test、rmz3_menu_contract_test、menu_ui_upgrade_test |
| 设置/进度 | 装备、头/胸/脚装甲芯片、键位、音量、全屏设置持久化；原子写入检查点；校验损坏存档；继续游戏 | game_settings_test、checkpoint_restore_test、foundation_test、menu_ui_upgrade_test |

## 与原作接近到什么程度

已落实的明确数值：起步 0.5px/Tick、跑速 2px/Tick、冲刺 3.5px/Tick 持续 29 Tick、正常跳初速 -5px/Tick、墙跳 -4.75px/Tick、重力 0.25px/Tick²、最大落速 7px/Tick、墙滑 1.5px/Tick。普通跳初始化及其后 3 Tick 构成原作四次早期冲跳检查机会，窗口外不能自由空中冲刺。普通地面冲刺可转向，再次按下 Dash 不额外等待原型原先的 6 Tick 冷却。

新增梯子使用已有原作动作库的进入、攀爬、登顶、攻击姿势；DM102 刀光与碰撞取自本地 RMZ3 来源。水中重力、最大落速、墙滑速度减半。手柄摇杆越过死区后按数字输入移动，避免产生原作没有的任意慢走。

仍需区分：Godot 的碰撞解算不是原版 GBA 固定点碰撞器。原有剑枪动作调度、普通 Buster 10 Tick 冷却、部分伤害/Hitstop 与受击无敌属于当前实现，不能把自动测试通过解释成 ROM 逐帧完全一致。空中长按剑保持剑刃沿用项目已有的操作设计，与原作按下方向维持的映射不同。音效为新生成的简短反馈音，不是原作音源。当前完成的是接近原作的基础操作体系，没有声称完成全原版逐状态复刻。

## 存档规则

设置：`user://settings.cfg`，格式版本 4，兼容旧版键位字段。版本 3 及以前的文件若仍是旧默认键位（A/D、空格、J/I），读取时换成新默认。改过任何一个键的文件整套保留，想用新键位可在「操作」页恢复默认。

进度：`user://checkpoint.json`，采用同目录临时文件写完后重命名，读取时检查场景白名单、坐标、资源数值和世界状态类型。

开始一个训练/示例场景会建立该场景的初始检查点；触碰检查点自动保存。补给页也可保存。保存的是安全检查点及该检查点的机关/敌人进度，不是当前任意空中位置。死亡和菜单重试会重建整个场景，从检查点恢复；储能罐保留当前余量。标题“继续游戏”恢复磁盘中最后一次保存的进度。当前是一个自动存档槽。

## 后续关卡可以直接复用的组件

`scenes/components/` 提供可在 Godot 编辑器中实例化的场景：

| 场景 | 常用属性 / 接口 |
| --- | --- |
| ladder.tscn | height / width；梯子顶端为节点原点 |
| one_way_platform.tscn | platform_size；下 + 跳穿降 |
| moving_platform.tscn | platform_size / travel / speed |
| environment_area.tscn | WATER、DAMAGE、SPIKES、VOID；area_size / damage |
| pickup.tscn | HEALTH / CRYSTAL、amount；水晶为计数接口，尚无消费系统 |
| breakable.tscn | hp / drop_health；broken 信号 |
| interaction_terminal.tscn | title / message；每三行一页；teleport / destination；确认传送、Esc 或 B 取消。message 可用 {confirm}、{cancel}、{up}、{down}、{jump} 代入当前按键 |
| checkpoint.tscn | spawn_offset；activated 信号 |
| room_door.tscn | door_size / starts_open；open_door / close_door；门口有人则延迟关闭 |

新场景需设置玩家 `fall_limit_y`；默认 240px。用 `SessionService.register_stage` 注册场景，扩展 `SCENES` 白名单，按需实现 `capture_progress` / `restore_progress` 保存场景状态。`interaction_lab.gd` 是小型接入示例；`ferric_slice.gd` 展示机关与敌人进度恢复。退出游戏调用 `SoundService.quit_game()`，它会等声音释放后再退出，见[音频释放](AUDIO_RELEASE.md)。

## 验证

最终回归：**25 项测试通过，0 项失败**；运行日志未发现脚本或引擎 ERROR。已检查中文标题、全部暂停页、交互训练和梯上动作截图。

项目根目录执行：

```bash
./tools/run_foundation_tests.sh
```

运行器逐一执行所有 `*test.gd`，同时检查退出码与脚本/引擎 ERROR，防止 GDScript 异常后测试脚本仍打印 PASS。日志默认保存到 `/tmp/zero5-foundation-tests/`。

画面检查：

```bash
./prototype/run_prototype.sh --script res://tests/capture_foundation.gd
```

输出 `screenshots/foundation/`，包括标题、中文设置、交互场景、梯上动作和全部暂停页。

菜单转场由 60Hz 物理时钟推进，关闭后在渲染处理阶段恢复世界，避开 Godot 2D 在物理/延迟回调中解除暂停时的队列问题：[Godot issue #122378](https://github.com/godotengine/godot/issues/122378)。

新梯子刀光可用 `tools/build_ladder_effects.gd` 从本地 `sprites/dynamic/weapon/saber_102` 重建；不改变原有 11 组刀光资源的清单。
