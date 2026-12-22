# 分区定义

**新增一个区只需写一份数据，场景控制器、地图和通道都不用改。** EXT01 把工厂 15 区中写死的下标、区数和提示判断移到了分区定义里，原路线的行为没有变化。

| 文件 | 内容 |
| --- | --- |
| [stage_zone.gd](scripts/runtime/stage_zone.gd) | 一个区的只读定义，列出全部字段、默认值和检查规则 |
| [stage_route.gd](scripts/runtime/stage_route.gd) | 区的先后顺序，相邻两区共用前一区的出口类型 |
| [factory_zones.gd](scripts/runtime/factory_zones.gd) | 修理工厂 15 区的数据 |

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
| `spawn`、`exit`、`exit_kind` | 出生点、出口和通往下一区的方式。末区不填出口 |
| `pads`、`ladders` | 附加的单向踏板和梯子，格式为 `[中心 x, 顶面 y, 宽或高]` |
| `guards` | 守卫的位置。巡逻半径 12 px 与首次冷却 75 帧由场景统一设定 |
| `warp` | 区内传送，依次为入口和落点 |
| `boss`、`view_right` | 首领位置，以及镜头右边界。0 表示到地图边缘 |
| `floors` | 镜头按 160 px 整层停靠时，各层的左边界，从上到下 |
| `loop` | 背景循环动画，类型见 [factory_backdrop.gd](scripts/runtime/factory_backdrop.gd) |
| `hints` | 顶栏提示，取第一条符合条件的。可按角色中心坐标和楼层限定，端点不含在内 |

`cells` 的字符：`.` 空、`#` 实心、`H` 梯子、`<` 与 `>` 传送带、`^` 尖刺、`x` 深坑。自制地形用纯色块显示。

定义在创建时检查。未知字段、类型不符、行长不齐、坐标出界、编号重复或缺少出口都会列入 `Route.problems`，场景发现问题后返回标题。定义创建后不可修改，也不受调用方原数据后续改动的影响。

## 原路线没有变化的依据

BASELINE

## 限制

- 首领的飞行高度和冲刺终点仍写在 [factory_hellbat.gd](scripts/factory_hellbat.gd) 中，只适合原首领房的尺寸。
- 两种背景动画的位置写在 `factory_backdrop.gd` 中，用于其他区时位置不变。
- 路线只能依次向前。没有首领的末区暂时没有通关条件。
- 二维门和守卫仍使用本地素材，缺少素材时整个场景无法进入。
- 旧数组 `ZONES`、`PADS`、`PATROLS` 和 `LINKS` 保留为由新数据生成的只读视图，仅供现有测试使用，新代码不要引用。
