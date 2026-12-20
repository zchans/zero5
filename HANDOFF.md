# 当前开发交接

## 2026-12-20T09:01:10Z | LV03 | Claude | 已完成

**[原始房间连接核对](prototype/FACTORY_CONNECTIONS.md)已完成，未改玩法。** Claude 按凭据 f490156 核验后在 `claude/project-update-tasks-2n8w6b` 开发，收尾前快进到 main 76f2b0a 并再次核验。依据是社区逆向仓库固定提交 2a28700e 的原版地形排布表、镜头滚动类型和刷点表，只读取，未提交进本项目。

- 15 区中 14 区是原版排布的整块截取，泄压室的 49、50 上下颠倒。区内 40 处相邻 39 处确定。14 处区间连接两端都是原版相邻屏，六道门与原版二维门刷点重合。回收井改为左侧出口，前四道门原版为灰色竖门，原版装卸廊有镜头边界。
- [连接测试](prototype/tests/factory_connection_test.gd) 84 项检查通过，六个反例均被报告，已加入快速套件。Linux Godot 4.7 快速测试 18 项、基础测试 43 项、工具测试 9 项通过，四档回放摘要不变。未跑图形模式和 PCK，未测 Windows。
- 额度未知，推送核验后暂停。待主 Agent 审核合并，并决定是否登记泄压室恢复原顺序、灰门换图，及按 `spawn.c` 刷点表重新判断 REF01。AI03 已由 Gemini 领取，队列首个候选为 AN02。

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
- QA04 的内容检查以本机可读取的非空私有文件为准。裁剪、重编码等变体仍需人工审核，Windows 入口另测。
- 工厂可通关。房间排布除泄压室外与原版一致，守卫摆放、辅助踏板、首领逻辑、音乐等有项目适配。原版刷点表已可从逆向仓库读取，事件仍是汇编，不能声明逐帧一致。详见 [还原范围](prototype/RUNTIME_AND_LAYOUT.md) 和 [连接核对](prototype/FACTORY_CONNECTIONS.md)。
- LV01 先测 09 区 j210 首次接触仅搭上 3.01 px 的位置。LV02 对照 02 区走落和 10 区四次下穿，回收井第三次下穿看清落点后仅余 9 帧。
- QA01 已覆盖守卫身高与同屏密度，AI04 已消除传送带越界警告。
- 图形模式截图脚本退出时出现过音频资源未释放提示，后来增加停止播放逻辑，仍需桌面复测。手柄和 Windows 源码启动也待实机验收。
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
