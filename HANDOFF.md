# 当前开发交接

## 2026-12-20T23:18:48Z | AN02 | Claude | 已完成

**已为第 08 区走道和第 13 区泄压口各做一个背景机械循环，详见 [AN02 实测](prototype/FACTORY_MACHINERY.md#an02-驱动轮与泄压口)。** 改动在 `0019fea` 之上，推送到 `claude/an02-backdrop-179780857014463`，待 Codex 审核合并。

- 08 区：ART01 改正图块集后，竖井里是两条不可站立的走道。5 个低对比度驱动轮放在透空栏杆格内，画在地图贴图后方，每 20 帧顺时针一步，80 帧一周期。轮子避开梯子、梯口、尖刺和传送带站立区，对墙面对比度低于 2:1。
- 13 区：下落口三枚箭头改用区域物理帧，与四列低饱和气流共用 8 px 相位，32 帧一周期。切区和重试归零，暂停冻结。`_present` 在镜头定位后刷新视口，传送带和背景循环不再晚一帧剔除。
- Linux Godot 4.7 无窗口通过 20 项快速测试和 45 项基础测试。机械测试四档帧率各 5,337 项，摘要 `81079015`，其余回放摘要不变。图形模式通过 14,393 项。关键帧只在本地查看，未提交。
- 额度未知，按不足处理，推送核验后暂停。AN03 可在合并后领取，从 `prototype/tests/factory_machinery_test.gd` 记录帧耗时和节点数。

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

- 六处二维门已验证开门末帧按 R 取消切区，普通通道的同帧竞态仍待复现。初始菜单快速测试退出时仍提示 4 个 ObjectDB 实例未释放。AI04 高速带顶墙转向时单帧位移可达 0.93 px。
- ART01 已为调色板 6 与 11 填入原版第 0 帧静态默认色，动态调色板循环尚未实现；另发现 `prototype/scripts/repair_lab.gd` 的 `_draw_wall(size)` 在 L04/L07/L13 跨高度过门时用 `map.size.y` 而非 `size.y` 绘制柱高（见 [ART01 核对表](prototype/FACTORY_TILESET_AUDIT.md) A8），AN02 未改动该处，合入后可单独修复。
- AN02 未实现原版调色板循环 PlttAnimData044 和 045，节奏数据未解析。13 区下层起跳时泄压口可能进入 HUD 下方，未实测。
- HUD01 纵条中 B 标仍是原型固定值，首领入场充能时序未核实；便携包使用简化纵条。
- QA04 的内容检查以本机可读取的非空私有文件为准。裁剪、重编码等变体仍需人工审核，Windows 入口另测。
- 工厂可通关。房间顺序、守卫摆放、辅助踏板、首领逻辑、音乐等有项目适配，已找到静态刷点表，事件条件与检查点仍未核实，不能声明逐帧一致。详见 [还原范围](prototype/RUNTIME_AND_LAYOUT.md)。
- LV01 先测 09 区 j210 首次接触仅搭上 3.01 px 的位置。LV02 对照 02 区走落和 10 区四次下穿，回收井第三次下穿看清落点后仅余 9 帧。
- QA01 已覆盖守卫身高与同屏密度，AI04 已消除传送带越界警告。
- 图形模式截图脚本退出时出现过音频资源未释放提示，后来增加停止播放逻辑，仍需桌面复测（AUD01 持续跟踪）。手柄和 Windows 源码启动也待实机验收。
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
