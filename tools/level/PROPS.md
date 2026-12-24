# 机关、危险区与道具映射（ED13）

本模块由 [props.json](modules/props.json) 登记类型，配套原创图块集为 [props.tsj](../../levels/props.tsj)（[props.png](../../levels/props.png)），运行时由 [level_props.gd](../../prototype/scripts/runtime/level_props.gd) 承载，Tiled 预览与工具在 [props.js](../tiled/props.js)。原创双房样例见 [levels/props_lab.tmj](../../levels/props_lab.tmj)。

## 地形格映射

新增五种 16 × 16 px 地形，写入 `StageZone.cells` 后由 [factory_map.gd](../../prototype/scripts/runtime/factory_map.gd) 构建：

| 地图地形名 | 中文名 | `cells` 字符 | 运行行为 |
| --- | --- | --- | --- |
| `ladder` | 梯子格 | `H` | 连续竖列生成隐形 `ClimbLadder`，顶格附带 16 × 4 单向踏面，可供 `ladder` 出口攀爬离开 |
| `belt_left` | 左向传送带 | `<` | 合并为单向 `StaticBody2D`（`one_way_platform`），`constant_linear_velocity.x = -36 px/s`，挂 `FactoryBelt` 动态带面与滚轮，支持下 + 跳穿降 |
| `belt_right` | 右向传送带 | `>` | 同上，`constant_linear_velocity.x = +36 px/s` |
| `spikes` | 尖刺格 | `^` | 写入 `map.hazards`，玩家脚点进入即调用 `player.kill()` |
| `pit` | 深坑格 | `x` | 写入 `map.hazards`，玩家脚点进入即调用 `player.kill()` |

## 交互对象映射

所有对象坐标相对房间左上角，单位为整数逻辑像素；时间单位为 60 Hz 物理帧。

| 类型名 | 形状与锚点 | 编辑字段（默认值 / 范围） | 运行组件与属性映射 |
| --- | --- | --- | --- |
| `ladder` | 矩形，左上角；宽 ≥16，高可变 | `top_step`（`true`） | `ClimbLadder`：`position = (x + w/2, y)`，`width = w`，`height = h`。`top_step=true` 时在顶部生成 `Rect2(x, y, w, 4)` 单向踏面 |
| `conveyor` | 矩形，左上角；宽 ≥16，高固定 16 | `direction`（`right` / `left`）、`speed`（`36`，`1–240 px/s`）、`one_way`（`true`） | `StaticBody2D` + `LevelProps.ConveyorStrip`：`position = (x + w/2, y + 8)`，`one_way_collision = one_way`，`constant_linear_velocity.x = ±speed`。画面带面、方向灯与滚轮使用同一速度值按 `roundi(tick * v / 60)` 同步推进 |
| `moving_platform` | 矩形，左上角；宽 ≥16，高固定 8 | `travel_x`（`64`，`-1024..1024`）、`travel_y`（`0`，`-1024..1024`）、`speed`（`40`，`1–300 px/s`） | `MovingPlatform`：`position = (x + w/2, y + 4)`，`platform_size = (w, 8)`，`travel = (travel_x, travel_y)`，`speed = speed` |
| `hazard_area` | 矩形，左上角；宽 ≥8，高可变 | `effect`（`spikes` / `water` / `damage` / `void`）、`damage`（`3`，`1–32`） | `EnvironmentArea`：`position = (x + w/2, y + h/2)`，`area_size = (w, h)`，`kind` 映射对应枚举，`damage = damage`（仅 `damage` 生效；`spikes` 造成满血伤害且受无敌帧影响，`void` 即死，`water` 减半重力/落速/滑墙） |
| `pickup` | 点，中心 | `item`（`health` / `crystal`）、`amount`（`4`，`1–32`）、`persist`（`false`） | `SupplyPickup`：`position = (x, y)`，`kind` 映射 `HEALTH`/`CRYSTAL`，`amount = amount`。`persist=true` 且经过检查点或离开房间后，不再重生 |
| `breakable` | 点，脚底 | `hp`（`4`，`1–64`）、`drop_health`（`4`，`0–32`） | `BreakableCrate`：`position = (x, y - 10)`，`hp = hp`，`drop_health = drop_health`（`0` 不掉落回血） |
| `polarity_switch` | 点，脚底 | `polarity`（`red` / `blue`）、`cooldown`（`12`，`1–120` 帧）、`target`（`""`，`ref: polarity_anchor`） | `PolaritySwitch`：`position = (x, y - 14)`，`starting_polarity = +1/-1`，`cooldown_ticks = cooldown`。`target` 留空联动同房全部 `PolarityAnchor`；填写完整编号则只联动指定轨道 |
| `polarity_anchor` | 矩形，左上角；宽 ≥16，高固定 12 | `red_x`（`-48`）、`red_y`（`0`）、`blue_x`（`48`）、`blue_y`（`0`）、`speed`（`96`，`1–600 px/s`）、`polarity`（`red` / `blue`）、`snap_to_start`（`true`） | `PolarityAnchor`：`position = (x + w/2, y + 6)`，`platform_size = (w, 12)`，`red_target_offset = (red_x, red_y)`，`blue_target_offset = (blue_x, blue_y)`，`move_speed = speed`，`starting_polarity = +1/-1`，`snap_to_start = snap_to_start` |
| `terminal` | 点，脚底 | `title`、`message`（单行，`\\n` 转为换行）、`radius`（`23`，`8–120 px`）、`teleport`（`false`）、`dest_x`、`dest_y`（落点脚底） | `InteractionTerminal`：`position = (x, y - 15)`，`title = title`，`message = message.replace("\\n", "\n")`，`interaction_radius = radius`，`teleport = teleport`，`destination = (dest_x, dest_y - 15)` |
| `checkpoint` | 点，脚底 | `spawn_dx`（`0`，`-240..240`）、`spawn_dy`（`0`，`-160..160`）、`one_shot`（`true`） | `Checkpoint`：`position = (x, y - 15)`，`spawn_offset = (spawn_dx, spawn_dy)`，`one_shot = one_shot` |

单向踏板 `pad` 沿用核心 [catalog.json](catalog.json)（高固定 6 px，偏移 `[0, 3]`，下 + 跳穿降）。

## 检查点、重试与隔离存档

- **绝不触碰正式存档**：检查点进度仅原子写入隔离路径 `user://level_props/<stage>.checkpoint.json`（试玩时位于会话隔离目录），不会修改 `user://checkpoint.json`，也不污染标题页「继续游戏」。无 `props` 的房间不写磁盘、不建额外节点。目前只写不读，关掉游戏后还不能从检查点继续。
- **未过检查点重试**：死亡或手动重试时回滚进入本区后未保存的 `SessionService.tank_energy` 与 `crystals`，并重建全部拾取物、可破坏箱、移动台与开关。
- **经过检查点重试**：玩家在检查点重生位置复活；`tank_energy` 与 `crystals` 恢复为检查点时刻的快照（保留检查点前的收集，回滚检查点后死亡前临时捡到的部分）；`persist=true` 的已拾取道具、已破坏箱体与极性状态按检查点快照恢复，`persist=false` 的道具重新出现。
- **和遭遇组同房**　从检查点复活时，本房的遭遇组和它管的门也从头开始，设成「清空过就不再出现」的除外。检查点放在遭遇组后面时，人要走回触发框重打一遍，门才会再开。
- **切区恢复**：通过出口进入下一区时清空上一区的检查点重生坐标、水区成员与全部节点，下一区从进来的入口干净载入。再走回来时检查点要重新碰，箱子和开关复原，只有 `persist=true` 且拿过的拾取物不再出现。

## Tiled 辅助（`tools/tiled/props.js`）

- 按 **F3** 或从「Map → 机关与道具总览…」打开面板，查看本房机关摘要与越界/断联提示，点选条目直接定位。
- 菜单「加入机关图块集」可为当前地图一键挂接 `levels/props.tsj`。
- 同时选中 1 个 `polarity_switch` 与 1 个 `polarity_anchor` 后点「配对磁极开关与轨道」，单步可撤销。
- 画布自动叠绘移动台行程、磁极红/蓝落点与开关连线、传送带方向标记、危险区分色、终端传送线及检查点重生偏移。

## 验证命令

```bash
python3 tools/level/validate.py levels/props_lab.tmj
python3 -B -m unittest discover -s tools/tests -p 'test_level_props.py' -v
tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --fixed-fps 60 --path prototype --script res://tests/level_props_test.gd
```
