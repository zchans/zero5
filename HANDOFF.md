# 当前开发交接

## 2026-12-23T00:25:30Z | UI01 | Antigravity | 已完成

**开始页面、游戏内暂停菜单、通讯终端与游戏内资料阅读器已统一升级为 RMZ3 像素画风，并补齐光标/鼠标交互与全关卡暂停接入。** 本地构建按需复用 `assets_local/rmz3_menu/` 的武器图标、动态四角括号光标切片与 Zero 头像区域（不含烘焙日文），便携包自动回退为同配色像素绘制并继续通过双包隔离检查。基线为 `main 88a81bd`（含 Claude 已合入的 ED02/ED03 与进行中的 ED04 占位）。

- **共享 RMZ3 像素 UI 与素材层**：[ui_style.gd](prototype/scripts/ui_style.gd) 新增蓝图网格、金属铆钉外框与斜角 L/R 页签、青色倒角面板、阴影文字、分段计量条、键帽与滚动条原语；[rmz_menu_art.gd](prototype/scripts/runtime/rmz_menu_art.gd) 惰性静态缓存本地原作素材并按行高自适应裁切 9 宫格四角光标，避免矮行碰边和切场对象增长。
- **游戏内材料阅读**：新增 [archive_data.gd](prototype/scripts/runtime/archive_data.gd)（行动手册、世界档案、任务简报、通讯记录 4 类共 13 份中文材料，支持动态键位替换与未读追踪）与 [archive_reader.gd](prototype/scripts/runtime/archive_reader.gd)（秘密磁盘风格双栏列表 + 全屏分页阅读器）；[interaction_terminal.gd](prototype/scripts/interaction_terminal.gd) 同步为青色倒角样式并在交互时自动归档至通讯记录。
- **开始页面与暂停菜单**：[initial_menu.gd](prototype/scripts/initial_menu.gd) 新增滚动菜单与「资料档案」入口、全项动态右侧简报卡（Zero 头像、当前方案与主副武器、存档/P 罐余量、未读资料数）及鼠标/滚轮支持；[settings_menu.gd](prototype/scripts/settings_menu.gd) 补齐真正的 16-Tick 水平滑动翻页与 8-Tick 武器选择器展开动画，修复装备页/系统页左右键交互，补全 P 罐与生命实时计量条、补给页内嵌资料阅读入口、可读键帽与 20 格音量滑块。
- **全关卡暂停接入**：[repair_lab.gd](prototype/scripts/repair_lab.gd) 与 [skyway.gd](prototype/scripts/skyway.gd) 已接入 `SettingsMenu`，游戏内按暂停打开完整菜单（结算界面仍保留原有重开/返回标题操作），且不修改 `SessionService` 存档状态，同时保留 ED03 的顶栏截短。
- **验证**：变基前通过 `bash tools/build_playtest.sh check`、`bash tools/cloud_smoke.sh`（28 项）与隔离存档 `run_foundation_tests.sh`（54 项，含新增 `menu_ui_upgrade_test.gd` 46 项断言）并经 Xvfb 截取 13 张实拍图核查；变基至 `88a81bd` 后复跑 `level_loader_test`、`level_play_test`、`repair_lab_test`、`menu_ui_upgrade_test`、`input_prompts_test`、`audio_release_test` 与 `bash tools/build_playtest.sh check` 全部通过。
- **遗留**：实机手柄、实体显卡与 Windows 桌面视觉/听感未测，未重建预构建构建包。
- **额度**：未知，按不足处理，推送核验后暂停。队列中 `ED04` 由 Claude 持有、`REF01` 仍在进行中；若需继续编辑器主线可待 `ED04` 合入或并行领取 `ED07`。

## GitHub 进度

目标仓库为 [zchans/zero5](https://github.com/zchans/zero5/tree/main)，主分支 main。当前交接所在提交用 `git log -1 --oneline -- HANDOFF.md` 查看。

| 提交 | 已交付 | 验证证据 |
| --- | --- | --- |
| [6e89e35](https://github.com/zchans/zero5/commit/6e89e35) | 物理阶段、输入、布局验收、海堤接力、工厂初版 | runtime_order_test、layout_test、skyway_test |
| [24f368e](https://github.com/zchans/zero5/commit/24f368e) | 工厂 51 张前景屏、15 区、8 名守卫、首领、结算及分区重试 | repair_lab_test 连续通关，另测掉坑恢复 |
| [c668e7c](https://github.com/zchans/zero5/commit/c668e7c) | README 协作入口、任务表、交接、额度与 Git 检查工具 | 文档链接和表格检查，干净同步、未提交及额度判定分支检查 |
| [02647bc](https://github.com/zchans/zero5/commit/02647bc) | Claude 的 [QA03 重试检查](prototype/FACTORY_RETRY_AUDIT.md) 已审核合入 | 15 区、123 次重试、679 项断言，四档摘要 470065064 |
| [84de60b](https://github.com/zchans/zero5/commit/84de60b) | QA04 [双包隔离检查](CLOUD_START.md) | 本地包可进工厂，便携包可进磁轨熔炉，三份误打包反例被拒绝 |

[ART03 门过场审核](prototype/FACTORY_PASSAGES.md#art03-审核复测)在 Linux Godot 4.7 验证通过 17 项快速检查和 41 项基础测试。30、60、120、144 FPS 的通用物理回放均为 43 个采样，摘要 3333353905。QA04 重建并检查了两种 PCK，未发布构建或重建 Windows ZIP。

## 仍需处理

- 六处二维门已验证开门末帧按 R 取消切区，普通通道的同帧竞态仍待复现。AI04 高速带顶墙转向时单帧位移可达 0.93 px。
- 调色板 6 与 11 当前采用第 0 帧静态色。`PlttAnimData044` 和 `045` 的循环节奏尚未核实，驱动轮与泄压口使用独立的区域物理帧。
- ART02 顺带记录的范围外美术项（见 [角色透明边缘核对](prototype/FACTORY_SPRITE_EDGE_AUDIT.md)）：共享预烘焙库 `assets_local/rmz3_classic_enemies/`（`feel_lab.gd`、`ferric_slice.gd` 使用）因构建脚本未去索引 0 黑底留有黑框与躯干缺口；`rmz_classic_enemy.gd:151` 开火仍固定播放 `submotion 0` 而未串联 `1/2`；非工厂的 `foundry_boar.gd` 全局蓝键会误抠机身内部青蓝像素。
- `prototype/RUNTIME_AND_LAYOUT.md` 第 96 行仍让维护者修改 `ZONES`、`PADS` 和 `PATROLS`，现应改 `prototype/scripts/runtime/factory_zones.gd`。该文件由进行中的 REF01 占用，请在其收尾时更正。
- PERF01 的四条[优化建议](prototype/PERFORMANCE.md#可以优化的地方)尚未登记为任务。切区耗时来自软件渲染，实体显卡与 Windows 未测。
- AN03 的耗时来自软件渲染。默认窗口下 08 区 P95 为 16.36 ms，实机余量待测。
- HUD01 纵条中 B 标仍是原型固定值，首领入场充能时序未核实；便携包使用简化纵条。
- QA04 的内容检查以本机可读取的非空私有文件为准。裁剪、重编码等变体仍需人工审核，Windows 入口另测。
- 工厂可通关。房间顺序、守卫摆放、辅助踏板、首领逻辑、音乐等有项目适配，已找到静态刷点表，事件条件与检查点仍未核实，不能声明逐帧一致。详见 [还原范围](prototype/RUNTIME_AND_LAYOUT.md)。
- LV02 遗留一处擦边落地：08 区从中间长梯左跳，身体只搭上平台不足 0.5 px 时，镜头在落地后再移 28 px，见 [LV02 普查](prototype/FACTORY_JUMP_AUDIT.md#全区下落普查)。
- QA01 已覆盖守卫身高与同屏密度，AI04 已消除传送带越界警告。
- 真实声卡下的退出听感（[AUD01](prototype/AUDIO_RELEASE.md)）、手柄（按[对照表](prototype/INPUT_PROMPTS.md)逐行核对）和 Windows 源码启动也待实机验收。
- 快照里的预构建包可能早于当前代码。新克隆按 [启动说明](CLOUD_START.md) 恢复，选源码版「修理工厂 · 突入」。不要公开私有素材或构建。

## 接手与收尾

在仓库根目录执行。第一组用于接手和游戏回归，第二组用于推送后确认。

```bash
git status -sb
git fetch origin
git log -3 --oneline
bash tools/cloud_smoke.sh
```

```bash
python3 tools/agent_checkpoint.py --quota unknown
```

额度由执行者按平台读数传入。退出码 0 表示同步且报告额度充足，1 表示同步但暂停，2 表示工作区或远端需核查。授权、依赖与测试结果由执行者另行核实。
