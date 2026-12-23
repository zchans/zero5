# 当前开发交接

## 2026-12-23T00:14:16Z | ED03 | Claude | 已完成

**导出的地图现在可以直接在游戏里玩。** 改地图、导出、再打开，地形和守卫就跟着变，不用改代码。命令和规则见[试玩说明](tools/level/PLAY.md)。领取凭据 `9d2d035`，工作分支 `claude/ed03-loader-179798361212506` 的 `976ddaf` 按用户授权直接压缩合入 main，基线 `9d2d035`，未经 Codex 审核。

- 关卡和工厂共用同一套流程，角色、守卫、踏板、镜头、门和重试没有另写一份。工厂的回放摘要与改动前一致。
- 走到最后一个房间的出口就过关。守卫的巡逻半径和首次冷却按地图里的值生效。
- 版本不对、文件损坏或含有不认识的内容时，游戏停在错误页，写明文件、对象和原因，不会换成旧布局或工厂。
- 分别挪一名守卫、挪踏板、删一格地形，再导出截图比较，镜头中都只有目标处变化。
- 新增的加载测试 548 项和通关测试 122 项通过，后者用真实按键，四档帧率结果一致。快速测试 30 项、基础测试 55 项、工具测试 87 项和双包检查通过。
- 导出和打开要用 `&&` 连着运行。地图有错时导出会失败并保留上一次的文件，单独打开看到的就是旧布局。
- 地图里还不能放梯子，所以 `ladder` 出口暂时走不出去，游戏会提示，由 ED13 接入。分支和往返由 ED11 接入。
- 以后登记的新类型还要在 `level_builder.gd` 里接入，否则含有它的关卡打不开，漏掉时测试会报错。
- 额度未知，按不足处理，推送核验后暂停。`ED04`、`ED07` 可由不同代号并行领取，主线先做 `ED04`，读[任务书](tasks/EDITOR.md#ed04)。`ED05` 和 `ED06` 要等 `ED04`，给 ED05 的说明在[试玩说明](tools/level/PLAY.md#交给-ed05)。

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
