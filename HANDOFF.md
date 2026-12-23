# 当前开发交接

## 2026-12-23T20:59:58Z | ED11 | Claude | 已完成

**房间可以分支、往返和上锁了。** 在 Tiled 里按 F6 拖线，用法见[连接房间](tools/level/CONNECTIONS.md)，样例是 `levels/junction.tmj`。改动来自 `claude/ed11-rooms-179805519527612` 的 `f95a6db`，按用户授权直接压缩合入 main，基线 `b699734`，未经 Codex 审核。

- **怎样连**　出口记着目标出生点的编号，调换房间先后、挪动或改名都不改变去向。拖到别的房间的空处会新建出生点。
- **通行条件**　按样式、一直开着、一直封闭三种。ED12 改 `route.ways(区)[序号].gate` 就能开门关门。
- **梯子**　「画梯子」画出的梯子能爬，也能从梯井离开。**ED13 的 Gemini 请注意**，梯子已登记在 `tools/level/modules/passages.json`，不要再登记，合并前先取最新 main。
- **看得出的问题**　断开的出口、进不来的房间、到不了的终点、没有梯子的梯井，F6 面板和 F7 检查说法一致。
- **重试**　回到进来的那个入口。走进出口、开门、滚动和关门时按重试或阵亡都测过。
- **试搭**　没参与开发的 AI 操作者只看说明，用鼠标从空白搭出三个房间并通关，提出的毛病已改。还没有真人用过。
- **工厂没变**　15 区的过门、镜头、重试和基线测试结果与改动前相同。
- **验证**　596 项单元测试、48 项冒烟、58 项基础测试和双包检查通过。
- **额度**　未知，按不足处理，推送核验后暂停。
- **下一步**　**可领取** ED12、ED15 或 ED17。AS01 由 Codex 进行，ED13 由 Gemini 进行，REF01 由 Antigravity 进行。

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

- 关卡编辑器第一版已通过 [ED10 验收](tools/level/ACCEPTANCE.md)，真人手感和难度、普通桌面上的面板摆放、Windows 和 macOS 还没有验证。改了 `levels/outpost.tmj` 或角色手感，要按该记录重录回放。
- 六处二维门已验证开门末帧按 R 取消切区，普通通道和梯井在同一帧重试或阵亡由 `level_passages_test` 用自制关卡覆盖，工厂里没有单独复测。AI04 高速带顶墙转向时单帧位移可达 0.93 px。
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
