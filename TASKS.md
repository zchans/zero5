# Zero5 AI 任务总表

先读 [交接](HANDOFF.md) 和 [工作流程](AGENTS.md)。下表是建议排期。P0 保证可玩与可交接，P1 改进体验，P2 后续扩展。小、中、大仅表示相对工作量，大项先拆分。空缺负责人用「—」表示。普通领取请用[自动领取工具](AGENT_QUEUE.md)，只有远端确认后才开工。执行步骤见[分阶段计划](ROADMAP.md)，收尾记录见[工作日志](WORKLOG.md)。待领取仅表示无人占用，先核对依赖。路径默认相对 prototype/。最后一列记录最近一次收尾时间，DEV01–04 和 OPS01 为 Git 提交时间补录。后续每轮从 WORKLOG.md 标题复制结束时间，领取时保留上次交接时间。

| 编号 | 优先级 | 状态 | 负责人 | 方向与任务 | 入口 | 依赖 | 验收条件 | 规模 | 最后交接 UTC |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| DEV01 | P0 | 已完成 | Codex | 统一物理阶段和输入回放 | scripts/runtime/ | 无 | 四档帧率回放一致 | 大 | 2026-12-16T21:33:17Z |
| DEV02 | P0 | 已完成 | Codex | 海堤和熔炉布局检查 | tests/layout_test.gd | DEV01 | 密度、视野与落点检查通过 | 中 | 2026-12-16T21:33:17Z |
| DEV03 | P0 | 已完成 | Codex | 修理工厂可玩路线 | tests/repair_lab_test.gd | DEV01 | 15 区连续通关及掉坑重生 | 大 | 2026-12-17T00:57:19Z |
| DEV04 | P0 | 已完成 | Codex | 本地与便携包隔离 | ../tools/build_playtest_pack.gd | DEV03 | 本地可通关，便携无私有目录 | 中 | 2026-12-17T00:57:19Z |
| OPS01 | P0 | 已完成 | Codex | 交接流程与额度检查 | ../AGENTS.md | 无 | 记录三种判定，核验远端 | 小 | 2026-12-17T07:53:54Z |
| OPS03 | P0 | 已完成 | Codex | 任务分解、带时间的工作日志和交接检查 | ../AGENTS.md | OPS01 | 每项有步骤和产出，漏填交接时检查失败 | 中 | 2026-12-17T08:01:15Z |
| OPS04 | P0 | 已完成 | Codex | 公开仓库身份与归档检查 | ../AGENTS.md | OPS03 | 核对提交身份、历史链接和快照 | 中 | 2026-12-17T08:54:50Z |
| OPS05 | P0 | 已完成 | Codex | 自动选取与互斥领取 | ../tools/agent_task.py | OPS03、OPS04 | 跨克隆并发不重复、可核验和安全退回、只读可代领 | 中 | 2026-12-17T10:47:10Z |
| OPS06 | P1 | 已完成 | Codex | 工厂守卫任务书与交接 | ../tasks/AI01.md | OPS05 | 可从队列定位复现步骤、回归命令和交付要求，保留 AI01 供执行者领取 | 小 | 2026-12-19T10:02:02Z |
| QA01 | P0 | 已完成 | Codex | 工厂守卫高度与密度测试 | scripts/repair_lab.gd 中 PATROLS | DEV03 | 对每个巡逻区间检查站姿射线和 240 px 窗口，故意下移或堆叠能报区号 | 中 | 2026-12-17T10:31:54Z |
| QA02 | P0 | 已完成 | Codex | 工厂跑跳可视范围 | tests/repair_lab_test.gd | DEV03 | 记录每次起跳可见落点和净空，特殊梯口单列 | 中 | 2026-12-17T10:55:03Z |
| QA03 | P0 | 已完成 | Claude | 复活与关卡切换压力测试 | scenes/repair_lab.tscn | DEV03 | 各区重复死亡和手动重试，无重复角色、残留弹体或存档变化 | 中 | 2026-12-18T00:22:20Z |
| QA04 | P0 | 已完成 | Codex | 包体隔离自动检查 | ../tools/build_playtest.sh | DEV04 | 两种包在空目录启动，私有资源误入便携包时返回失败 | 小 | 2026-12-19T09:19:12Z |
| AI04 | P0 | 已完成 | Claude | 第 09 区传送带守卫越界 | scripts/rmz_classic_enemy.gd、tests/factory_conveyor_test.gd | QA01 | 出生点等待 20 秒、接近和重试后均不越界超过 1 px，玩家随带运动及通关正常 | 中 | 2026-12-17T14:56:53Z |
| AI01 | P1 | 已完成 | Codex | 守卫开火前重查视线 | scripts/factory_guard.gd [任务书](tasks/AI01.md)、scripts/rmz_classic_enemy.gd | QA01 | 遮挡或离屏取消射击，站姿可反击 | 中 | 2026-12-19T10:13:28Z |
| AI02 | P1 | 已完成 | Codex | 首领攻击预警和恢复窗口 | scripts/factory_hellbat.gd | DEV03 | 半血前后均可闪避，冲刺结束能近战反击 | 中 | 2026-12-19T17:45:22Z |
| AN01 | P1 | 已完成 | Codex | 地图动画一 · 传送带带面与滚轮 | scripts/repair_lab.gd 中 _draw_machinery [任务书](tasks/AN01.md)、scripts/runtime/factory_map.gd | AI04 | 双向带面按地面速度滚动，端点不越界，跨帧率一致，站立随带与下穿通过 | 中 | 2026-12-19T18:09:23Z |
| LV04 | P1 | 已完成 | Codex | 房间递进与门、通道衔接 | scripts/repair_lab.gd、scripts/runtime/factory_passage.gd | DEV03、QA03 | 14 处出入口成对，封锁、梯井和首领门可辨，通关与重试通过 | 中 | 2026-12-19T18:33:43Z |
| LV05 | P1 | 已完成 | Codex | 工厂二维门按原版动作与角色状态过门 | scripts/repair_lab.gd、scripts/runtime/factory_passage.gd、scripts/player.gd | LV04 | 依据已有原版数据校验开关门时序、过门控制交还与重试，标记未核实项 | 中 | 2026-12-19T19:21:59Z |
| ART03 | P1 | 已完成 | Claude | 修复过门画面错位与遮挡 | scripts/runtime/factory_passage.gd、scripts/runtime/factory_door_frames.gd | LV05 | 逐帧复核门扇、门牌、前景接缝与角色遮挡，保持原动作时序 | 中 | 2026-12-20T07:48:41Z |
| HUD01 | P1 | 已完成 | Codex | 恢复玩家与首领纵向血条 | scripts/repair_lab.gd、scripts/foundry.gd、scripts/skyway.gd、scripts/interaction_lab.gd、scripts/ferric_hud.gd、scripts/runtime/health_gauges.gd | DEV03 | 验证左右血条、武器标识、32 点换层、受伤及重试，缺图集时仍可读 | 中 | 2026-12-20T08:26:26Z |
| LV03 | P1 | 已完成 | Claude | 验证原始房间连接 | scripts/runtime/factory_map.gd [核对表](prototype/FACTORY_CONNECTIONS.md) | DEV03 | 逐个记录连接证据，区分确定、推断和改编 | 大 | 2026-12-20T09:01:10Z |
| AI03 | P1 | 已完成 | Gemini | 首领两阶段回归 | tests/repair_lab_test.gd、tests/factory_boss_regression_test.gd | AI02 | 覆盖散射、冲刺、重试及击败后停止伤害 | 中 | 2026-12-20T09:26:34Z |
| REV01 | P1 | 已完成 | Codex | 审核 LV03 和 AI03，修正门位校验与跨房间清弹 | tests/factory_connection_test.gd、scripts/factory_hellbat.gd、scripts/repair_lab.gd、tests/factory_boss_regression_test.gd | LV03、AI03 | 检出门脚错位及开口变窄，首领战仅释放当前房间弹体，回放与双包隔离通过 | 中 | 2026-12-20T21:24:02Z |
| AN02 | P1 | 已完成 | Claude | 地图动画二 · 工厂背景机械与泄压口 | scripts/repair_lab.gd 中 _draw 和 _draw_machinery [实测](prototype/FACTORY_MACHINERY.md#an02-驱动轮与泄压口) | AN01 | 08 区装配线和 13 区泄压口各完成一个循环，保留落点、危险物、敌弹和 HUD 可读性 | 中 | 2026-12-20T23:18:48Z |
| REV02 | P1 | 已完成 | Codex | 审核 AN02 与 ART01，修复跨高度过门背景，补查图块与调色板 | scripts/repair_lab.gd、tests/factory_machinery_test.gd、tests/factory_tileset_test.gd | AN02、ART01 | L04、L07、L13 两侧墙柱边界正确，51 屏图像一致，能检出错库和错色，四档回放和打包隔离通过 | 中 | 2026-12-20T23:46:33Z |
| AN03 | P1 | 已完成 | Claude | 地图动画回归与性能复核 | tests/factory_machinery_test.gd、tests/factory_animation_regression_test.gd、tests/profile_factory_animation.gd [结果](prototype/FACTORY_MACHINERY.md#an03-回归与耗时) | AN02 | 四档帧率、暂停、重试及切区复测，记录动画前后帧耗时和节点数，15 区原回放通过 | 中 | 2026-12-21T20:36:27Z |
| REV03 | P1 | 已完成 | Codex | 审核 AN03 与 ART02，隔离首领动作缓存并修正采样退出码 | scripts/runtime/hellbat_frames.gd、tests/factory_sprite_edge_test.gd、tests/profile_factory_animation.gd、../tools/tests/test_animation_profile.py | AN03、ART02 | 修改命令或轨道不污染其他实例，错误参数和报告写入失败可检测，四档回放和双包检查通过 | 中 | 2026-12-21T20:57:28Z |
| LV01 | P1 | 已完成 | Gemini | 低顶和尖刺容错 | scripts/repair_lab.gd 中 PADS、tests/factory_jump_tolerance_test.gd [实测](prototype/FACTORY_JUMP_AUDIT.md#lv01-低顶尖刺与坑道起跳容错实测) | QA02 | 每处高风险跳跃至少验证早、中、晚三个起跳点 | 中 | 2026-12-21T21:02:46Z |
| LV02 | P1 | 已完成 | Claude | 装配线和回收井镜头 | scripts/repair_lab.gd 中 _follow、tests/factory_camera_test.gd [实测](prototype/FACTORY_JUMP_AUDIT.md#lv02-上下梯与长下落镜头) | QA02 | 上下梯不突跳，下落可见下一落点 | 中 | 2026-12-22T09:56:15Z |
| LV07 | P1 | 已完成 | Claude | 废料峡谷主线关卡，含 AM01、AE01 的首版素材 | scripts/scrap_canyon.gd、scripts/canyon/、assets/stages/ferric/ [说明](prototype/SCRAP_CANYON.md) | DEV03 | 从标题只按按键打到结算，四档帧率一致，重试复原，来源齐全，素材检查通过 | 大 | 2026-12-24T04:05:22Z |
| ART01 | P1 | 已完成 | Gemini | 工厂图块和调色板抽查 | scripts/runtime/factory_bank.gd、tests/factory_tileset_test.gd [核对表](prototype/FACTORY_TILESET_AUDIT.md) | DEV03 | 按编号检查 51 屏并列出错色或接缝坐标 | 中 | 2026-12-20T22:52:10Z |
| ART02 | P1 | 已完成 | Gemini | 角色透明边缘检查 | scripts/factory_guard.gd、scripts/runtime/hellbat_frames.gd、tests/factory_sprite_edge_test.gd [核对表](prototype/FACTORY_SPRITE_EDGE_AUDIT.md) | DEV03 | 明暗背景对照，黑底消失且有效轮廓保留 | 小 | 2026-12-20T23:54:00Z |
| UX01 | P1 | 已完成 | Claude | 提示适配按键重映射 | scripts/runtime/input_prompts.gd | DEV03 | 键盘和手柄提示符合绑定，240 像素内无遮挡 | 中 | 2026-12-21T21:25:20Z |
| UX02 | P1 | 已完成 | Claude | 默认键位改为方向键、Z 跳、C 冲刺、X 刀、S 枪 | scripts/game_settings.gd [对照表](prototype/INPUT_PROMPTS.md) | UX01 | 新默认生效，没改过键的旧设置自动换新，改过的保留，提示与文档一致 | 小 | 2026-12-24T07:16:22Z |
| UI01 | P1 | 已完成 | Antigravity | 原作画风菜单、装备/P 罐/改键交互与资料阅读 | scripts/ui_style.gd、scripts/runtime/rmz_menu_art.gd、scripts/runtime/archive_data.gd、scripts/runtime/archive_reader.gd、scripts/initial_menu.gd、scripts/settings_menu.gd、scripts/interaction_terminal.gd、scripts/repair_lab.gd、scripts/skyway.gd、tests/menu_ui_upgrade_test.gd | UX01、HUD01、QA04 | 开始与暂停菜单画风统一，装备切换、P 罐使用、按键设置、资料阅读与光标交互准确，本地/便携双包隔离与全套回归通过 | 大 | 2026-12-23T00:25:30Z |
| UI02 | P1 | 已完成 | Antigravity | 原作双列电路装备排布与头/胸/脚三部位装甲系统 | scripts/runtime/armor_chips.gd、scripts/game_settings.gd、scripts/player.gd、scripts/pickup.gd、scripts/runtime/rmz_menu_art.gd、scripts/settings_menu.gd、scripts/initial_menu.gd、scripts/runtime/archive_data.gd、tests/menu_ui_upgrade_test.gd | UI01 | 装备页采用原作 7 槽位左右双列连线排布与二维光标导航，头/胸/脚三部位装甲可持久化配置并在实机生效，默认标准装甲保持原有四档回放不变，双包隔离与全套测试通过 | 中 | 2026-12-23T04:52:28Z |
| UI03 | P1 | 已完成 | Antigravity | 梳理菜单箭头视觉、单层括号光标与页面交互逻辑 | scripts/ui_style.gd、scripts/runtime/rmz_menu_art.gd、scripts/initial_menu.gd、scripts/runtime/archive_reader.gd、scripts/settings_menu.gd | UI02 | 装备页改用无箭头原作 PCB 电路走线与倒角折线，全菜单统一单层四角括号光标，移除方案 A 冲突 Q 键帽，像素化左右切换箭头并隐藏资料库首末页无效翻页页签，实拍核对、双包隔离与全套回归通过 | 小 | 2026-12-23T05:42:30Z |
| AUD01 | P1 | 已完成 | Claude | 切场和退出音频释放 | scripts/sound_service.gd | DEV03 | 图形模式反复进出后无播放残留或资源泄漏日志 | 小 | 2026-12-21T22:05:28Z |
| PERF01 | P1 | 已完成 | Claude | 统计切区耗时 | scripts/repair_lab.gd 中 _enter | DEV03 | 同机记录首进与重试耗时，列出最慢三区和复现条件 | 中 | 2026-12-22T20:47:17Z |
| OPS02 | P1 | 待领取 | — | Windows 源码启动复核 | ../CLOUD_START.md | DEV04、Windows | 新克隆恢复并从源码进工厂，注明快照包版本差异 | 小 | — |
| REF01 | P2 | 进行中 | Antigravity | 原始刷怪与事件对照 | RUNTIME_AND_LAYOUT.md | LV03 | 收到来源后逐区列出位置、触发条件和差异 | 大 | — |
| ED00 | P2 | 已完成 | Codex | 人与 AI 协作的关卡编辑器规划 | ../tasks/EDITOR.md | OPS05 | 明确对象边界、首个可玩样例与后续分工，验证队列依赖和互斥 | 中 | 2026-12-20T08:06:57Z |
| EXT01 | P2 | 已完成 | Claude | 抽取可复用分区配置 | scripts/runtime/factory_map.gd、scripts/repair_lab.gd、scripts/runtime/factory_passage.gd [任务书](tasks/EDITOR.md#ext01) | QA01、QA02、QA03 | 新增最小测试区无需修改通用流程，原路线仍通过 | 大 | 2026-12-22T21:59:37Z |
| ED01 | P2 | 已完成 | Claude | 定义可编辑对象及坐标规范 | ../tools/level/catalog.json、../levels/demo.tmj [任务书](tasks/EDITOR.md#ed01) | ED00、EXT01、LV03、LV01、LV02、AI03、AN03 | 原创两屏地图和类型表能表达出生、地形、踏板、守卫及出口，列出未支持对象 | 中 | 2026-12-22T22:24:48Z |
| ED02 | P2 | 已完成 | Claude | Tiled 导出与格式验证 | ../tools/level/export.py、../tools/level/validate.py [任务书](tasks/EDITOR.md#ed02) | ED01 | 两次导出一致，坐标往返无偏移，重复 ID、坏引用和未知版本报错定位 | 中 | 2026-12-22T23:14:14Z |
| ED03 | P2 | 已完成 | Claude | Godot 加载可玩样例 | scripts/runtime/level_loader.gd、scripts/runtime/level_builder.gd [任务书](tasks/EDITOR.md#ed03) | ED02 | 只改地图再导出就能改变地形与刷怪点，进场、死亡重试和抵达出口通过 | 中 | 2026-12-23T00:14:16Z |
| ED04 | P2 | 已完成 | Claude | 人工布局与刷怪工具 | ../tools/tiled/author.js、../tools/tiled/main.js [任务书](tasks/EDITOR.md#ed04) | ED02 | 拖放、吸附、复制、锁定和撤销可用，重开地图保留脚点与独立 ID | 中 | 2026-12-23T01:09:37Z |
| ED05 | P2 | 已完成 | Claude | 从选区试玩并返回 | ../tools/tiled/play.js、../tools/level/play.py、editor/play_stage.gd [任务书](tasks/EDITOR.md#ed05) | ED03、ED04 | 未保存改动可从指定入口试玩，返回保留选区和撤销栈，正式存档不变 | 中 | 2026-12-23T02:30:01Z |
| ED06 | P2 | 已完成 | Claude | 关卡检查与画面标记 | scripts/runtime/layout_checks.gd、tests/factory_density.gd、../tools/tiled/diagnostics.js [任务书](tasks/EDITOR.md#ed06) | ED03、ED04 | 下移、遮挡和同屏堆怪能定位，分层不误报，盲跳显示缺口或待实测 | 中 | 2026-12-23T06:26:36Z |
| ED07 | P2 | 已完成 | Claude | AI 选区上下文与提案校验 | ../tools/level/context.py、../tools/level/proposal.py [任务书](tasks/EDITOR.md#ed07) | ED02 | 允许限定范围的增删改，拒绝越界、改锁、过期、非法路径和脚本，源图不变 | 中 | 2026-12-23T11:09:53Z |
| ED08 | P2 | 已完成 | Claude | 方案对比、选择和撤销 | ../tools/tiled/review.js、../tools/tiled/apply.js [任务书](tasks/EDITOR.md#ed08) | ED04、ED06、ED07 | 可预览两案、按组采纳、重新校验和整组撤销，冲突或失败不留半次编辑 | 中 | 2026-12-23T12:00:48Z |
| ED09 | P2 | 已完成 | Claude | 自然语言委托与试玩反馈 | ../tools/tiled/assistant.js、../tools/level/assistant.py [任务书](tasks/EDITOR.md#ed09) | ED05、ED08 | 面板内发出要求、自动预览回复，按失败回放再提案，离线仍能编辑 | 中 | 2026-12-23T12:49:55Z |
| ED10 | P2 | 已完成 | Claude | 首版人机协作验收 | ../tools/tests/test_editor_flow.py、tests/editor_demo_test.gd [任务书](tasks/EDITOR.md#ed10) | ED09 | 人工搭两屏、AI 调怪、试玩、撤销、存盘重开一致，留实机步骤和自动回放 | 中 | 2026-12-23T19:22:26Z |
| ED11 | P2 | 已完成 | Claude | 多房间布局与通道 | scripts/runtime/level_passages.gd、../tools/tiled/rooms.js [任务书](tasks/EDITOR.md#ed11) | ED10 | 三房间含分支、封锁和梯井，重排不改连接，孤口和不可达区可定位 | 中 | 2026-12-23T20:59:58Z |
| ED12 | P2 | 已完成 | Claude | 遭遇组、波次与事件 | scripts/runtime/level_events.gd、../tools/tiled/events.js [任务书](tasks/EDITOR.md#ed12) | ED11 | 进区刷怪、清场开门、首领阶段和重试可回放，循环触发受限 | 大 | 2026-12-24T00:19:27Z |
| ED13 | P2 | 进行中 | Gemini | 机关、危险区与道具 | scripts/runtime/level_props.gd、../tools/tiled/props.js [任务书](tasks/EDITOR.md#ed13) | ED10 | 配置梯子、双向传送带、移动台、尖刺、拾取与检查点，切区恢复正确 | 大 | — |
| ED14 | P2 | 待领取 | — | 镜头、分层动画与声音 | scripts/runtime/level_presentation.gd、../tools/tiled/presentation.js [任务书](tasks/EDITOR.md#ed14) | ED11、ED13 | 能配镜头边界、背景循环、提示、音乐及音效，暂停、过门和重试不残留 | 中 | — |
| ED15 | P2 | 待领取 | — | 角色、武器与行为模板 | scripts/runtime/level_profiles.gd、../tools/tiled/profiles.js [任务书](tasks/EDITOR.md#ed15) | ED10 | 玩家初始装备、敌人尺寸、弹体和行为参数按模板生效，越界属性被拒，默认手感不变 | 中 | — |
| ED16 | P2 | 待领取 | — | 复用组合与 AI 布局方案 | ../tools/level/prefabs.py、../tools/tiled/prefabs.js [任务书](tasks/EDITOR.md#ed16) | ED12、ED13、ED14、ED15 | 复制房间重映射内部引用，保留外部端口约束，AI 可在锁定的两端之间提两案 | 大 | — |
| ED17 | P2 | 待领取 | — | 内容分发隔离与构建检查 | ../tools/build_playtest_pack.gd、../tools/check_playtest_pack.gd、../tools/build_playtest.sh [任务书](tasks/EDITOR.md#ed17) | ED10、QA04 | 工具、草稿和提案不入两包，私有配置不入便携包，误打包反例被拒 | 中 | — |
| ED18 | P2 | 待领取 | — | 工厂单区迁移试验 | ../tools/level/import_factory.py、scripts/runtime/factory_map.gd、scripts/repair_lab.gd [任务书](tasks/EDITOR.md#ed18) | ED16、ED17、ART01、ART02 | 第 01 区用新数据重放，地形、两个守卫、出口与重试对齐，有明确回退路径 | 中 | — |
| ED19 | P2 | 待领取 | — | 工厂全程迁移与性能复核 | scripts/runtime/factory_map.gd、scripts/repair_lab.gd、scripts/runtime/factory_passage.gd、tests/repair_lab_test.gd [任务书](tasks/EDITOR.md#ed19) | ED18、PERF01 | 15 区与 14 处连接逐批等价，四档回放、耗时对比、构建隔离及对象覆盖清单通过 | 大 | — |
| AS00 | P1 | 已完成 | Claude | 14 关核心玩法细化与素材任务书 | ../tasks/ASSETS.md | OPS05 | 每关有玩法起始数值、地图与敌人素材清单、来源规则和验收方法，任务可从队列领取 | 中 | 2026-12-23T20:05:36Z |
| AS01 | P1 | 进行中 | Codex | 素材公共规格、敌人骨架与检查工具 | assets/stages/common/ [任务书](tasks/ASSETS.md#as01-先交什么)、../tools/assets/check.py、../tools/assets/preview.py | AS00 | 五种普通敌人和四种小头目骨架齐全，检查工具能拦下尺寸、色数、半透明、脚底和来源错误，预览图可生成 | 大 | — |
| AM01 | P1 | 待领取 | — | 废料峡谷地图与机关素材 | assets/stages/ferric/map/ [任务书](tasks/ASSETS.md#ferric) | AS01 | 教学、组合、考试三张预览图能认出安全处、危险处和机关状态，循环背景无接缝，来源齐全，检查工具通过 | 大 | — |
| AE01 | P1 | 待领取 | — | 废料峡谷敌人与 Boss 素材 | assets/stages/ferric/actors/ [任务书](tasks/ASSETS.md#ferric) | AS01 | 普通敌人、小头目和 Boss 动作齐全，预告靠姿势可辨，身体框能被站射打到，来源齐全，检查工具通过 | 大 | — |
| AM02 | P2 | 待领取 | — | 高空气流阵列地图与机关素材 | assets/stages/tempest/map/ [任务书](tasks/ASSETS.md#tempest) | AM01 | 教学、组合、考试三张预览图能认出安全处、危险处和机关状态，循环背景无接缝，来源齐全，检查工具通过 | 大 | — |
| AE02 | P2 | 待领取 | — | 高空气流阵列敌人与 Boss 素材 | assets/stages/tempest/actors/ [任务书](tasks/ASSETS.md#tempest) | AE01 | 普通敌人、小头目和 Boss 动作齐全，预告靠姿势可辨，身体框能被站射打到，来源齐全，检查工具通过 | 大 | — |
| AM03 | P2 | 待领取 | — | 太阳能焚化场地图与机关素材 | assets/stages/cinder/map/ [任务书](tasks/ASSETS.md#cinder) | AM01 | 教学、组合、考试三张预览图能认出安全处、危险处和机关状态，循环背景无接缝，来源齐全，检查工具通过 | 大 | — |
| AE03 | P2 | 待领取 | — | 太阳能焚化场敌人与 Boss 素材 | assets/stages/cinder/actors/ [任务书](tasks/ASSETS.md#cinder) | AE01 | 普通敌人、小头目和 Boss 动作齐全，预告靠姿势可辨，身体框能被站射打到，来源齐全，检查工具通过 | 大 | — |
| AM04 | P2 | 待领取 | — | 洪水控制档案库地图与机关素材 | assets/stages/abyss/map/ [任务书](tasks/ASSETS.md#abyss) | AM01 | 教学、组合、考试三张预览图能认出安全处、危险处和机关状态，循环背景无接缝，来源齐全，检查工具通过 | 大 | — |
| AE04 | P2 | 待领取 | — | 洪水控制档案库敌人与 Boss 素材 | assets/stages/abyss/actors/ [任务书](tasks/ASSETS.md#abyss) | AE01 | 普通敌人、小头目和 Boss 动作齐全，预告靠姿势可辨，身体框能被站射打到，来源齐全，检查工具通过 | 大 | — |
| AM05 | P2 | 待领取 | — | Neo Arcadia 纪念馆地图与机关素材 | assets/stages/noctis/map/ [任务书](tasks/ASSETS.md#noctis) | AM01 | 教学、组合、考试三张预览图能认出安全处、危险处和机关状态，循环背景无接缝，来源齐全，检查工具通过 | 大 | — |
| AE05 | P2 | 待领取 | — | Neo Arcadia 纪念馆敌人与 Boss 素材 | assets/stages/noctis/actors/ [任务书](tasks/ASSETS.md#noctis) | AE01 | 普通敌人、小头目和 Boss 动作齐全，预告靠姿势可辨，身体框能被站射打到，来源齐全，检查工具通过 | 大 | — |
| AM06 | P2 | 待领取 | — | 地下讯号圣堂地图与机关素材 | assets/stages/resonance/map/ [任务书](tasks/ASSETS.md#resonance) | AM01 | 教学、组合、考试三张预览图能认出安全处、危险处和机关状态，循环背景无接缝，来源齐全，检查工具通过 | 大 | — |
| AE06 | P2 | 待领取 | — | 地下讯号圣堂敌人与 Boss 素材 | assets/stages/resonance/actors/ [任务书](tasks/ASSETS.md#resonance) | AE01 | 普通敌人、小头目和 Boss 动作齐全，预告靠姿势可辨，身体框能被站射打到，来源齐全，检查工具通过 | 大 | — |
| AM07 | P2 | 待领取 | — | 低温基因库地图与机关素材 | assets/stages/cryos/map/ [任务书](tasks/ASSETS.md#cryos) | AM01 | 教学、组合、考试三张预览图能认出安全处、危险处和机关状态，循环背景无接缝，来源齐全，检查工具通过 | 大 | — |
| AE07 | P2 | 待领取 | — | 低温基因库敌人与 Boss 素材 | assets/stages/cryos/actors/ [任务书](tasks/ASSETS.md#cryos) | AE01 | 普通敌人、小头目和 Boss 动作齐全，预告靠姿势可辨，身体框能被站射打到，来源齐全，检查工具通过 | 大 | — |
| AM08 | P2 | 待领取 | — | Area Zero 温室地图与机关素材 | assets/stages/helio/map/ [任务书](tasks/ASSETS.md#helio) | AM01 | 教学、组合、考试三张预览图能认出安全处、危险处和机关状态，循环背景无接缝，来源齐全，检查工具通过 | 大 | — |
| AE08 | P2 | 待领取 | — | Area Zero 温室敌人与 Boss 素材 | assets/stages/helio/actors/ [任务书](tasks/ASSETS.md#helio) | AE01 | 普通敌人、小头目和 Boss 动作齐全，预告靠姿势可辨，身体框能被站射打到，来源齐全，检查工具通过 | 大 | — |
| AM09 | P2 | 待领取 | — | 序章与记忆铸造厂地图与机关素材 | assets/stages/prologue/map/、assets/stages/memory/map/ [任务书](tasks/ASSETS.md#prologue) | AM01 | 教学、组合、考试三张预览图能认出安全处、危险处和机关状态，循环背景无接缝，来源齐全，检查工具通过 | 大 | — |
| AE09 | P2 | 待领取 | — | 序章与记忆铸造厂敌人与 Boss 素材 | assets/stages/prologue/actors/、assets/stages/memory/actors/ [任务书](tasks/ASSETS.md#prologue) | AE01 | 普通敌人、小头目和 Boss 动作齐全，预告靠姿势可辨，身体框能被站射打到，来源齐全，检查工具通过 | 大 | — |
| AM10 | P2 | 待领取 | — | 最终要塞地图与机关素材 | assets/stages/fortress/map/ [任务书](tasks/ASSETS.md#fortress) | AM02、AM03、AM04、AM05、AM06、AM07、AM08、AM09 | 教学、组合、考试三张预览图能认出安全处、危险处和机关状态，循环背景无接缝，来源齐全，检查工具通过 | 大 | — |
| AE10 | P2 | 待领取 | — | 最终要塞敌人与 Boss 素材 | assets/stages/fortress/actors/ [任务书](tasks/ASSETS.md#fortress) | AE02、AE03、AE04、AE05、AE06、AE07、AE08、AE09 | 普通敌人、小头目和 Boss 动作齐全，预告靠姿势可辨，身体框能被站射打到，来源齐全，检查工具通过 | 大 | — |

## 关卡编辑器的领取顺序

[协作方式和各项任务书](tasks/EDITOR.md)给出样例、角色分工、反例和验收命令。EXT01 仍属于游戏基础工作。ED01 等基础玩法验收后才开放，其余任务由上表依赖逐项解锁。未来文件路径用于分配写入范围，按任务书新建。ED00 只交付规划。

## 关卡素材的领取顺序

[素材任务书](tasks/ASSETS.md)写明各关玩法、素材清单和验收方法。AS01 先做，随后是废料峡谷的 AM01 和 AE01，其余各关等这一关经人确认后再开始。AM 与 AE 目录分开，可以并行。

## 可直接分给其他 AI 的工作

- **关卡 AI** 按 [QA02 风险清单](prototype/FACTORY_JUMP_AUDIT.md)与 [LV01 实测](prototype/FACTORY_JUMP_AUDIT.md#lv01-低顶尖刺与坑道起跳容错实测)复测新路线。镜头规则见 [LV02](prototype/FACTORY_JUMP_AUDIT.md#lv02-上下梯与长下落镜头)。LV03 的[原始连接核对](prototype/FACTORY_CONNECTIONS.md)列出泄压室顺序、回收井出口、门色和装卸廊镜头等改编项，需要改路线时由主 Agent 另行登记。
- **工程 AI** 在有 Windows 实机的环境做 OPS02，对照源码版与快照版的启动入口。
- **性能 AI** 切区耗时与原因见 [PERF01](prototype/PERFORMANCE.md#切区耗时2026-12-22)，其中的[优化建议](prototype/PERFORMANCE.md#可以优化的地方)尚未登记为任务。改动前后用 `tools/profile_factory_enter.py` 在同一机器上交替测量。背景动画沿用 [AN03 的采样方法](prototype/PERFORMANCE.md#工厂背景动画耗时2026-12-21)。

各任务只提交本项改动。并行时指定一名整合者合并表格与交接，修改同一文件的任务串行处理。
