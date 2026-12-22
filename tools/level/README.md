# 关卡类型表与坐标约定

地图用 [Tiled](https://www.mapeditor.org/) 编辑，存为 `levels/*.tmj`。地图里能放什么、每个属性的默认值和范围，都登记在 [catalog.json](catalog.json)。样例是 [levels/demo.tmj](../../levels/demo.tmj)，图块为原创灰盒。目前只有格式和样例，导出由 ED02 完成，游戏加载由 ED03 完成。

请用 Tiled 1.12.2。旧版 1.8.2 保存时会丢掉图层的 `class`，地图随即失效，其他版本没有试过。

```bash
python3 tools/level/catalog.py                              # 检查类型表并列出类型
python3 -B -m unittest discover -s tools/tests -p 'test_level_*.py'
```

## 地图结构

- **地图**　正交，16 × 16 px 图块，无限画布。自定义属性 `schema_version`、`level_id`、`name`。
- **房间**　顶层图层组，`class` 为 `room`，自定义属性 `id`、`width`、`height`。组偏移只决定房间在画布上摆在哪里，须为 16 的倍数，不影响房间内的任何坐标。
- **图层**　房间内按 `class` 区分 `terrain`（图块）、`objects`（对象）和 `links`（出口）。图层名只供显示，图层自身不设偏移。
- **对象**　Tiled 的 `type` 写类型名，自定义属性 `id` 写编号。Tiled 自带的数字编号和对象名都不作引用。

## 坐标和编号

- 单位为逻辑像素，向右、向下为正，原点是房间左上角。时间单位为 60 Hz 物理帧。
- 出生点、守卫和出口的坐标是脚底。踏板的 `x`、`y` 是台面左端，`y` 就是站立高度。
- 脚底到节点中心等偏移写在类型的 `runtime.offset`，只在游戏加载时加一次，地图和导出文件都不加。
- 编号用小写字母、数字和连字符，在房间内唯一，移动、排序、改名后保持不变。跨房间引用写 `房间.对象`，例如 `intro.guard-a`。
- 所有对象和图块都要落在房间范围内，对象不旋转，图块不翻转。

## 类型表的字段

| 字段 | 含义 |
| --- | --- |
| `layer`、`shape`、`anchor` | 放在哪类图层、点还是矩形、坐标指哪里 |
| `edit` | 谁能改。`any` 人和 AI，`human` 只有人，`fixed` 创建后不改。写在类型上时管新增、移动和删除 |
| `type`、`unit`、`min`、`max`、`step`、`values` | 属性的类型、单位和范围 |
| `default` 或 `required` | 二选一。等于默认值的属性不必写进地图，写了也作默认值处理 |
| `ref` | 属性值是某类对象的完整编号，空串表示没有 |
| `preview` | 画布上的颜色、轮廓，以及用哪个属性画范围 |
| `runtime` | 对应的游戏组件和坐标偏移 |

## 增加类型

新任务在 `tools/level/modules/<模块名>.json` 登记自己的类型，不改 `catalog.json`，这样并行的任务不会互相覆盖。

```json
{
  "catalog": 1, "module": "hazards", "owner": "ED13",
  "terrain": {"spikes": {"label": "尖刺", "edit": "any"}},
  "extend": {"guard": {"facing": {"label": "朝向", "type": "string", "values": ["left", "right"], "default": "left", "edit": "any"}}}
}
```

模块可以新增单位、图层、地形、模板和类型，也可以用 `extend` 给已有类型、`room` 或 `level` 加带默认值的属性。重名、覆盖已有内容或没有默认值都会报错。

## 版本

- 新增类型、地形、模板或带默认值的属性，`schema_version` 不变，旧地图仍可用。
- 改默认值、单位、坐标含义，或者删改已有属性，都要升 `schema_version`。默认值不写进地图，改了会悄悄改变旧关卡。
- 遇到 `schema_versions` 以外的版本必须停止并报错。升级在副本上做，保留原件。
- `catalog` 是类型表自身的格式版本，与地图版本无关。

## 样例的验证

- **Tiled**　在 Linux 的 1.12.2 中打开、重新导出，地图和图块集与仓库文件逐字节一致。在界面里把守卫移动 1 px 再保存，只有一行变化。
- **坐标**　编号、坐标、地形和默认值与独立手算的表一致。每条规则都有一份改坏的地图，测试能指出出错的对象或图层。
- **试玩**　用临时脚本把地图转成分区定义，真实按键从出生点打倒两名守卫、经踏板上高台、走到出口，共 403 帧，未受伤。登上高台时换 20 种巡逻时机，落地后边站边射都没有中弹。脚本未提交，正式加载属于 ED03。
- 踏板是正常路线，贴着台壁蹬墙也能上去。
- 未测 Windows 和 macOS 的 Tiled，未测样例上的死亡与重试。

## 现有元素

[ELEMENTS.md](ELEMENTS.md) 列出游戏里全部可摆放或可配置的元素，标明哪些已能写进地图、哪些还不能，以及由哪项任务接入。

## 交给 ED02 和 ED03

**ED02 导出**

- 独立手算的编号与坐标表在 [level_demo_expected.json](../tests/fixtures/level_demo_expected.json)，算法见[说明](../tests/fixtures/level_demo_expected.md)，含房间移到负坐标和半像素踏板两个例子。
- 导出时补全默认值，对象按完整编号的字符串顺序排列。整数不带小数点，半像素保留。
- 地形按行取连续格，列范围相同的相邻行合成一个矩形。
- [test_level_demo.py](../tests/test_level_demo.py) 里的读取程序只为核对样例，导出器请另写，两者才能互相验证。

**ED03 加载**

- [stage_zone.gd](../../prototype/scripts/runtime/stage_zone.gd) 的守卫只有坐标，巡逻半径和冷却由场景统一写成 12 和 75。样例的 `intro.guard-b` 用了 8 和 90，需要先扩展接口。
- 样例只有一个房间，出口没有目标，表示走到出口就过关。现有[路线](../../prototype/scripts/runtime/stage_route.gd)不允许末区带出口，也没有这种过关方式。
- 工厂场景启动时必须读到本地的门和守卫素材，缺少时回到标题。样例地图本身不含私有素材，用 `factory_guard` 模板试玩时仍需要它。
- 巡逻半径至少为 1，因为 0 会让守卫每帧转身。需要站定的守卫由 ED15 接入。朝向也还没有登记。
