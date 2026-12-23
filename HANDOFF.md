# 当前开发交接

## 2026-12-23T04:52:28Z | UI02 | Antigravity | 已完成

**装备页已改为 RMZ3 原作 7 槽位左右双列电路连线排布，并完整实现头/胸/脚三部位装甲芯片系统（菜单选择、持久化、原作图标与实机玩法效果）。** 默认全为标准装甲（`none`），所有既有 30/60/120/144 FPS 回放摘要保持逐帧一致；基线为 `main 56306ec`（含 Claude 已合入的 ED05 与进行中的 ED06 占位）。

- **三部位装甲目录与持久化**：新增 [armor_chips.gd](prototype/scripts/runtime/armor_chips.gd) 定义头部 5 项（标准/速蓄/自蓄/自回/磁吸）、胸部 5 项（标准/耐热/抗水/磁场/稳固）、脚部 6 项（标准/疾风/壁跃/二段/涉水/锚甲）；[game_settings.gd](prototype/scripts/game_settings.gd) 在 `user://settings.cfg` 的 `[armor]` 段持久化 `head`/`body`/`foot` 并发出 `armor_changed` 信号。
- **实机玩法生效**：[player.gd](prototype/scripts/player.gd) 与 [pickup.gd](prototype/scripts/pickup.gd) 接入全部芯片实机效果（速蓄 26/78 帧、自动蓄力、站立自动回血、48 px 掉落磁吸、耐热/抗水/磁场减伤与无敌延长、稳固半击退、疾风 +20% 跑速、壁跃强化、空中二段跳、涉水满机动、防滑锚甲半墙滑），默认 `none` 时零改动。
- **原作双列电路装备页与芯片弹窗**：[settings_menu.gd](prototype/scripts/settings_menu.gd) 将装备页重构为左列（主武器/副武器/装备方案）与右列（头部/胸部/脚部装甲）双向青色电路连线 + 底部居中「继续游戏」的 7 槽位排布，支持完整二维方向键/手柄/鼠标交互，并保留 ED05 的 `leave` 试玩返回钩子；新增 8-Tick 展开的头/胸/脚芯片选择弹窗与底部实时效果说明。[initial_menu.gd](prototype/scripts/initial_menu.gd) 右侧简报卡同步展示当前头/胸/脚三部位装甲图标；[archive_data.gd](prototype/scripts/runtime/archive_data.gd) 新增手册 `M-04` 说明。
- **原作芯片图标与双包隔离**：[rmz_menu_art.gd](prototype/scripts/runtime/rmz_menu_art.gd) 惰性静态缓存本地 `rmz3_menu/metasprites/chip_icon/` 16 枚 16×16 图标并配齐便携包像素回退与电路连线绘制；[build_playtest_pack.gd](tools/build_playtest_pack.gd) 仅向 `local` 包收录 `chip_icon`。
- **验证**：`bash tools/build_playtest.sh check`（local 3107 项、portable 156 项与 3 份误打包反例）、`bash tools/cloud_smoke.sh`（30 项，所有四档回放摘要不变）、隔离存档 `bash tools/run_foundation_tests.sh`（56 项通过、0 失败，含扩展后的 `menu_ui_upgrade_test.gd` 98 项断言）全部通过，并经 Xvfb 截取 6 张新版界面图逐张核查。
- **遗留**：实机手柄、实体显卡与 Windows 桌面实测未做，未重建预构建构建包。
- **额度**：未知，按不足处理，推送核验后暂停。队列中 `ED06` 由 Claude 持有、`REF01` 仍在进行中，可并行推进 `ED07` 或待 `ED06` 合入后继续编辑器后续任务。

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
