# 关卡类型表与坐标约定

地图用 [Tiled](https://www.mapeditor.org/) 编辑，存为 `levels/*.tmj`。地图里能放什么、每个属性的默认值和范围，都登记在 [catalog.json](catalog.json) 与模块表（如[机关、危险区与道具](PROPS.md)）。样例是 [levels/demo.tmj](../../levels/demo.tmj)，图块为原创灰盒。[levels/outpost.tmj](../../levels/outpost.tmj) 是验收时在 Tiled 里搭出来的，经过见[首版验收记录](ACCEPTANCE.md)。[levels/junction.tmj](../../levels/junction.tmj) 有三个房间，用来示范[连接](CONNECTIONS.md)。[levels/ambush.tmj](../../levels/ambush.tmj) 示范[遭遇组和事件](ENCOUNTERS.md)。动手搭关卡见[在 Tiled 里搭关卡](../tiled/README.md)，本文讲格式。检查和导出的命令见[导出说明](EXPORT.md)，在游戏里打开见[试玩说明](PLAY.md)，让 AI 提修改方案见 [AI 助手](ASSISTANT.md)，比较和采纳见[方案说明](REVIEW.md)，提案的格式见[提案说明](PROPOSALS.md)。

请用 Tiled 1.12.2。旧版 1.8.2 保存时会丢掉图层的 `class`，地图随即失效，其他版本没有试过。

```bash
python3 tools/level/catalog.py                              # 检查类型表并列出类型
python3 -B -m unittest discover -s tools/tests -p 'test_level_*.py'
```

## 地图结构

- **地图**　正交，16 × 16 px 图块，无限画布，图块数据用 Tiled 的 CSV 格式。自定义属性有 `schema_version`、`level_id`、`name`，以及 `start`，写进入关卡时用的出生点。
- **房间**　顶层只能是图层组，每组一个房间，`class` 为 `room`，自定义属性有 `id`、`width`、`height`，显示名用图层组名。组偏移只决定房间在画布上摆在哪里，须为 16 的倍数，不影响房间内的任何坐标。宽高都不超过 16384 px。
- **图层**　房间内按 `class` 区分 `terrain`（图块）、`objects`（对象）、`links`（出口）和 `events`（遭遇组和事件），每种最多一层。图层名只供显示，图层自身不设偏移。
- **地形**　图块在图块集里的类别写地形名，如 `solid`。不放图块就是空的。可以用多个图块集，图块不翻转。
- **对象**　Tiled 的类别写类型名，自定义属性 `id` 写编号。Tiled 自带的数字编号和对象名都不作引用。不旋转，不用 Tiled 的对象模板。名称都只有一行。
- 图层和对象在 Tiled 里隐藏只影响编辑时的显示，照样导出。

## 坐标和编号

- 单位为逻辑像素，向右、向下为正，原点是房间左上角。时间单位为 60 Hz 物理帧。
- 出生点、守卫和出口的坐标是脚底，也就是脚下地面的 y。踏板是矩形，上边就是站立的台面。
- 坐标和尺寸都是整数像素。图块和对象都要在房间内，点的坐标须小于房间的宽和高。
- 编号用小写字母、数字和连字符，以字母开头。房间编号在关卡内唯一，对象编号在房间内唯一，移动、排序、改名后保持不变。引用一律写 `房间.对象`，例如 `intro.guard-a`。
- `runtime.offset` 是从地图坐标到游戏节点的偏移，矩形从上边中点算起。只在游戏加载时加一次，地图和导出文件都不加。

## 类型表的字段

| 字段 | 含义 |
| --- | --- |
| `label` | 显示给人看的名称 |
| `layer`、`shape`、`anchor` | 放在哪类图层、点还是矩形、坐标指哪里 |
| `edit` | 谁能改。`any` 人和 AI，`human` 只有人，`fixed` 创建后不改。写在类型上管新增、移动和删除，写在属性上只管这个值 |
| `height`、`min_width`、`min_height` | 矩形的固定高度、最小宽度和最小高度。不写 `height` 的矩形是区域，宽高都能改 |
| `type`、`unit`、`min`、`max`、`step`、`values` | 属性的类型、单位和范围。`values` 写 `templates` 时，取该类型的全部模板 |
| `labels` | `values` 里每个值显示给人看的名称 |
| `format` | `id` 表示值要符合编号规则 |
| `default` 或 `required` | 二选一。等于默认值的属性不必写进地图，写了也作默认值处理。登记为小数的属性写成整数也可以 |
| `ref`、`scope` | 属性值是某类对象的完整编号，空串表示没有。可以写几类，如 `["encounter", "boss"]`。`scope` 写 `room` 时只能指向同一个房间里的对象 |
| `preview` | 画布上的颜色、轮廓，以及用哪个属性画范围 |
| `runtime` | 对应的游戏组件和坐标偏移 |
| `cell` | 该地形在[分区定义](../../prototype/FACTORY_ZONES.md)里的字符 |
| `tileset` | 可选。画这种地形的图块集，第一次画时加进地图 |
| `assets` | `local` 表示要用本地素材 |

## 增加类型

新任务在 `tools/level/modules/<模块名>.json` 登记自己的类型，不改 `catalog.json`，这样并行的任务不会互相覆盖。登记后还要[在游戏里接入](PLAY.md#新类型怎样接入)，否则含有它的关卡能导出却打不开。面板会自动列出新类型，画布颜色要加到 `zero5.tiled-project`。

```json
{
  "catalog": 1, "module": "hazards", "owner": "ED13",
  "terrain": {"spikes": {"label": "尖刺", "edit": "any", "cell": "^", "tileset": "levels/spikes.tsj", "runtime": "prototype/scripts/runtime/factory_map.gd"}},
  "extend": {"guard": {"facing": {"label": "朝向", "type": "string", "values": ["left", "right"], "default": "left", "edit": "any"}}}
}
```

模块可以新增单位、图层、地形、模板和类型，也可以用 `extend` 给已有类型、`room` 或 `level` 加带默认值的属性。重名、覆盖已有内容或没有默认值都会报错，并指出文件和条目。文件名的先后不影响结果。

新地形的图块放在模块自己的图块集里，不要加进 `greybox.png`，那张图变大会让嵌有图块集的旧地图失效。路径等新形状、列表等新属性类型目前没有，由第一个需要的任务加到 `catalog.py` 并补测试。

## 版本

- 新增类型、地形、模板或带默认值的属性，`schema_version` 不变，旧地图仍可用。
- 改默认值、单位、坐标含义，或者删改已有属性，都要升 `schema_version`。默认值不写进地图，改了会悄悄改变旧关卡。
- 遇到 `schema_versions` 以外的版本必须停止并报错。升级在副本上做，保留原件。
- `catalog` 是类型表自身的格式版本，与地图版本无关。

## 样例的验证

- **Tiled**　在 Linux 的 1.12.2 中打开、重新导出，地图和图块集与仓库文件逐字节一致。守卫位置定稿前，在界面里把守卫移动 1 px 再保存，只有一行变化。
- **坐标**　编号、坐标、地形和默认值与独立手算的表一致。测试里有一组改坏的地图，读取程序能指出出错的对象或图层。正式的检查见[导出说明](EXPORT.md)。
- **试玩**　用临时脚本把地图转成分区定义，真实按键从出生点打倒两名守卫、经踏板上高台、走到出口，共 403 帧，未受伤。登上高台时换 20 种巡逻时机，落地后边站边射都没有中弹。这段脚本未提交，正式的通关测试见[试玩说明](PLAY.md)。
- 踏板是正常路线，贴着台壁蹬墙也能上去。
- 未测 Windows 和 macOS 的 Tiled。

## 现有元素

[ELEMENTS.md](ELEMENTS.md) 列出游戏里全部可摆放或可配置的元素，标明哪些已能写进地图、哪些还不能，以及由哪项任务接入。
