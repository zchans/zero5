# 试玩草稿

把地图现在的样子直接放进游戏试玩，不用先保存。每次试玩都在自己的目录里进行，地图文件、撤销步骤、选区和正式存档都不受影响。

## 在 Tiled 里试玩

1. 点选一个出生点，按 **F9**，或在「Map」菜单里点「从这里试玩」。选中别的对象时，从同一房间里离它最近的出生点开始。在 Layers 里点了别的房间，就从那个房间开始，优先用关卡起点，没有就用第一个出生点。
2. 游戏在单独的窗口里打开，编辑器照常可用。再按一次 F9 会结束这一局，用最新的草稿重新开始。
3. 在游戏里，R 重试当前房间，**F5** 从入口重来，**F10** 返回编辑器。暂停菜单里的「返回编辑器」和直接关窗口也可以。过关后按 R 也是从入口重来。关掉 Tiled 时游戏一起结束。
4. 返回编辑器后，有受击、阵亡或错误时试玩面板会自动打开，按帧列出是谁打中的。点「在地图上定位」，选中那个对象并把画面移过去。有[遭遇组和事件](ENCOUNTERS.md)时，它们的经过也按帧排在里面，例如哪一帧来了第二波。试的是 AI 的方案时，定位到的是它现在在地图里的位置。

也可以从「Map」菜单打开试玩面板，在「入口」里固定一个出生点，这时不再跟随选区。从那里沿出口走不到的房间不出现，其余照常[连接](CONNECTIONS.md)。

F5 和 F10 在暂停菜单打开时不起作用。把它们改成了游戏按键的人，要用暂停菜单返回。手柄没有对应 F5 的按钮。撤销对出生点的增删后，面板里的入口列表要等下次点选对象才更新，因为 Tiled 不通知撤销。

地图有错误时不会启动游戏，面板列出和[导出程序](EXPORT.md)相同的错误。需要先按 [CLOUD_START.md](../../CLOUD_START.md) 恢复引擎和素材，并装有 Python 3。找不到 Python 或 Godot 时，用环境变量 `ZERO5_PYTHON` 和 `GODOT_BIN` 指明位置，再重开 Tiled。

## 从命令行试玩

```bash
python3 tools/level/play.py levels/demo.tmj --from intro.start      # 也可以是草稿或候选方案的副本
python3 tools/level/play.py - --base levels < draft.tmj             # 从标准输入读取
python3 tools/level/play.py levels/demo.tmj --replay build/play/<目录>/record.jsonl --headless
```

加 `--json` 输出机器可读的结果，正常试玩返回 0，出错返回 1，参数写错返回 2。

第三条用一份记录里的按键代替玩家，从记录里的入口出发，再逐帧对照新旧记录，说出从哪一帧起、哪一项不同。地图没变时应当完全一致，改过地图就能看出同一组按键的结果差在哪里。`--headless` 不开窗口，几秒跑完，不加就能看着它重放。按键也可以手写，每帧一行，例如 `{"type":"tick","held":{"move_right":1},"pressed":["jump"]}`，这时没有可对照的内容，只记录结果。

## 试玩目录

每次在 `build/play/<时间>/` 新建一个，不进 Git。只保留最近 20 个，没有结束的多留一天，想留下的记录要自己复制出来。

| 文件 | 内容 |
| --- | --- |
| `draft.tmj` | 从 Tiled 试玩时，内存中地图的副本 |
| `level.json`、`level.index.json` | 导出的关卡和索引，与单独导出的一字不差 |
| `record.jsonl` | 试玩记录，见下 |
| `result.json` | 试玩结果，和 `--json` 输出的相同。中途关掉 Tiled 时可能没有 |
| `game.log` | 游戏的控制台输出 |
| `data/` | 这一局的设置和存档 |

**数据摘要只有一个。** 索引、试玩结果和记录首行里的 `digest` 都是 `level.json` 的 SHA-256。同样的内容摘要相同，存没存盘、从哪个入口进都不影响。游戏启动前自己再算一遍，对不上就不开始。

**正式存档不会被写入。** 游戏的数据目录换到 `data/`，开局前把正式的设置复制一份，按键和音量照旧，局内的修改不带回去。游戏发现数据目录不在试玩目录里时拒绝启动。只在 Linux 上测过，Windows 和 macOS 未测。

## 记录格式

`record.jsonl` 每行一个 JSON 对象，边玩边写，游戏被强行结束也能留下前面的部分。位置从房间左上角算起，角色和守卫都用脚点，和地图里填的坐标一致。`tick` 从 0 开始数物理帧，每秒 60 帧，暂停时不计。

| `type` | 何时写 | 字段 |
| --- | --- | --- |
| `start` | 第一行 | `format`、`schema_version`、`level`、`digest`、`entrance`、`settings` 配装、护甲芯片和跳跃宽限、`notes` 提示 |
| `refused` | 没能开始，代替 `start` | `problems` |
| `room` | 进入房间 | `room`、`why`。`why` 是 `start`、`exit`、`death` 阵亡后、`key` 按 R、`menu` 菜单里重试或 `restart` 从入口重来。`exit` 时 `by` 是走过的出口 |
| `tick` | 每个物理帧 | `frame` 引擎帧号，`room`，`held` 按住的动作和力度，`pressed`、`released`、`direction_edge`，`player`、`hp`、`state`，`on` 是 `floor` 站在地面或 `ladder` 抓着梯子，腾空时没有。`schema_version` 为 1 的记录都没有 `on`。`in_room` 进房间后的第几帧，开门和换房间时停着。`camera` 画面左上角，`guards` 每名守卫的位置和状态，`bosses` 每个首领的位置、生命和阶段，没有首领时不写，`shots` 每颗敌弹的位置和发射者 |
| `hit` | 受击 | `by` 对象编号，`cause` 是 `shot` 或 `touch`，`damage`、`hp` 剩余，`player`，`at` 伤害来源的位置，子弹另有 `fired` 发射帧 |
| `death` | 阵亡 | `cause` 除上面两种外还有 `fall` 掉出房间和 `hazard` 危险地形，`by`、`player` |
| `defeat` | 击破守卫或首领 | `id` |
| `group` | 遭遇组有变化 | `id`，`does` 是 `start` 开始、`wave` 来了一波或 `clear` 清空，`wave` 第几波，`in_room`。`kept` 表示以前清空过，这次没有出现 |
| `arrive` | 守卫或首领出现 | `id`、`in_room` |
| `event` | 事件发生 | `id`，`do` 做了什么，`target`，`count` 这次进来第几次，`in_room`。`idle` 表示没有变化，例如那一组正在打 |
| `menu`、`restart` | 关闭暂停菜单、按 F5 | 供回放使用 |
| `clear` | 过关 | `by` 出口或通关的事件，`in_room`，`elapsed`、`retries` |
| `end` | 最后一行 | `why` 是 `left` 返回编辑器、`closed` 关窗口、`replayed` 回放完毕或 `stopped` 从编辑器结束。没有这一行说明游戏崩溃或被强行结束 |

事件的 `tick` 是它后面那一帧的编号。

## 给后续任务

- 结果里的 `hits`、`deaths`、`events` 和 `errors` 都带 `text`，可以直接显示。
- `python3 tools/level/timeline.py` 把记录里的遭遇组和事件列成[逐帧的表](ENCOUNTERS.md#逐帧的顺序)。
- 记录也是[关卡检查](CHECKS.md)的实测依据。
- 编辑器脚本用 `zero5.api.play` 的 `start(map)`、`stop()`、`locate(moment)` 和 `last()`，见 [play.js](../tiled/play.js)。
- 对比两个方案时用[比较程序](REVIEW.md#命令行)的 `--replay`，它让同一组按键在原稿和各方案上各跑一遍。
- 新的伤害来源要在 [play_stage.gd](../../prototype/editor/play_stage.gd) 的 `_on_hurt` 里补上怎样找到对象，否则 `by` 为空，`cause` 是代码里的原名。
- `prototype/editor/` 不进试玩包。
