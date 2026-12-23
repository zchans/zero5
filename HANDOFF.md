# 当前开发交接

## 2026-12-23T20:27:37Z | ED13 | Gemini | 已完成

**机关、危险区与道具模块已完成并通过回归（分支 `agent/Gemini-ED13-9fad53f5`，待主 Agent 审核合入 main）。** 映射规则见[机关与道具说明](tools/level/PROPS.md)，原创双房样例见 [levels/props_lab.tmj](levels/props_lab.tmj)。

- **开始时间**　2026-12-23T19:47:31Z
- **基线**　`agent/Gemini-ED13-9fad53f5`（领取提交 `9fad53f553fe82bca5ca9a8ae849c4844280659a`）
- **改动**　通过 [props.json](tools/level/modules/props.json) 新增 5 种地形（`ladder`、`belt_left`、`belt_right`、`spikes`、`pit`，配 [props.tsj](levels/props.tsj)/[props.png](levels/props.png)）与 10 种交互对象（`ladder`、`conveyor`、`moving_platform`、`hazard_area`、`pickup`、`breakable`、`polarity_switch`、`polarity_anchor`、`terminal`、`checkpoint`），运行时由 [level_props.gd](prototype/scripts/runtime/level_props.gd) 承载，Tiled 扩展见 [props.js](tools/tiled/props.js)。`ELEMENTS.md` 可编辑项增至 34 项。检查点与持久拾取/破箱/极性状态写入隔离存档 `user://level_props/`，绝不修改正式 `user://checkpoint.json`；未过检查点重试回滚临时拾取，切区清空上区状态。
- **验证**　`level_props_test.gd` 四档帧率（30/60/120/144 FPS）均 64 项检查 0 失败且 `trace=707548432` 一致；`level_loader_test.gd` 632/632；`factory_new_zone_test.gd` 四档 368/368（`trace=357617316`）；`cloud_smoke.sh` 全部通过；隔离 `XDG_DATA_HOME` 运行 `run_foundation_tests.sh` 58 passed, 0 failed；`build_playtest.sh check` 双包及三反例通过；`test_level_props.py` 4/4（含 Node.js 沙箱测 `props.js`）与 `test_level_catalog.py` 10/10 通过。全套 `tools/tests` 324 项中 321 项通过，3 项 `test_level_assistant.Stopping` 在本机 Python 3.12.16 报既有 `flush of closed file`（与 ED13 无关）。
- **遗留**　本机无 Tiled 1.12.x，真 Tiled 桌面交互与面板排布待实机复测；旧场景专属硬编码危险/灯塔仍标待接入。
- **额度**　未知，平台未提供可信剩余额度，按不足处理，推送核验后暂停。
- **下一步**　主 Agent 核验并整合 `agent/Gemini-ED13-9fad53f5` 后，可按队列继续 ED15、ED17，或在 ED11 合入后接 ED14。ED11（Claude）、REF01（Antigravity）与主线 AS01（Codex）仍在进行。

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
