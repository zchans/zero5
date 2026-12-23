# 在游戏里试玩地图

**边改边试请用[试玩草稿](PLAYTEST.md)**，在 Tiled 里按 F9 就行。本文说明导出的关卡怎样在游戏里运行。

在仓库根目录先导出，再打开关卡场景。首次运行前先按 [CLOUD_START.md](../../CLOUD_START.md) 恢复素材和引擎。

```bash
python3 tools/level/export.py levels/demo.tmj &&
./prototype/run_prototype.sh res://scenes/level.tscn -- --level=build/levels/demo.json
```

改了地图就重新导出。`&&` 不要省：地图有错时导出会失败并保留上一次的文件，单独运行第二条命令打开的就是旧布局。过关后按重试会重新读取文件，阵亡后的重试不会。`--level` 的相对路径从仓库根目录算起。

关卡沿用[修理工厂的流程](../../prototype/FACTORY_ZONES.md)，角色、守卫、踏板、镜头、门和重试都是同一份代码。走到最后一个房间的出口就过关。

## 文件有问题时

游戏停在错误页，逐条列出文件、对象和原因，完整内容同时写到控制台。不会退回标题，也不会换成工厂。例如：

```text
demo.json：关卡：schema_version 是 2，这个版本的游戏只认 1，请用同一份项目重新导出
demo.json：intro.guard-a：这个版本的游戏还没有类型 turret
```

先查文件结构，结构没问题才查类型和引用，所以改完可能还有下一批。属性的上限和重复的字段由[导出程序](EXPORT.md)检查，手改导出文件时游戏不再查。

## 房间怎样连起来

- 从 `start` 所在的房间开始，沿出口的 `target` 依次向前。`target` 留空的出口是终点。
- 每个房间最多一个出口，不能走回已经过的房间。分支和往返由 ED11 接入。
- 没有出口通到的房间不会出现，控制台会提示。没有出口的房间可以试玩，但不能过关。
- 出口样式 `shutter`、`lock` 和 `boss` 是门，总是装在房间右边缘，对象的横坐标不起作用。从门进入的房间，出生点离左边至少 24 px，否则重试时会被门推开，控制台会提示。`lock` 要先击破房里的守卫。`ladder` 要爬梯子离开，而地图里还不能放梯子，所以房间能试玩但走不出去，顶栏和控制台都会提示。梯子由 ED13 接入。

## 新类型怎样接入

类型表登记的类型、地形、模板和属性，都要在 [level_builder.gd](../../prototype/scripts/runtime/level_builder.gd) 里有对应的写法，否则含有它们的关卡会被拒绝。[level_loader_test.gd](../../prototype/tests/level_loader_test.gd) 会逐项核对类型表，漏掉的会报错。

| 文件 | 负责什么 |
| --- | --- |
| [level_loader.gd](../../prototype/scripts/runtime/level_loader.gd) | 读文件，核对版本、字段、数值和编号 |
| [level_builder.gd](../../prototype/scripts/runtime/level_builder.gd) | 认识每种类型，把房间翻成分区定义 |
| [level_stage.gd](../../prototype/scripts/level_stage.gd) | 打开文件，显示错误页 |

巡逻半径至少为 1，因为 0 会让守卫每帧转身。需要站定的守卫由 ED15 接入，朝向也还没有登记。

坐标偏移只在场景生成对象时加一次。守卫和门使用本地素材，没有守卫和门的关卡不需要。

## 测试

```bash
G="tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --fixed-fps 60 --path prototype --script"
$G res://tests/level_loader_test.gd    # 样例逐项核对、类型表、各类错误和 400 份随机改坏的文件
$G res://tests/level_play_test.gd      # 真实按键通关、死亡重试、改一处地图后只变一处
$G res://tests/editor_demo_test.gd     # 设计者在 Tiled 里搭的前哨，按那一局的按键逐帧重走到出口
```

两个通关测试从 `levels/` 的地图现场导出，需要 `python3`。前哨的按键存在 [editor_demo.json](../../prototype/tests/fixtures/editor_demo.json)，改了 `levels/outpost.tmj` 或角色手感后要重新打一局，换法见[首版验收记录](ACCEPTANCE.md#更换样例的回放)。

## 从代码里打开

[试玩程序](PLAYTEST.md)就是这样用的。

- 打开场景前可以直接设 `level_path`，不必走命令行，`start` 可以换成别的出生点。`problems` 非空就是没有载入。
- 过关后重试会重新载入场景，路径记在静态变量 `_last_path` 里，所以同一进程里换关卡也要设 `level_path`。
- 切换配装会写入设置存档。游戏也不核对索引里的 `digest`。
- 样例里先开枪的玩家不会遇到还击，按测试的路线 333 帧通关。它只用来检查流程，不代表难度。
