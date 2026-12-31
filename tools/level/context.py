#!/usr/bin/env python3
"""Describes a selection of a Tiled map to an AI: what it may change, and what is around it.

    python3 tools/level/context.py levels/demo.tmj --selection SELECTION.json [-o CONTEXT.json] [--json]
    python3 tools/level/context.py - --base levels --selection SELECTION.json < draft.tmj

The selection is written by the person or the editor and is the only source of permission,
see PROPOSALS.md. proposal.py works out the same permissions again from the map and the
selection, so changing the context gives nobody more.
"""
import argparse
import hashlib
import json
from pathlib import Path
import sys
import unicodedata

sys.path.insert(0, str(Path(__file__).resolve().parent))
import catalog  # noqa: E402
import export  # noqa: E402
import play  # noqa: E402
import validate  # noqa: E402

FORMAT, VERSION = "zero5-context", 1
VIEW = (240, 160)
# What a proposal can hold: the fields of each operation, and those that may be left out.
OPERATIONS = {
    "move": ({"id", "before", "after"}, set()),
    "set": ({"id", "field", "before", "after"}, set()),
    "add": ({"id", "kind", "at"}, {"name", "properties"}),
    "remove": ({"id", "before"}, set()),
}
OPERATION_NAMES = {"move": "移动", "set": "改属性", "add": "新增", "remove": "删除"}
LIMIT, MOST = 20, 50  # operations in a proposal: by default, and what a selection can allow
GROUPS = 10      # in a proposal
REASON, NAME = 200, 40       # letters of the reason of a group, and of the name of a new object
FILE_LIMIT = 256 * 1024      # bytes of a selection or a proposal


class Problems(list):
    def add(self, code, message, pointer="", **where):
        self.append({"code": code, "message": validate.utf8_safe(message), "pointer": pointer,
                     **{key: value for key, value in where.items() if value is not None}})

    def stop(self):
        if self:
            raise validate.MapError(list(self))


# --- reading JSON that somebody else wrote --------------------------------------------
# Each check gives the reason why a value cannot be used, or an empty string.

def shown(value):
    """A value of somebody else for a message: short, and without anything that a terminal obeys."""
    whole = json.dumps(value, ensure_ascii=False)
    return "".join(c if c.isprintable() else "\\u%04x" % ord(c) for c in whole[:60]) + "…" * (len(whole) > 60)


def text(most, lines=False):
    def check(value):
        if not isinstance(value, str):
            return "应为文本"
        if len(value) > most:
            return "最多 %d 个字" % most
        # Format characters can reverse or hide what a person reads. One of them joins emojis.
        fine = "\u200d\r\n\t" if lines else "\u200d"
        if any(unicodedata.category(c) in ("Cc", "Cf", "Cs", "Zl", "Zp") for c in value if c not in fine):
            return "不能含控制字符" if lines else "只能是一行文字，不能含控制字符"
        return "" if value.strip() else "不能为空"
    return check


def own_id(value):
    return "" if isinstance(value, str) and catalog.ID.fullmatch(value) else "应为编号，只含小写字母、数字和连字符，以字母开头"


def full_id(value):
    parts = value.split(".") if isinstance(value, str) else []
    return "" if len(parts) == 2 and not any(map(own_id, parts)) else "应为“房间.对象”形式的完整编号"


def numbers(count):
    def check(value):
        fine = isinstance(value, list) and len(value) == count and all(
            type(n) in catalog.NUMBER and abs(n) <= catalog.LIMIT and n == int(n) for n in value)
        return "" if fine else "应为 %d 个整数" % count
    return check


def entries(check, most, least=0):
    def check_all(value):
        if not isinstance(value, list) or not least <= len(value) <= most:
            return "应为列表，%s最多 %d 项" % ("至少 %d 项，" % least if least else "", most)
        return next((problem for problem in map(check, value) if problem), "") or (
            "有重复的项" if len({json.dumps(item) for item in value}) < len(value) else "")
    return check_all


def anything(_value):
    return ""


def shape(node, needed, optional, pointer, problems, **where):
    """Whether an object has exactly these fields. The two map a name to its check."""
    if not isinstance(node, dict):
        problems.add("malformed", "应为 JSON 对象", pointer, **where)
        return False
    before = len(problems)
    for name in node:
        if name not in needed and name not in optional:
            problems.add("unknown-field", "不认识的字段 %s" % shown(name), pointer, **where)
    for name, check in {**needed, **optional}.items():
        if name not in node:
            if name in needed:
                problems.add("malformed", "缺少字段 %s" % name, pointer, **where)
        elif check(node[name]):
            problems.add("malformed", "%s %s" % (name, check(node[name])), "%s/%s" % (pointer, name), **where)
    return len(problems) == before


def read(path, what, most=FILE_LIMIT):
    """The JSON object in a file. Raises validate.MapError."""
    problems = Problems()
    try:
        with open(path, "rb") as file:
            raw = file.read(most + 1)
    except OSError as error:
        problems.add("unreadable", "读不到%s：%s" % (what, error.strerror))
        problems.stop()
    return parse(raw, what, most)


def parse(raw, what, most=FILE_LIMIT):
    problems = Problems()
    if len(raw) > most:
        problems.add("too-large", "%s超过 %d KB" % (what, most // 1024))
        problems.stop()
    data, errors = validate.parse(raw)
    for error in errors:
        problems.add(error["code"], "%s%s" % (what, error["message"]))
    if not errors and not isinstance(data, dict):
        problems.add("malformed", "%s应为 JSON 对象" % what)
    problems.stop()
    try:  # Python reads more than others do
        json.dumps(data, ensure_ascii=False, allow_nan=False).encode("utf-8")
    except ValueError:
        problems.add("malformed", "%s里有 NaN、Infinity 或残缺的字符" % what)
    problems.stop()
    return data


def version(node, what, problems):
    if type(node.get("schema_version")) is not int or node["schema_version"] != VERSION:
        problems.add("schema-version", "%s的 schema_version 应为 %d，不认识的版本不会读取" % (what, VERSION), "/schema_version")
        problems.stop()


# --- the map as it is now -------------------------------------------------------------

def walk(data, pointer):
    """Every part of a map on the way to a JSON pointer of validate.py, the target last."""
    found = [data]
    for key in pointer.split("/")[1:]:
        found.append(found[-1][int(key) if isinstance(found[-1], list) else key])
    return found


class Draft:
    """Raises validate.MapError for a map that cannot be exported."""

    def __init__(self, data, base):
        level, errors = validate.check(data, base)
        if errors:
            raise validate.MapError(errors)
        self.data, self.base, self.level = data, base, level
        self.registry = catalog.load()
        self.digest = export.digest(export.text_of(level))
        self.rooms = {room["id"]: room for room in level.data["rooms"]}
        self.objects = {item["id"]: item for room in level.data["rooms"] for item in room["objects"]}

    def locked(self, pointer):
        """The name of the locked layer around this place, or None."""
        return next((part.get("name") or "" for part in walk(self.data, pointer) if isinstance(part, dict) and part.get("locked") is True), None)

    def layer(self, room_id, role):
        """The pointer to the layer of a room that holds these objects, or None."""
        room = self.level.rooms[room_id]["pointer"]
        layers = walk(self.data, room)[-1].get("layers", [])
        return next(("%s/layers/%d" % (room, index) for index, layer in enumerate(layers) if layer.get("class") == role), None)

    def references(self, target):
        """What names this object: full ids, and "" for the level itself."""
        found = [""] if self.level.data["start"] == target else []
        for item in self.objects.values():
            specs = self.registry["kinds"][item["kind"]]["properties"]
            if any("ref" in specs[name] and value == target for name, value in item["properties"].items()):
                found.append(item["id"])
        return found


# --- what a selection allows ------------------------------------------------------------

class Scope:
    """The permissions of a selection on a draft. Raises validate.MapError if it does not fit."""

    def __init__(self, draft, selection):
        problems = Problems()
        if isinstance(selection, dict):
            version(selection, "选区", problems)
        shape(selection, {"schema_version": anything, "selection_id": own_id, "room": own_id}, {
            "objects": entries(full_id, 200), "area": numbers(4), "goal": text(2000, lines=True),
            "operations": entries(lambda name: "" if isinstance(name, str) and name in OPERATIONS else "可选 " + "、".join(OPERATIONS), len(OPERATIONS), 1),
            "fields": entries(text(60), 50), "locked": entries(text(200), 200),
            "limit": lambda value: "" if type(value) is int and 1 <= value <= MOST else "应为 1 到 %d 的整数" % MOST,
        }, "", problems)
        problems.stop()
        self.draft, self.selection = draft, selection
        self.room = draft.rooms.get(selection["room"])
        if self.room is None:
            problems.add("unknown-room", "地图里没有房间 %s" % selection["room"], "/room")
            problems.stop()
        width, height = self.room["size"]
        self.area = selection.get("area", [0, 0, width, height])
        left, top, wide, high = self.area
        if wide < 1 or high < 1 or left < 0 or top < 0 or left + wide > width or top + high > height:
            problems.add("outside-room", "允许区域 %s 超出房间，房间为 %d × %d px" % (self.area, width, height), "/area", room=self.room["id"])
        self.objects = selection.get("objects", [])
        self.operations = selection.get("operations", list(OPERATIONS))
        self.limit = selection.get("limit", LIMIT)
        for index, name in enumerate(self.objects):
            if name not in draft.objects or name.split(".")[0] != self.room["id"]:
                problems.add("unknown-object", "房间 %s 里没有选中的对象 %s" % (self.room["id"], name), "/objects/%d" % index)
        known = {name for kind in draft.registry["kinds"].values() for name in kind["properties"]}
        for index, name in enumerate(selection.get("fields", [])):
            if name not in known:
                problems.add("unknown-property", "没有登记名为 %s 的属性" % name, "/fields/%d" % index)
        self.locks = {}  # full id -> the fields that are locked, None for all of it
        for index, lock in enumerate(selection.get("locked", [])):
            name, _, field = lock.partition(".")[2].partition(".")
            name = "%s.%s" % (lock.partition(".")[0], name)
            item = draft.objects.get(name)
            if item is None or field and field != "at" and field not in item["properties"]:
                problems.add("unknown-object", "锁定的 %s 不存在，写“房间.对象”或“房间.对象.属性”，位置写 at" % lock, "/locked/%d" % index)
                continue
            if not field:
                self.locks[name] = None
            elif self.locks.get(name, ()) is not None:
                self.locks.setdefault(name, set()).add(field)
        problems.stop()

    def revision(self):
        """Stands for the level, the registry and this selection. Any change to one of them gives another."""
        registry = {key: value for key, value in self.draft.registry.items() if key != "modules"}
        known = json.dumps([self.draft.digest, registry, self.selection], ensure_ascii=False, sort_keys=True)
        return "sha256:" + hashlib.sha256(known.encode("utf-8", "replace")).hexdigest()

    def editable(self, name):
        """Whether a proposal can change a property of some kind at all."""
        return "fields" not in self.selection or name in self.selection["fields"]

    def kind_refusal(self, kind):
        spec = self.draft.registry["kinds"].get(kind)
        if spec is None:
            return "unknown-kind", "没有登记类型 %s" % kind
        if spec["edit"] != "any":
            return "not-allowed", "%s只能由人修改" % spec["label"]
        if spec["shape"] != "point":
            return "not-allowed", "这个版本的提案还不能改%s" % spec["label"]
        return None

    def field_refusal(self, kind, field):
        spec = self.draft.registry["kinds"][kind]["properties"].get(field)
        if spec is None:
            return "unknown-property", "%s没有属性 %s" % (self.draft.registry["kinds"][kind]["label"], shown(field))
        if spec["edit"] != "any":
            return "not-allowed", "%s只能由人修改" % spec["label"]
        if not self.editable(field):
            return "not-allowed", "这次没有开放修改%s" % spec["label"]
        return None

    def add_refusal(self, kind):
        """(code, reason) why nothing of this kind can be added, or None."""
        if "add" not in self.operations:
            return "not-allowed", "这次没有开放新增"
        refusal = self.kind_refusal(kind)
        if refusal:
            return refusal
        role = self.draft.registry["kinds"][kind]["layer"]
        pointer = self.draft.layer(self.room["id"], role)
        if pointer is None:
            return "not-allowed", "房间里没有“%s”图层" % self.draft.registry["layers"][role]["label"]
        layer = self.draft.locked(pointer)
        return None if layer is None else ("locked", "“%s”已锁定" % layer)

    def refusal(self, operation, name, field=None):
        """(code, reason) why this object cannot be changed in this way, or None."""
        item = self.draft.objects.get(name)
        if item is None:
            return "unknown-object", "地图里没有这个对象"
        if name not in self.objects:
            return "not-selected", "这个对象不在选区里"
        refusal = self.kind_refusal(item["kind"])
        if refusal:
            return refusal
        if operation not in self.operations:
            return "not-allowed", "这次没有开放%s" % OPERATION_NAMES[operation]
        if operation == "set" and self.field_refusal(item["kind"], field):
            return self.field_refusal(item["kind"], field)
        if not self.holds(item["at"]):
            return "outside-area", "对象现在的位置 %s 不在允许区域里" % spot(item["at"])
        layer = self.draft.locked(self.draft.level.objects[name]["pointer"])
        if layer is not None:
            return "locked", "“%s”已锁定" % layer
        if name in self.locks:
            fields = self.locks[name]
            if fields is None:
                return "locked", "这个对象已锁定"
            # Removing the object would get around the lock.
            held = fields if operation == "remove" else fields & {"at" if operation == "move" else field}
            if held:
                return "locked", "%s已锁定" % "、".join(self.label(item["kind"], key) for key in sorted(held))
        if operation == "remove":
            users = self.draft.references(name)
            if users:
                return "referenced", "还有别处用到它：%s" % "、".join(user or "关卡起点" for user in users)
        return None

    def label(self, kind, field):
        return "位置" if field == "at" else self.draft.registry["kinds"][kind]["properties"][field]["label"]

    def holds(self, point):
        left, top, width, height = self.area
        return left <= point[0] <= left + width and top <= point[1] <= top + height

    def reach(self, item):
        """From x to x: where the object moves to by itself, such as the patrol of a guard."""
        name = self.draft.registry["kinds"][item["kind"]].get("preview", {}).get("range")
        way = item["properties"].get(name, 0) if name else 0
        return item["at"][0] - way, item["at"][0] + way


def spot(point):
    return "(%s, %s)" % tuple(point)


# --- what the AI gets --------------------------------------------------------------------

RULES = [  # test_level_context.py compares the numbers with the scripts of the game
    "坐标是房间内的整数像素，向右、向下为正。守卫的位置是脚底，也就是脚下地面的 y。时间单位是 60 Hz 的帧。",
    "玩家的画面是 240 × 160 px，顶部 16 px 是状态栏。",
    "守卫在脚点左右各走一个巡逻半径，整段都要有地面，身体宽 18、高 30 px，不能碰到地形，可以从踏板下面走过。两名守卫的巡逻范围连身体不要重叠，否则看起来只有一名。",
    "踏板的 at 是左上角，上边是站立的台面，能从下面跳上去。踏板不挡身体，但会挡住玩家的子弹。",
    "玩家从进房间的那一边过来，在离守卫 56 到 96 px 的地方站着和跑着都要能打到，子弹要和守卫重叠至少 4 px。",
    "一屏里最多 2 名守卫。",
    "守卫以每秒 28 px 来回走。它面朝玩家、左右相距不超过 105 px、脚底高低差不超过 23 px、两者都在画面里、中间没有地形时才开火，"
    "先站定瞄准 12 帧，这期间玩家离开范围就取消。子弹从脚底上方 21 px 水平飞出，每秒 120 px。两枪至少隔 107 帧，改不了。",
    "cooldown 是第一枪之前至少要等的帧数，从玩家进房间就开始倒数，归了遭遇组的从出现那一帧开始，和看没看见玩家无关。",
    "group 是守卫归的遭遇组，空着就是进房间时已经在。归了组的守卫等这组开始才出现，按 wave 从小到大，一波清完再来下一波，"
    "不同波次不会同时在场，同一波里同时在场的不超过这组的 limit。",
    "玩家每秒跑 120 px，普通子弹最快每 10 帧一发，每秒飞 285 px，没有地形和踏板挡着就能打到画面边缘，3 发打倒一名守卫。碰到守卫的身体也会受伤。",
    "area 是 [左, 上, 宽, 高]。改动前后的位置和改动后的整段巡逻都要在里面。",
    "每组单独成立，人会只选其中几组。必须一起用的改动放进同一组。确实要依赖前面的组时写 \"needs\": [\"那组的 id\"]。",
]


def _property(spec):
    return {key: spec[key] for key in ("label", "type", "unit", "min", "max", "step", "values", "default") if key in spec}


def _overlaps(rect, item):
    left, top, width, height = rect
    wide, high = item.get("size", (0, 0))
    return left <= item["at"][0] + wide and item["at"][0] <= left + width and top <= item["at"][1] + high and item["at"][1] <= top + height


def _cut(rect, frame):
    left, top = max(rect[0], frame[0]), max(rect[1], frame[1])
    right, low = min(rect[0] + rect[2], frame[0] + frame[2]), min(rect[1] + rect[3], frame[1] + frame[3])
    return [left, top, right - left, low - top] if right > left and low > top else None


def _findings(result, scope, problems):
    """The findings of check.py --json on this room, without where a record is."""
    if result.get("digest") != scope.draft.digest or not isinstance(result.get("findings"), list):
        problems.add("other-level", "检查结果不是这份地图的，请重新检查")
        problems.stop()
    found = []
    try:
        for finding in result["findings"]:
            if finding["room"] != scope.room["id"]:
                continue
            record = (finding.get("played") or {}).get("record")
            name = Path(record).parent.name if record else None
            found.append({key: finding[key] for key in ("rule", "level", "objects", "at", "title") if key in finding})
            found[-1]["lines"] = [line.replace("试玩 %s " % name, "试玩") if name else line for line in finding["lines"]]
    except (AttributeError, KeyError, TypeError):
        problems.add("malformed", "检查结果不是 check.py --json 写的")
        problems.stop()
    return found


def _described(item, registry):
    """An object without the names of other rooms."""
    found = {key: item[key] for key in ("id", "kind", "name", "at", "size") if key in item}
    specs, room = registry["kinds"][item["kind"]]["properties"], item["id"].split(".")[0]
    found["properties"] = {name: "其他房间" if "ref" in specs[name] and value and value.split(".")[0] != room else value
                           for name, value in item["properties"].items()}
    return found


def build(draft, selection, checked=None):
    """The context. Raises validate.MapError."""
    scope, problems = Scope(draft, selection), Problems()
    width, height = scope.room["size"]
    left, top = max(0, scope.area[0] - VIEW[0]), max(0, scope.area[1] - VIEW[1])
    around = [left, top, min(width, scope.area[0] + scope.area[2] + VIEW[0]) - left, min(height, scope.area[1] + scope.area[3] + VIEW[1]) - top]
    chosen, nearby = [], []
    for item in scope.room["objects"]:
        described = _described(item, draft.registry)
        if item["id"] not in scope.objects:
            if _overlaps(around, item):
                nearby.append(described)
            continue
        ways = [("move", None), ("remove", None)] + [("set", name) for name in item["properties"]]
        refused = {way: scope.refusal(way[0], item["id"], way[1]) for way in ways}
        described["allowed"] = [" ".join(filter(None, way)) for way in ways if not refused[way]]
        described["refused"] = {" ".join(filter(None, way)): reason[1] for way, reason in refused.items() if reason}
        chosen.append(described)
    kinds = {}
    for name in sorted({item["kind"] for item in chosen} | {name for name in draft.registry["kinds"] if not scope.add_refusal(name)}):
        if scope.kind_refusal(name):
            continue
        spec = draft.registry["kinds"][name]
        kinds[name] = {"label": spec["label"], "add": not scope.add_refusal(name), "properties": {
            key: _property(value) for key, value in spec["properties"].items() if not scope.field_refusal(name, key)}}
    return {
        "format": FORMAT, "schema_version": VERSION, "selection_id": selection["selection_id"], "base_revision": scope.revision(),
        "goal": selection.get("goal", ""),
        "room": {"id": scope.room["id"], "name": scope.room["name"], "size": scope.room["size"]},
        "area": scope.area, "objects": chosen, "kinds": kinds,
        "nearby": {"area": around, "objects": nearby, "terrain": [
            {"kind": part["kind"], "rect": cut} for part in scope.room["terrain"] for cut in [_cut(part["rect"], around)] if cut]},
        "used_ids": [item["id"] for item in scope.room["objects"]],
        "rules": [rule.replace("两枪至少隔 107 帧，改不了。", "标准射击两枪至少隔 107 帧。重装体型宽 24、高 36 px，枪口高 25.2 px。重装射击每秒 90 px，两枪至少隔 137 帧。armored_guard 默认两项都用重装，frame 和 fire 可分别覆盖。")
                  for rule in RULES] if "armored_guard" in draft.registry["templates"] else RULES,
        "findings": _findings(checked, scope, problems) if checked is not None else [],
        "answer": {
            "limits": {"ops": scope.limit, "groups": GROUPS, "needs": "可省略", "reason": "一行，最多 %d 个字" % REASON, "name": "一行，最多 %d 个字" % NAME},
            "operations": {name: [*sorted(needed), *("%s（可省略）" % field for field in sorted(optional))]
                           for name, (needed, optional) in OPERATIONS.items() if name in scope.operations},
            "example": {"schema_version": VERSION, "base_revision": "照抄上面的 base_revision", "selection_id": selection["selection_id"],
                        "groups": [{"id": "小写字母开头的编号", "reason": "为什么这样改，一句话", "ops": [
                            {"op": "move", "id": "房间.对象", "before": [0, 0], "after": [16, 0]}]}]},
        },
    }


def shares(context):
    """What leaves this machine when somebody sends the context, one line each."""
    near = context["nearby"]
    lines = ["选区 %s：%s" % (context["selection_id"], "、".join(item["name"] or item["id"] for item in context["objects"]) or "没有选中对象"),
             "房间 %s 的 %d 个附近对象和 %d 块地形，房间里已用的 %d 个编号" % (
                 context["room"]["name"] or context["room"]["id"], len(near["objects"]), len(near["terrain"]), len(context["used_ids"]))]
    if context["goal"]:
        lines.append("你写的要求，%d 个字" % len(context["goal"]))
    if context["findings"]:
        lines.append("%d 条检查结果" % len(context["findings"]))
    return lines + ["不含文件位置、素材、截图、存档和其他房间的内容"]


def save(path, content):
    """Writes a new file. Nothing that is already there is replaced. Raises validate.MapError."""
    problems, raw = Problems(), content.encode("utf-8")
    try:
        with open(path, "xb") as file:
            file.write(raw)
    except FileExistsError:
        problems.add("unwritable", "%s 已经存在，没有覆盖它，请换个输出位置" % path)
    except OSError as error:
        problems.add("unwritable", "写不了 %s：%s" % (path, error.strerror))
    problems.stop()


def read_map(path, base):
    data, errors = validate.parse(sys.stdin.buffer.read()) if path == "-" else validate.read(path)
    if errors:
        raise validate.MapError(errors)
    return Draft(data, base)


def arguments(description):
    parser = argparse.ArgumentParser(description=description)
    parser.add_argument("map", metavar="MAP", help="地图文件，可以是草稿的副本，- 表示从标准输入读取")
    parser.add_argument("--base", type=Path, help="图块集路径相对的目录，默认是地图所在目录")
    parser.add_argument("--name", help="结果里写的来源名，默认是地图的位置")
    parser.add_argument("--selection", type=Path, required=True, metavar="FILE", help="选区文件，由人或编辑器写")
    parser.add_argument("--tied", action="store_true", help="先回答一行，供编辑器使用")
    parser.add_argument("--json", action="store_true", help="输出机器可读的结果")
    validate.use_utf8()
    return parser


def main(argv=None):
    parser = arguments("把选区写成给 AI 的说明")
    parser.add_argument("--check", type=Path, metavar="FILE", help="check.py --json 的结果，附上这个房间的检查结果")
    parser.add_argument("-o", "--output", type=Path, help="写到这个新文件")
    args = parser.parse_args(argv)
    base, source = play.origin(parser, args)
    result = {"ok": True, "source": source}
    try:
        context = build(read_map(args.map, base), read(args.selection, "选区"), read(args.check, "检查结果", 16 << 20) if args.check else None)
        if args.output:
            save(args.output, json.dumps(context, ensure_ascii=False, indent=1) + "\n")
            result["output"] = str(args.output)
        result.update(context=context, shares=shares(context))
    except validate.MapError as error:
        result.update(ok=False, errors=error.errors)
        play.tell_errors(result["errors"])
    if args.json:
        print(json.dumps(result, ensure_ascii=False))
    elif result["ok"]:
        print("\n".join(["版本  %s" % context["base_revision"], "会共享这些内容："] + ["  " + line for line in result["shares"]]))
        for item in context["objects"]:
            print("可改  %s  %s" % (item["id"], "、".join(item["allowed"]) or "都不能改，" + next(iter(item["refused"].values()))))
    else:
        print("\n".join(["没有生成，%d 处错误" % len(result["errors"])] + ["  " + error["text"] for error in result["errors"]]), file=sys.stderr)
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
