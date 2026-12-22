# 分区定义

**新增一个区只需写一份数据，场景控制器、地图和通道都不用改。** EXT01 把工厂 15 区中写死的下标、区数和提示判断移到了分区定义里，原路线的行为没有变化。

| 文件 | 内容 |
| --- | --- |
| [stage_zone.gd](scripts/runtime/stage_zone.gd) | 一个区的只读定义，列出全部字段、默认值和检查规则 |
| [stage_route.gd](scripts/runtime/stage_route.gd) | 区的先后顺序，相邻两区共用前一区的出口类型 |
| [factory_zones.gd](scripts/runtime/factory_zones.gd) | 修理工厂 15 区的数据 |
| [rework_zones.gd](scripts/runtime/rework_zones.gd) | [返修支线](REWORK_LINE.md)九区的数据，全用字符地形写成 |
| [factory_skin.gd](scripts/runtime/factory_skin.gd) | 给字符地形套上原版图块 |

[场景](scripts/repair_lab.gd)、[地图](scripts/runtime/factory_map.gd)和[通道](scripts/runtime/factory_passage.gd)只从这里读取各区差异。

## 新增一个区

下例是一间单屏房，有地面、尖刺、踏板和一名守卫，出口是二维门。

```gdscript
const Route := preload("res://scripts/runtime/stage_route.gd")
const Zone := preload("res://scripts/runtime/stage_zone.gd")
const Factory := preload("res://scripts/runtime/factory_zones.gd")
const NEW := {
	"id": "test-a", "name": "测试区",
	"cells": [
		"...............",
		"...............",
		"...............",
		"...............",
		"...............",
		"...............",
		"...............",
		"...............",
		"...............",
		"#####^^########",
	],
	"spawn": Vector2(40,144), "exit": Vector2(202,144), "exit_kind": Zone.Exit.SHUTTER,
	"pads": [[96,112,40]],
	"guards": [Vector2(184,144)],
	"hints": [{"text": ["跳过尖刺"]}],
}

var stage = load("res://scenes/repair_lab.tscn").instantiate()
stage.route = Route.new(Factory.SPECS.slice(0,1) + [NEW] + Factory.SPECS.slice(1))
```

路线要在场景进入节点树之前设好。门牌编号、顶栏区数和前后区的提示随路线自动更新。

## 字段

坐标以本区左上角为原点，单位 px。出生点、出口、守卫和传送口都填脚底位置，踏板和梯子填顶面高度。

| 字段 | 含义 |
| --- | --- |
| `id`、`name` | 稳定且不重复的编号，以及顶栏和出口显示的名称 |
| `screens` | 原版画面编号的矩阵，0 表示空格。需要本地素材 |
| `cells` | 自制地形，每个字符代表一个 16 px 格，与 `screens` 二选一 |
| `art` | 字符地形的外观，留空为纯色块，写法见[套用原版图块](#套用原版图块) |
| `spawn`、`exit`、`exit_kind` | 出生点、出口和通往下一区的方式。末区不填出口 |
| `pads`、`ladders` | 附加的单向踏板和梯子，格式为 `[中心 x, 顶面 y, 宽或高]` |
| `guards` | 守卫的位置。巡逻半径 12 px 与首次冷却 75 帧由场景统一设定 |
| `foes` | 其他敌人，格式为 `[名称, 位置]`。`mettaur` 是头盔虫，填脚底。`batring` 是蝙蝠环，填中心。封锁门要等它们也被击破 |
| `warp` | 区内传送，依次为入口和落点 |
| `boss`、`view_right` | 首领位置，以及镜头右边界。0 表示到地图边缘 |
| `floors` | 镜头按 160 px 整层停靠时，各层的左边界，从上到下 |
| `loop` | 背景循环动画，类型见 [factory_backdrop.gd](scripts/runtime/factory_backdrop.gd) |
| `hints` | 顶栏提示，取第一条符合条件的。可按角色中心坐标和楼层限定，端点不含在内 |

`cells` 的字符：`.` 空、`#` 实心、`H` 梯子、`<` 与 `>` 传送带、`^` 尖刺、`x` 深坑、`=` 梯口两侧的窄台。

定义在创建时检查。未知字段、类型不符、行长不齐、坐标出界、编号重复、缺少出口或首领区带有出口等问题都会列入 `Route.problems`，场景发现问题后返回标题。定义创建后不可修改，也不受调用方原数据后续改动的影响。

## 套用原版图块

`art` 只要不为空，地面、墙、顶、台沿、传送带、梯子和尖刺就会按相邻格自动选用原版图块。对应关系统计自原版画面，只影响外观，碰撞仍由字符决定。

```gdscript
"art": {
	"back": [[3, Rect2i(0,1,15,7), Rect2i(1,1,33,7)]],
	"front": [[26, Rect2i(14,0,1,10), Rect2i(14,0,1,10)]],
}
```

- 每项依次为原版画面编号、取用范围、目标范围，单位都是格。目标更大时重复铺满。
- `back` 是背景，画在地形后面。原版里能站的格子会自动略过，免得看起来像踏板。
- `front` 盖在地形上，用于门柱等。二维门两侧可取 26 屏的第 0 列和第 14 列。
- 深坑 `x` 没有对应图块，只露出背景。

独立成关时，照 [rework_line.gd](scripts/rework_line.gd) 建一个场景并写上关名，结算和重试就都属于这一关。

## 原路线没有变化的依据

基线在改动前的 main `7def954` 上录制，再用同一份[测试](tests/factory_zone_baseline_test.gd)检查新代码。

- **逐区构建**　15 区的地形、碰撞体、踏板、梯子、守卫、首领、镜头边界、背景循环和音乐全部一致。来自本地素材的地形、碰撞体和图像只存数量与摘要。
- **顶栏提示**　沿横向和纵向逐像素取样，提示切换的位置精确到 0.5 px。
- **完整通关**　原输入回放 9,093 帧，角色、镜头、敌人、首领和弹体的逐帧状态一致。
- **画面**　新旧代码在 15 区各屏截图，共 63 张，逐像素相同。截图脚本未提交。

分别改动 1 px 踏板、守卫、出生点或传送落点，改动提示分界、出口类型、首领镜头边界、守卫冷却或去掉背景循环，这份测试都会失败并指出区号和字段。确需改变某区时，用下列命令重录基线，并在提交前核对差异。

```bash
./prototype/run_prototype.sh --headless --fixed-fps 60 --script res://tests/factory_zone_baseline_test.gd -- record
```

## 新增测试区的验收

[factory_new_zone_test.gd](tests/factory_new_zone_test.gd) 只写数据，不改通用流程，在四档帧率下摘要一致。

- 在 01 与 02 区之间插入一个两屏测试区，用真实按键走完踩刺、重试、上踏板、击破守卫和过门。
- 另用六个新区组成一条路线，覆盖其余字段，并走过梯井、下落口、短廊、侧弯和封锁门五种出口，最后击破首领通关。加上前一项的二维门，只有首领门未在新区中测试。首领用直接伤害击破，不经过射击。
- 在工厂 15 区前插入一个新区，各区内容除编号和 01 区的入口外完全不变。
- 36 种错误定义逐一被指出。

## 限制

- 检查只看数据本身，不判断能否走通。出生点落在墙内、梯井出口附近没有梯子等问题要靠试玩发现。
- 二维门总是装在本区右边缘，与 `exit` 的横坐标无关。
- 首领的飞行高度和冲刺终点仍写在 [factory_hellbat.gd](scripts/factory_hellbat.gd) 中，只适合原首领房的尺寸。
- 两种背景动画的位置写在 `factory_backdrop.gd` 中，用于其他区时位置不变。
- 路线只能依次向前。没有首领的末区暂时没有通关条件。
- 结算画面显示路线的关名，默认为修理工厂。临时给 `repair_lab.tscn` 换路线时，结算后重试会回到工厂原路线，独立场景没有这个问题。
- 二维门和守卫仍使用本地素材，缺少素材时整个场景无法进入。
- 旧数组 `ZONES`、`PADS`、`PATROLS` 和 `LINKS` 保留为由新数据生成的只读视图，仅供现有测试使用，新代码不要引用。
