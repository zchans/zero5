# 导出和检查地图

地图画好后，用这两条命令检查和导出。游戏只读导出的文件，不读 `.tmj`。导出文件随时可以重做，不要手改。

```bash
python3 tools/level/validate.py levels/demo.tmj     # 只检查，不写文件
python3 tools/level/export.py levels/demo.tmj       # 检查并导出到 build/levels/demo.json
```

- 地图有错就不导出，上次导出的文件保持原样。一次列出全部错误。
- 同一份内容每次导出都逐字节相同。在画布上挪动房间、调整图层或对象顺序、隐藏、锁定、换区块划分、改文件名，都不影响结果。
- `-o` 指定输出位置，`--json` 输出机器可读的结果。返回值 0 为成功，1 为地图有错，2 为命令写错。

没保存的地图可以从标准输入读取，`--base` 写图块集路径相对的目录。

```bash
python3 tools/level/export.py - --base levels --name levels/demo.tmj < 快照.tmj
```

## 关卡文件

固定样例是 [level_demo.json](../tests/fixtures/level_demo.json) 和 [level_two_rooms.json](../tests/fixtures/level_two_rooms.json)。

| 字段 | 含义 |
| --- | --- |
| `format`、`schema_version` | `zero5-level` 和地图格式版本，读取方要先核对 |
| `id`、`name`、`start` | 关卡编号、名称、进入关卡用的出生点 |
| `rooms[].id`、`name`、`size` | 房间编号、显示名、宽高 |
| `rooms[].terrain[]` | `kind` 地形名，`rect` 为 `[左, 上, 宽, 高]` |
| `rooms[].objects[]` | `id` 完整编号，`kind` 类型，`name` 显示名，`at` 坐标，矩形另有 `size` |
| `properties` | 其余登记过的属性，默认值已填好 |

- 坐标都从房间左上角算起，单位为整数像素。`runtime.offset` 没有加进去，由游戏加载时加。
- 房间和对象按编号排序，地形按上边、左边排序。整数不带小数点。
- 每种地形分开处理。每行连续的格子算一段，起止列相同的上下相邻段合成一个矩形，所以矩形互不重叠。
- 不含画布位置、Tiled 编号和图块外观。需要外观时由 ED14 扩展格式。

## 索引文件

与关卡文件同名，后缀为 `.index.json`，用来从试玩结果找回地图里的对象。每个房间和对象记录 Tiled 编号、图层、画布坐标，以及在 `.tmj` 里的 JSON 指针。`digest` 是关卡文件的 SHA-256，两者对不上说明索引过期。

索引随画布排版变化，关卡文件不变。

## 错误

加 `--json` 时，每条错误都有 `code`、`message` 和 `pointer`，能确定时还有 `room`、`object`、`tiled_id`、`layer`、`property`、`value`、`canvas`。编号重复时 `others` 列出另外几处。图块错误用 `cells` 列出前 10 格，`count` 为总数。

| `code` | 原因 |
| --- | --- |
| `unreadable`、`malformed` | 文件读不了，或者结构残缺 |
| `catalog` | 类型表本身有错 |
| `unwritable` | 地图没错，但输出文件写不了 |
| `schema-version` | 版本缺失或不认识，此时不再检查其他内容 |
| `map-format`、`tileset`、`tile-data` | 地图设置、图块集或图块层格式不对 |
| `missing-property`、`unknown-property`、`property-type`、`property-value` | 自定义属性缺失、未登记、类型不对或超出范围 |
| `unknown-layer`、`duplicate-layer`、`room-offset`、`layer-offset` | 图层放错、重复，或者偏移不对 |
| `unknown-tile`、`flipped-tile`、`tile-outside-room` | 图块没有登记地形、被翻转，或者超出房间 |
| `unknown-kind`、`wrong-layer`、`wrong-shape`、`wrong-size` | 对象类别、图层、形状或尺寸不对 |
| `rotated`、`not-whole-px`、`outside-room` | 对象旋转过、不在整数像素上，或者超出房间 |
| `duplicate-id`、`bad-reference` | 编号重复，或者引用的对象不存在、类型不对 |

## 在其他工具中使用

```python
import export, validate                                  # 目录 tools/level
level, errors = validate.check(data, "levels")           # data 是解析好的 .tmj，不会被修改
level_text, index_text = export.export(data, "levels")   # 有错时抛出 validate.MapError
```

检查只管格式。能不能跳过去、敌人是否打得太早，由 ED06 检查。
