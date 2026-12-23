# 让 AI 提修改方案

人选好对象和区域，AI 只能在这个范围里提出改动。每条改动先在地图的副本上试，全部合格才写出候选地图，原来的地图从不改动。本文讲文件格式和命令。

```bash
python3 tools/level/context.py levels/demo.tmj --selection 选区.json -o 说明.json      # 给 AI 看的
python3 tools/level/proposal.py levels/demo.tmj --selection 选区.json --proposal 提案.json
python3 tools/level/proposal.py levels/demo.tmj --selection 选区.json --proposal 提案.json --group delay-contact -o build/a.tmj
```

- 没保存的草稿从标准输入读取，地图写 `-`，再用 `--base` 指出图块集路径相对的目录，和[导出程序](EXPORT.md)相同。
- `--group` 只试写出的组，可以写多次。`-o` 只写新文件，已有的文件一律不覆盖。候选地图可以直接用 Tiled 打开、[试玩](PLAYTEST.md)或[检查](CHECKS.md)。
- 返回 0 表示选的组都能采纳，1 表示有问题且没有写出任何文件，2 是命令写错。`--json` 输出机器可读的结果。

## 选区

由人或编辑器写，**是权限的唯一来源**，不能交给 AI 改。

```json
{
  "schema_version": 1,
  "selection_id": "arena-east",
  "room": "east",
  "objects": ["east.guard-a", "east.guard-b"],
  "area": [240, 0, 240, 160],
  "locked": ["east.guard-b", "east.guard-a.patrol"],
  "goal": "刚落地别马上挨打，让我站着能打到"
}
```

| 字段 | 内容 |
| --- | --- |
| `schema_version`、`selection_id`、`room` | 必填。格式版本、选区编号、房间编号 |
| `objects` | 可以改动或删除的对象，写完整编号。没写的只能看 |
| `area` | 允许区域 `[左, 上, 宽, 高]`，房间内的像素，边线也算在内。默认整个房间。改动前后的位置和改动后的巡逻都要在里面。原来就超出的巡逻可以不动，也可以在原地缩小 |
| `locked` | 锁定的对象，或 `房间.对象.属性`，位置写 `at`。锁了任何一项的对象都不能删除 |
| `operations` | 开放的操作，默认 `move`、`set`、`add`、`remove` 全部 |
| `fields` | 能改的属性名，默认是类型表里允许 AI 改的全部。新增的对象里，其他属性只能是默认值。要防止删掉再新增来恢复默认值，就不要开放 `remove` |
| `limit` | 一份提案最多几步，默认 20，最多 50 |
| `goal` | 写给 AI 的要求，最多 2000 字 |

在 Tiled 里锁定的房间和图层同样算数，按检查提案那一刻的状态判断。[类型表](README.md#类型表的字段)里 `edit` 不是 `any` 的类型和属性，AI 不能改。这一版只能改点状对象，也就是守卫刷怪点，踏板和地形留给人。

## 给 AI 的说明

`context.py` 写出选中对象的现状、每个对象允许和不允许的操作、可以新增的类型和属性范围、只读的周边对象和地形、玩法规则，以及回答的格式。加 `--check 结果.json` 会附上 `check.py --json` 对这个房间的检查结果。

说明里没有文件位置、素材、截图、存档和其他房间的内容。命令会列出将共享哪些内容，发给在线服务之前先看一遍。显示名和你写的要求会原样共享。

出口通往别的房间时，只写「其他房间」。AI 改了这份说明也得不到更多权限，检查提案时会按当前地图和选区重新算一遍。

## 提案

```json
{
  "schema_version": 1,
  "base_revision": "sha256:…",
  "selection_id": "arena-east",
  "groups": [{
    "id": "delay-contact",
    "reason": "将落点旁守卫向右移 16 px",
    "ops": [{"op": "move", "id": "east.guard-a", "before": [304, 128], "after": [320, 128]}]
  }]
}
```

- `base_revision` 照抄说明里的值。它代表地图内容、类型表和选区，任何一样变了，旧提案就作废。在画布上挪动房间、隐藏图层不算改变。
- 每组单独成立，人可以只选几组。必须一起用的改动放进同一组，或者在后一组写 `"needs": ["前一组"]`。被依赖的组自己也要成立。最多 10 组。
- `reason` 是给人看的一句话，最多 200 字。

| `op` | 字段 |
| --- | --- |
| `move` | `id`，`before` 和 `after` 是改动前后的位置 |
| `set` | `id`，`field` 属性名，`before` 和 `after` 是改动前后的值 |
| `add` | `id` 没用过的完整编号，`kind`，`at`，可以有 `name`（最多 40 字）和 `properties`，没写的属性用默认值 |
| `remove` | `id`，`before` 是现在的位置 |

出现其他字段或操作时，整份提案作废。所以提案里没有地方可以写脚本、命令或文件路径。

## 检查顺序

1. 文件大小、格式、版本、步数。不合格就不往下看。
2. 选区编号和 `base_revision`。地图改过时另外列出提案要动的哪些地方已经不同。
3. 每组连同它依赖的组在一份新副本上从头做一遍：权限、锁、旧值、允许区域、属性范围、引用，再用[导出程序](EXPORT.md)的规则检查整张地图。一步不合格，整组就不能用。
4. 选中的组合在一起再做一遍。两组改了同一处就不能同时采纳。
5. 比较改动前后的关卡文件，提案以外的内容必须一点没变。

规则检查只管能不能改。改完好不好打，由[关卡检查](CHECKS.md)和试玩判断。

## 结果

| 字段 | 内容 |
| --- | --- |
| `ok`、`text` | 选中的组能否一起采纳，和给人看的一句话 |
| `groups` | 每组的 `id`、`reason`、`needs`、`chosen` 是否选中、`ok`、`changes`、`in_view`、`errors` |
| `changes` | 选中的全部改动。每条有 `group`、`op`、对象的 `id`、`name`、`kind`、`tiled_id`，`field`（位置是 `at`，新增和删除为空）、`before`、`after` 和 `text` |
| `in_view` | 可能和改动的对象同屏的其他同类对象，它们没有改，但交战情况会受影响 |
| `digest` | 候选地图导出后的摘要，和[导出](EXPORT.md)的相同 |
| `errors` | 每条有 `code`、`message`、`text`，能确定时还有 `group`、`step` 第几步、`object`、`field`、`pointer` |

| `code` | 原因 |
| --- | --- |
| `unreadable`、`too-large`、`malformed`、`unknown-field`、`unknown-operation`、`schema-version` | 提案或选区的文件读不了、超过 256 KB、缺字段、多字段、操作或版本不认识 |
| `too-many` | 步数或组数太多 |
| `other-selection`、`stale`、`conflict` | 选区不同、地图已经改过、旧值对不上 |
| `not-selected`、`not-allowed`、`locked`、`outside-area` | 不在选区、不允许 AI 改或这次没开放、已锁定、超出允许区域 |
| `outside-room` | 选区的允许区域超出房间 |
| `referenced` | 要删的对象还有别处在用 |
| `property-type`、`property-value`、`unknown-property`、`unknown-kind` | 属性或类型不对 |
| `duplicate-id`、`unknown-object`、`unknown-room` | 编号用过了，或者找不到 |
| `twice`、`no-change` | 同一处改了两次，或者没有变化 |
| `needs`、`unknown-group` | 依赖的组没有一起选、不能用或不存在 |
| `side-effect` | 提案以外的内容也变了，说明程序有错，请报告 |
| `unwritable`、`other-level` | 写不了输出文件，检查结果不是这份地图的 |

地图本身有错时，给出[导出程序](EXPORT.md#错误)的错误，不看提案。

## 给后续任务

```python
import sys
sys.path.insert(0, "tools/level")
import context, proposal
draft = context.Draft(data, "levels")                        # data 是解析好的 .tmj，不会被修改
description = context.build(draft, selection)                # 有错时抛出 validate.MapError
result, candidate = proposal.check(draft, selection, answer, ["delay-contact"])
```

- 谁能改什么只在 `context.Scope` 里写一份，说明里的 `allowed` 和提案检查都由它得出。新位置和巡逻是否越界在 `proposal.Trial` 里查。
- 新增一种操作要改 `context.py` 的 `OPERATIONS` 和 `OPERATION_NAMES`、`Scope` 的权限判断，以及 `proposal.py` 的 `_operation`、`Trial.claim` 和 `Trial` 里同名的方法，并在本文补上字段。
- `changes` 里没有名称的对象用类型名代替，不要写回地图。编辑器调用时加 `--tied --json`。
- `reason`、`name` 和 `goal` 是别人写的文字，放进会识别富文本的控件前要转义。
