# Zero5 后续开发计划

[本轮交接](HANDOFF.md) · [负责人、依赖与验收条件](TASKS.md) · [执行规范](AGENTS.md) · [实际工作记录](WORKLOG.md)

先从玩家能否看清、打到、跳过、失败后重试四件事入手。下表给出建议次序。普通开发从[自动领取入口](AGENT_QUEUE.md)开始，避免重复领取。任务状态仅在 TASKS.md 维护，只有范围、依赖或交付物变化才改这份计划。表内路径相对 `prototype/`，执行命令从仓库根目录开始。

## 第一阶段 · 先量出问题

第一阶段从 QA01 开始。 QA02、QA03、QA04 可独立开展。测试先固定现象。若现有布局不合格，保留可复现的反例和坐标，单列修复任务，不为通过测试放宽规则。

| 任务 | 按顺序做什么 | 应留下什么 |
| --- | --- | --- |
| QA01 守卫 | ① 对照 `tests/layout_test.gd` 与 `scripts/runtime/route_rules.gd`。② 读取 PATROLS、实际巡逻距离、实体受击框和站射弹框。③ 逐像素扫巡逻区间和可见窗口。④ 对副本下移敌人、堆叠敌人，检查两类错误能否分别定位。 | 新增 `tests/factory_layout_test.gd`。输出区号、守卫、脚底坐标、重叠量或窗口人数。报告正常样本及两类反例。 |
| QA02 跳跃 | ① 复用工厂通关输入。② 在起跳帧采集相机矩形与下一落点。③ 检查起跳时能否见到前 24 px 落点和上方 30 px 净空。④ 梯子、下落、传送带分开评估。 | [起跳帧、落点坐标、缺失像素和风险清单](prototype/FACTORY_JUMP_AUDIT.md)，供 LV01、LV02 复测。 |
| QA03 重试 | ① 使用隔离存档。② 逐区测试死亡、手动重试、临近出口重试。③ 对比进入前后角色、敌人、弹体、生命和任务存档。 | [独立重试测试](prototype/FACTORY_RETRY_AUDIT.md)，列失败区和输入顺序。保留原本不跳关的连续回放。 |
| QA04 打包 | ① 分别构建 local 和 portable。② 在空目录启动两包。③ 验证本地包能进工厂，便携包无私有目录和工厂入口。④ 用临时假文件测试误打包。 | 从仓库根目录运行 [`bash tools/build_playtest.sh check`](CLOUD_START.md)，失败时非零退出。禁止提交私有包。 |

**QA01 的第一步**　基线为 15 区、8 名守卫。先核对实际数量再测。以当前规则的最小重叠 4 px、窗口宽 240 px、最多两名普通敌人为起点。不同竖层不能只靠横坐标算同屏，封锁室和首领另列。优先复用规则常量，避免在测试中复制摆放表。新测试写好后运行以下命令。

```bash
bash tools/cloud_smoke.sh
tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --fixed-fps 60 --path prototype --script res://tests/factory_layout_test.gd
```

## 第二阶段 · 调整战斗、跑跳和视野

| 任务 | 按顺序做什么 | 应留下什么 |
| --- | --- | --- |
| AI04 传送带巡逻 | 第 09 区停留 20 秒，复现守卫右移。检查平台速度叠加和转向，分别测试静止观察、主动接近与重试。 | 附修复前后最右坐标、玩家随带移动和整关回放结果，见 [QA01 报告](prototype/FACTORY_LAYOUT_AUDIT.md)。 |
| OPS06 任务交接 | 用第 01 区真实守卫对比正常、遮挡和离屏三组出弹帧，整理执行入口。 | [Claude 接手说明](CLAUDE.md)和 [AI01 任务书](tasks/AI01.md)。 |
| [AI01 守卫射击](tasks/AI01.md) | 先把第 01 区瞄准后遮挡和离屏仍开火的现象写成失败测试。修复后恢复视线，复测站射和第 09 区传送带。 | 守卫逻辑、自动回归和实测报告，记录瞄准、失效、取消、重新瞄准和实际出弹帧。 |
| [AI02 首领](prototype/FACTORY_BOSS_WINDOWS.md) | 记录半血前后预警、散射、冲刺、收招时间，分别尝试跳避和近战反击，再调整节奏。 | `scripts/factory_hellbat.gd` 的改动、前后帧数对照和可回放输入。 |
| [AI03 首领回归](prototype/FACTORY_BOSS_WINDOWS.md#ai03-两阶段回归与清场) | 根据 AI02 的时间点跨越半血，分别测试中途重试和击败，检查残留伤害。 | `tests/factory_boss_regression_test.gd`、击败清场修复、两阶段回放、受伤记录和结算断言。 |
| [LV01 落点](prototype/FACTORY_JUMP_AUDIT.md#lv01-低顶尖刺与坑道起跳容错实测) | 优先复测 QA02 的 09 区 j210（支撑 3.01 px）与 03 区 j636（平台宽 32 px），固定速度，只改变起跳位置，验证早、中、晚三次，再逐处调踏板。 | [调整前后通过区间与失败边界对照](prototype/FACTORY_JUMP_AUDIT.md#lv01-低顶尖刺与坑道起跳容错实测)、`tests/factory_jump_tolerance_test.gd`（四档帧率）及 02/04/09/10/11/12 区踏板调优，原通关路线仍通过。 |
| [LV02 镜头](prototype/FACTORY_JUMP_AUDIT.md#lv02-上下梯与长下落镜头) | 先检查装配线和回收井，在上梯、下落、落地逐帧记录相机和玩家位置，再调整跟随。 | [前后对照与全区普查](prototype/FACTORY_JUMP_AUDIT.md#lv02-上下梯与长下落镜头)、`tests/factory_camera_test.gd`（四档帧率）。10 区第三次下穿的余量由 9 帧增至 14 帧，02 区走落由 14 帧增至 19 帧，平跳镜头逐帧不变。 |
| [LV03 房间连接](prototype/FACTORY_CONNECTIONS.md) | 按屏号 03–19、20–38、39–53 分批。记录出口、入口、梯口、地形属性和冲突，再核对区域之间的传送。 | 逐条标注确定、推断和改编。检查 40 处区内拼缝、14 处区间连接的开口范围与梯列，分别核验六道门两端的门脚坐标。 |
| REV01 合并复核 | 模拟单侧和双侧门脚错位、开口缩窄与两个房间同时存在。 | [门脚和开口反例](prototype/FACTORY_CONNECTIONS.md#复现)逐项定位错误。[首领清场回归](prototype/FACTORY_BOSS_WINDOWS.md#ai03-两阶段回归与清场)核验本区弹体释放、异区弹体保留与四档帧率一致性。 |
| [LV04 房间衔接](prototype/FACTORY_PASSAGES.md) | 依次引入平廊、卷闸、守卫封锁、上下梯井、左转和首领门，按目标区成对设置门牌。 | 14 处连接的方向和条件表、过门镜头及重试回放，保持原路线可通关。 |
| [LV05 二维门](prototype/FACTORY_PASSAGES.md) | 核对蓝色二维门动作表与角色初始化、等待和恢复，保留地面和空中两种入口。 | 开关动作时长、状态交还、末帧重试和四档回放。门位、触发框与镜头时长另列依据。 |
| [ART03 过门画面](prototype/FACTORY_PASSAGES.md#art03-审核复测) | 保留相邻两张图的背景，检查门扇中心、锁、守卫和玩家输入。 | 六处二维门共用拼缝，逐帧校验纹理、角色数量、重试计数与镜头。 |

### 地图背景动画

先让玩家在起跳前看出传送带的方向和速度，再补景深中的机械运转。动画以关卡物理帧为时钟，所有坐标用逻辑像素。相机平移不改变相位。暂停时冻结，重试与切区时按约定重置或延续并写入测试。保持现有碰撞、玩家速度、敌人摆放和地图数据。

| 任务 | 开发步骤 | 验收与交付 |
| --- | --- | --- |
| [AN01 传送带](tasks/AN01.md) | 先查 `scripts/runtime/factory_map.gd` 的 EAST、WEST、belts 和地面速度，再查 `scripts/repair_lab.gd` 的 _draw_machinery。旧箭头每 3 帧走 1 px，60 Hz 下为 20 px/s，实际地面为 ±36 px/s。让物理与带面采样共用带速来源。带纹按累计位移取整并循环，端部滚轮随方向旋转，裁剪至各段边界。 | 先跑 09 区地面与 10 区连续下穿。覆盖双向、短段及相邻反向带，缺少的样本用合成地面补。60 帧累计位移与地面误差 ≤1 px。[带面像素与随带实测](prototype/FACTORY_MACHINERY.md)，保留传送带巡逻测试和全程输入。 |
| AN02 背景机械 | 08 区选装配线的重复构件做低对比度机械循环，13 区让泄压出口的气流和方向标识同步。用已有图块或自制几何图案，单独绘制背景层。区分无伤装饰与可交互对象。 | 每区保存一个完整周期的关键帧和坐标，核对循环接缝、镜头移动、梯口、尖刺、踏板和敌弹轮廓。240 × 160 下检查顶部 16 px HUD，避免画面闪烁。[驱动轮与泄压口实测](prototype/FACTORY_MACHINERY.md#an02-驱动轮与泄压口)。 |
| REV02 合并复核 | 复测 AN02 动画、ART01 图块与调色板，检查跨高度过门的两侧背景。 | [三处墙柱的像素边界](prototype/FACTORY_MACHINERY.md#rev02-跨高度过门)、[51 屏整区和单屏对照](prototype/FACTORY_TILESET_AUDIT.md)及调色板第 0 帧顺序校验。 |
| AN03 回归 | 在 30、60、120、144 FPS 对比相同物理帧的位移和相位。重复进出区域、暂停恢复、死亡重试，检查节点数及动画状态。 | 同一设备与渲染方式记录开关动画前后样本量、帧耗时中位数与 P95。运行 `factory_conveyor_test`、`repair_retry_test` 和 15 区通关。实机视觉结论与无界面断言分别记录。[回归结果](prototype/FACTORY_MACHINERY.md#an03-回归与耗时)与[耗时记录](prototype/PERFORMANCE.md#工厂背景动画耗时2026-12-21)。 |
| REV03 合并复核 | 核对 AN03 原始汇总与两种中位数算法，检查采样失败状态和 ART02 动作缓存。 | [采样参数与报告写入](prototype/FACTORY_MACHINERY.md#复测命令)和[首领动作缓存隔离](prototype/FACTORY_SPRITE_EDGE_AUDIT.md#rev03-动作缓存隔离)回归。 |

仅重绘有变化的可见部分，避免每帧重建整张地图纹理或碰撞体。视觉对照留在本地，提交测试、参数和结果说明。AN01、AN02 与其他修改 `repair_lab.gd` 的任务按队列互斥。

## 第三阶段 · 画面、操作、声音和运行成本

下列检查可与前两阶段并行。涉及同一脚本的修改排队合并，先收集基线再改。

| 任务 | 按顺序做什么 | 应留下什么 |
| --- | --- | --- |
| [HUD01 纵向血条](prototype/RUNTIME_AND_LAYOUT.md#纵向血条) | 把玩家、首领和武器图块绘制提到共用控件，检查受伤、回血、装备互换、死亡、重试与换层。 | 左右纵条、无图集的便携显示及 stage_gauges_test 状态和像素检查。 |
| [ART01 地图](prototype/FACTORY_TILESET_AUDIT.md) | 按图块组检查每张前景屏，记录调色板、翻转、拼接和透明像素，集中复看异常区域。 | [51 屏检查清单](prototype/FACTORY_TILESET_AUDIT.md)、`tests/factory_tileset_test.gd` 及 30/32 屏图块组与调色板 6/11 默认色修复。 |
| [ART02 角色](prototype/FACTORY_SPRITE_EDGE_AUDIT.md) | 对守卫取待机、跑动、开火帧，分别置于明暗背景，核对黑边与轮廓。 | [15 帧透明边缘核对表](prototype/FACTORY_SPRITE_EDGE_AUDIT.md)、`tests/factory_sprite_edge_test.gd`、守卫缓存与首领 3 帧翼尖裁切修复。 |
| UX01 提示 | 修改键位，切换手柄，依次检查抓梯、下穿、重试提示及 HUD 宽度。 | [绑定和提示对照表](prototype/INPUT_PROMPTS.md)，注明真实设备与模拟输入的区别。 |
| UI01 菜单与资料 | 对照原作菜单素材与 240×160 画风规范，重做开始页面、暂停菜单、终端对话及游戏内资料阅读器；接入修理工厂与海堤接力暂停菜单；保留便携包像素回退与双包隔离。 | `scripts/runtime/rmz_menu_art.gd`、`scripts/runtime/archive_data.gd`、`scripts/runtime/archive_reader.gd`、`tests/menu_ui_upgrade_test.gd` 及更新后的标题/暂停菜单与实拍截屏复核。 |
| UI02 三部位装甲 | 装备页改为原作 7 槽位左右双列电路连线排布，新增头/胸/脚三部位 16 枚芯片目录、原作图标复用、配置持久化、实机效果与芯片选择弹窗，开始页面同步显示当前装甲。 | `scripts/runtime/armor_chips.gd`、更新后的 `game_settings.gd`、`player.gd`、`pickup.gd`、`rmz_menu_art.gd`、`settings_menu.gd`、`initial_menu.gd`、`tests/menu_ui_upgrade_test.gd`（98 项）及实拍截屏复核。 |
| UI03 菜单逻辑与箭头梳理 | 去除装备页生硬双向/斜向箭头改为原作风格 PCB 电路走线与 90° 倒角折线；统一全菜单为单层四角括号光标；移除装备方案槽与底部页签冲突的 `[Q]` 键帽；新增 3×5 像素切换箭头替换系统页/资料阅读器大号 Unicode 三角；隐藏资料阅读器首/末页无效页签并规范方向提示。 | 更新后的 `ui_style.gd`、`rmz_menu_art.gd`、`initial_menu.gd`、`archive_reader.gd`、`settings_menu.gd` 及全页实拍复核与全套回归。 |
| AUD01 音频 | 图形模式连续进出标题、工厂和首领房，再退出进程，比较声音与资源释放日志。 | [次数、平台、退出日志和复测步骤](prototype/AUDIO_RELEASE.md)。无声模式不能证明听感。 |
| [PERF01 耗时](prototype/PERFORMANCE.md#切区耗时2026-12-22) | 固定设备、渲染方式和构建，分开记录首次载入、切区、重试，多次采样。 | [15 区统计与最慢三区](prototype/PERFORMANCE.md#最慢三区与复现条件)、`tools/profile_factory_enter.py`。首次进入最慢为 01、15、04 区，重试最慢为 01 区，其后 08、04、11 区十分接近。原因与优化建议已列出，未改游戏代码。 |
| OPS02 Windows | 在 Windows 新克隆上恢复，运行源码启动脚本，再对照快照预构建入口。 | 系统版本、命令、两种入口的菜单和版本差异，更新 `../CLOUD_START.md`。 |

## 第四阶段 · 证据补齐与复用

| 任务 | 启动条件与拆分 | 应留下什么 |
| --- | --- | --- |
| REF01 事件对照 | 静态刷点见 [LV03 来源](prototype/FACTORY_CONNECTIONS.md#依据)。社区逆向仓库 mmzret/rmz3 的提交 `5cbc07f` 已把修理工厂的事件推进、检查点和通用刷怪管理还原为 C，阻塞解除。先核对一个区的刷怪位置和触发时机，再扩至整关。 | 位置与事件差异表、来源索引、待确认项。只读固定提交，不复制逆向代码。 |
| [EXT01 分区配置](prototype/FACTORY_ZONES.md) | QA01、QA02、QA03 验收后，先保留独立基线，再隔离只读配置，按一个区、重试、全路线的顺序接入。 | [分区定义与字段表](prototype/FACTORY_ZONES.md#字段)、旧代码基线和新增测试区的验收。新增一个区只写数据，15 区的构建、提示、画面和通关回放与改动前一致。 |

## 第五阶段 · 人与 AI 协作的关卡编辑器

**ED00 的产出是[编辑器设计与逐项任务书](tasks/EDITOR.md)。** 基础玩法稳定后，再让人直接搭关、选区委托 AI、对照试玩和局部采纳。沿用 Tiled 源图、统一导出、Godot 运行的方向。EXT01 可先做数据分离。ED01 等 EXT01、LV03、LV01、LV02、AI03 和 AN03 全部验收后开放。用原创两屏样例起步，缺原始事件资料不阻塞工具建设。

| 阶段 | Agent 工作 | 能演示的结果 |
| --- | --- | --- |
| 数据 | [ED01](tasks/EDITOR.md#ed01) 已完成，对象与坐标见[类型表说明](tools/level/README.md)，[ED02](tasks/EDITOR.md#ed02) 已完成，用法和格式见[导出说明](tools/level/EXPORT.md) | 同一张图重复导出一致，错误能定位到对象 |
| 人工布局 | [ED03](tasks/EDITOR.md#ed03) 已完成，见[试玩说明](tools/level/PLAY.md)。[ED04](tasks/EDITOR.md#ed04) 已完成，见[搭关卡说明](tools/tiled/README.md)。[ED05](tasks/EDITOR.md#ed05) 已完成，见[试玩草稿](tools/level/PLAYTEST.md)。[ED06](tasks/EDITOR.md#ed06) 已完成，见[检查说明](tools/level/CHECKS.md) | 亲手移动平台与守卫，立即看到站射、同屏密度和落点问题，从入口试跑 |
| AI 提案 | [ED07](tasks/EDITOR.md#ed07) 已完成，选区、权限和提案格式见[提案说明](tools/level/PROPOSALS.md)。[ED08](tasks/EDITOR.md#ed08) 已完成，见[方案的比较与采纳](tools/level/REVIEW.md)。[ED09](tasks/EDITOR.md#ed09) 已完成，见 [AI 助手](tools/level/ASSISTANT.md) | AI 根据受击帧再调一次，人挑选改动。锁定内容、过期提案和冲突可验证 |
| 首版验收 | [ED10](tasks/EDITOR.md#ed10) 已完成，经过见[首版验收记录](tools/level/ACCEPTANCE.md) | 不改脚本，完成布局、AI 调怪、两案试玩、撤销、重开和通关 |

## 第六阶段 · 从两屏扩到整关

| 阶段 | Agent 工作 | 能演示的结果 |
| --- | --- | --- |
| 路线和事件 | [ED11](tasks/EDITOR.md#ed11) 已完成，见[连接房间](tools/level/CONNECTIONS.md)。[ED12](tasks/EDITOR.md#ed12) 已完成，见[遭遇组和事件](tools/level/ENCOUNTERS.md) | 重排房间不改变门的去向，只有本组敌人影响开门 |
| 对象库 | [ED13](tasks/EDITOR.md#ed13) 已完成，字段映射见[机关与道具说明](tools/level/PROPS.md)；[ED14](tasks/EDITOR.md#ed14) 接镜头视听，[ED15](tasks/EDITOR.md#ed15) 接角色与武器模板 | 用属性和连线改玩法，实例和模板互不误改 |
| 组合与构建 | [ED16](tasks/EDITOR.md#ed16) 复用房间并约束 AI 布局。[ED17](tasks/EDITOR.md#ed17) 可从 ED10 后独立检查打包 | 相同端点可生成两条可试玩路线。正式包隔离草稿、提案和工具 |
| 工厂接入 | [ED18](tasks/EDITOR.md#ed18) 单区比对并验证回退，[ED19](tasks/EDITOR.md#ed19) 分批迁移、复核性能与对象清单 | 15 区、14 处连接按旧基线回放。编辑器覆盖、项目适配和原始资料分别记录 |

## 第七阶段 · 14 关的地图与敌人素材

步骤、各关玩法和素材清单见[素材任务书](tasks/ASSETS.md)。不依赖编辑器，可以并行。素材接入游戏等 ED13、ED14、ED15。

| 阶段 | Agent 工作 | 能看到的结果 |
| --- | --- | --- |
| 规格 | AS01 定数据格式，画公共敌人骨架，写检查和预览工具 | 不合规格的图会被拦下并指出原因 |
| 首关 | AM01、AE01 做废料峡谷的地图、机关、敌人和 Boss | 三张预览图，由人确认画风和工作量 |
| 铺开 | AM02–AM09、AE02–AE09 按关领取 | 每关一套素材、来源记录和预览图 |
| 收尾 | AM10、AE10 做最终要塞，复用前面各关 | 四关齐备，列出复用与新画的数量 |

每阶段结束时对照 TASKS.md 的验收条件盘点缺口。下一步必须能定位到文件、动作和可观察结果。新增任务在总表登记编号、依赖和验收条件，并在此补上对应步骤。
