#!/usr/bin/env python3
"""Checks what an AI proposes to change in a map, on a copy. The map itself is never written.

    python3 tools/level/proposal.py levels/demo.tmj --selection SELECTION.json --proposal PROPOSAL.json
    python3 tools/level/proposal.py … --group delay-contact -o CANDIDATE.tmj [--json]

Only the selection gives permission, whatever the proposal says, see PROPOSALS.md. The
exit code is 1 if any of the chosen groups cannot be taken; then no candidate is written.
"""
import copy
import json
import os
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import catalog  # noqa: E402
import context  # noqa: E402
import export  # noqa: E402
import play  # noqa: E402
import validate  # noqa: E402

VERSION = 1
UNITS = {"tick": "帧"}


def _operation(node, pointer, problems, **where):
    """Whether this is one of the known operations, with nothing else in it."""
    name = node.get("op") if isinstance(node, dict) else None
    if name is None:
        problems.add("malformed", "每一步应为带 op 的 JSON 对象", pointer, **where)
        return False
    if not isinstance(name, str) or name not in context.OPERATIONS:
        problems.add("unknown-operation", "不认识的操作 %s，可选 %s" % (context.shown(name), "、".join(context.OPERATIONS)),
                     pointer + "/op", **where)
        return False
    needed, optional = context.OPERATIONS[name]
    point = name != "set"
    checks = {"op": context.anything, "id": context.full_id, "kind": context.text(60), "field": context.text(60), "at": context.numbers(2),
              "name": lambda value: "" if value == "" else context.text(context.NAME)(value), "before": context.numbers(2) if point else context.anything,
              "after": context.numbers(2) if point else context.anything,
              "properties": lambda value: "" if isinstance(value, dict) else "应为 JSON 对象"}
    return context.shape(node, {key: checks[key] for key in needed | {"op"}}, {key: checks[key] for key in optional}, pointer, problems, **where)


def read_groups(proposal, scope):
    """The groups of a proposal for this selection and this map. Raises validate.MapError."""
    problems = context.Problems()
    if isinstance(proposal, dict):
        context.version(proposal, "提案", problems)
    some = lambda value: "" if isinstance(value, list) and value else "应为至少一项的列表"  # noqa: E731
    fine = context.shape(proposal, {
        "schema_version": context.anything, "base_revision": context.text(100), "selection_id": context.own_id, "groups": some,
    }, {}, "", problems)
    groups = proposal["groups"] if fine else []
    if len(groups) > context.GROUPS:
        problems.add("too-many", "提案有 %d 组，最多 %d 组" % (len(groups), context.GROUPS), "/groups")
    steps = sum(len(group["ops"]) for group in groups if isinstance(group, dict) and isinstance(group.get("ops"), list))
    if steps > scope.limit:
        problems.add("too-many", "提案共 %d 步，这次最多 %d 步" % (steps, scope.limit), "/groups")
    problems.stop()
    names = []
    for index, group in enumerate(groups):
        pointer = "/groups/%d" % index
        name = group["id"] if isinstance(group, dict) and not context.own_id(group.get("id")) else None
        if context.shape(group, {"id": context.own_id, "reason": context.text(context.REASON), "ops": some},
                         {"needs": context.entries(context.own_id, context.GROUPS)}, pointer, problems, group=name):
            for number, node in enumerate(group["ops"]):
                _operation(node, "%s/ops/%d" % (pointer, number), problems, group=name, step=number + 1)
            for other in group.get("needs", []):
                if other not in names:
                    problems.add("unknown-group", "依赖的组 %s 不在它前面" % other, pointer + "/needs", group=name)
        if name and name in names:
            problems.add("duplicate-id", "两组都叫 %s" % name, pointer + "/id", group=name)
        names.append(name)
    problems.stop()
    if proposal["selection_id"] != scope.selection["selection_id"]:
        problems.add("other-selection", "提案是给选区 %s 的，现在的选区是 %s" % (proposal["selection_id"], scope.selection["selection_id"]), "/selection_id")
    if proposal["base_revision"] != scope.revision():
        problems.add("stale", "地图、类型表或选区在提案之后改过，请按现在的样子重新提", "/base_revision")
        _conflicts(groups, scope, problems)
    problems.stop()
    return groups


def _same(before, now):
    """Equal, where true is not 1 but 12.0 is 12."""
    return type(before) is type(now) and before == now or all(catalog._is(value, catalog.NUMBER) for value in (before, now)) and before == now


def _value(item, operation):
    return item["properties"].get(operation["field"]) if operation["op"] == "set" else item["at"]


def _conflicts(groups, scope, problems):
    """Tells which places a proposal for an earlier map has in common with the changes since."""
    for index, group in enumerate(groups):
        for number, operation in enumerate(group["ops"]):
            where = {"group": group["id"], "step": number + 1, "object": operation["id"]}
            item, pointer = scope.draft.objects.get(operation["id"]), "/groups/%d/ops/%d" % (index, number)
            if operation["op"] == "add":
                if item:
                    problems.add("conflict", "这个编号已经被用掉了", pointer, **where)
            elif item is None:
                problems.add("conflict", "这个对象已经不在了", pointer, **where)
            elif not _same(operation["before"], _value(item, operation)):
                problems.add("conflict", "提案以为原来是 %s，现在是 %s" % (_shown(operation["before"]), _shown(_value(item, operation))), pointer, **where)


def _shown(value):
    return context.spot(value) if isinstance(value, list) and not context.numbers(2)(value) else context.shown(value)


class Trial:
    """Takes groups in turn on a copy of the draft and collects what is wrong with them."""

    def __init__(self, scope):
        self.scope, self.draft = scope, scope.draft
        self.problems, self.changes = context.Problems(), []
        self.data = copy.deepcopy(self.draft.data)
        self.items = {name: copy.deepcopy(item) for name, item in self.draft.objects.items()}
        self.touched = {}  # full id -> {field, or "" for all of it: group}
        # Found before anything is moved: pointers count from the start of a list.
        self.nodes = {}
        given = self.data.get("nextobjectid")
        self.number = max([given if type(given) is int else 1] + [at["tiled_id"] + 1 for at in self.draft.level.objects.values()])
        for name in self.draft.objects:
            way = context.walk(self.data, self.draft.level.objects[name]["pointer"])
            self.nodes[name] = way[-1], way[-2]

    def take(self, group, pointer):
        for number, operation in enumerate(group["ops"]):
            operation = {key: list(map(int, value)) if not context.numbers(2)(value) else value for key, value in operation.items()}
            self.where = {"group": group["id"], "step": number + 1, "object": operation["id"]}
            self.pointer = "%s/ops/%d" % (pointer, number)
            if self.claim(operation, group["id"]):
                getattr(self, "_" + operation["op"])(operation)

    def refuse(self, code, message, **more):
        self.problems.add(code, message, self.pointer, **{**self.where, **more})

    def claim(self, operation, group):
        """Whether nothing else in these groups changes the same place."""
        field = {"move": "at", "set": operation.get("field")}.get(operation["op"], "")
        taken = self.touched.setdefault(operation["id"], {})
        other = taken.get("", taken.get(field)) if field else next(iter(taken.values()), None)
        if other is not None:
            self.refuse("twice", "%s已经改过同一处" % ("同一组里" if other == group else "组 %s " % other))
            return False
        taken[field] = group
        return True

    def existing(self, operation):
        """The object as it is, if this operation may be done to it."""
        field = operation.get("field")
        refusal = self.scope.refusal(operation["op"], operation["id"], field)
        if refusal:
            self.refuse(*refusal, field=field)
            return None
        item = self.items[operation["id"]]
        if not _same(operation["before"], _value(item, operation)):
            self.refuse("conflict", "提案以为原来是 %s，现在是 %s" % (_shown(operation["before"]), _shown(_value(item, operation))), field=field)
            return None
        if operation["op"] != "remove" and _same(operation["after"], operation["before"]):
            self.refuse("no-change", "改前和改后一样", field=field)
            return None
        return item

    def measure(self, kind, field, *values):
        """The values of a property with their unit."""
        unit = self.draft.registry["kinds"][kind]["properties"][field].get("unit", "")
        return " → ".join(map(_shown, values)) + " " * bool(unit) + UNITS.get(unit, unit)

    def change(self, operation, item, field, before, after, words):
        name = item["name"] or self.draft.registry["kinds"][item["kind"]]["label"]
        self.changes.append({
            "group": self.where["group"], "op": operation["op"], "id": item["id"], "kind": item["kind"], "name": name,
            "tiled_id": self.draft.level.objects.get(item["id"], {}).get("tiled_id"), "field": field, "before": before, "after": after,
            "text": words if operation["op"] == "add" else "%s（%s）%s" % (name, item["id"], words)})

    def _move(self, operation):
        item = self.existing(operation)
        if item is None:
            return
        if not self.scope.holds(operation["after"]):
            return self.refuse("outside-area", "新位置 %s 不在允许区域 %s 里" % (context.spot(operation["after"]), self.scope.area))
        self.nodes[item["id"]][0].update(zip("xy", operation["after"]))
        item["at"] = operation["after"]
        self.change(operation, item, "at", operation["before"], operation["after"],
                    "位置 %s → %s" % (context.spot(operation["before"]), context.spot(operation["after"])))

    def value(self, kind, field, value):
        """The registered value, or None if it cannot be used."""
        spec = self.draft.registry["kinds"][kind]["properties"][field]
        if catalog.problem(spec, value):
            code = "property-value" if catalog.has_type(spec, value) else "property-type"
            self.refuse(code, "%s应为%s，提案写的是 %s" % (spec["label"], validate._expected(spec), _shown(value)), field=field)
            return None
        return validate._whole(value)

    def write(self, node, kind, field, value):
        spec = self.draft.registry["kinds"][kind]["properties"][field]
        entries = [entry for entry in node.get("properties", []) if entry["name"] != field]
        if not _same(value, spec.get("default")):  # what is registered is not repeated in the map
            entries.append({"name": field, "type": spec["type"], "value": value})
        node["properties"] = sorted(entries, key=lambda entry: entry["name"])

    def _set(self, operation):
        item, field = self.existing(operation), operation["field"]
        value = self.value(item["kind"], field, operation["after"]) if item else None
        if value is None:
            return
        self.write(self.nodes[item["id"]][0], item["kind"], field, value)
        before, item["properties"][field] = item["properties"][field], value
        self.change(operation, item, field, before, value, "%s %s" % (self.scope.label(item["kind"], field), self.measure(item["kind"], field, before, value)))

    def _add(self, operation):
        kind, own = operation["kind"], operation["id"].split(".")
        if own[0] != self.scope.room["id"]:
            return self.refuse("outside-area", "只能加到选区所在的房间 %s" % self.scope.room["id"])
        if operation["id"] in self.draft.objects:
            return self.refuse("duplicate-id", "编号已经用过，新对象要用没用过的编号")
        refusal = self.scope.add_refusal(kind)
        if refusal:
            return self.refuse(*refusal)
        if not self.scope.holds(operation["at"]):
            return self.refuse("outside-area", "位置 %s 不在允许区域 %s 里" % (context.spot(operation["at"]), self.scope.area))
        registry = self.draft.registry["kinds"][kind]
        node = {"height": 0, "id": self.number, "name": operation.get("name", registry["label"]), "opacity": 1, "point": True,
                "properties": [{"name": "id", "type": "string", "value": own[1]}], "rotation": 0, "type": kind, "visible": True, "width": 0,
                "x": operation["at"][0], "y": operation["at"][1]}
        properties = {name: spec["default"] for name, spec in registry["properties"].items() if "default" in spec}
        for field, value in operation.get("properties", {}).items():
            refusal = self.scope.field_refusal(kind, field)
            if refusal:
                return self.refuse(*refusal, field=field)
            properties[field] = self.value(kind, field, value)
            if properties[field] is None:
                return
            self.write(node, kind, field, properties[field])
        layer = context.walk(self.data, self.draft.layer(self.scope.room["id"], registry["layer"]))[-1]
        layer["objects"].append(node)
        self.number += 1
        self.data["nextobjectid"] = self.number
        item = {"id": operation["id"], "kind": kind, "name": node["name"], "at": operation["at"], "properties": dict(sorted(properties.items()))}
        self.items[item["id"]] = item
        special = ["%s %s" % (registry["properties"][field]["label"], self.measure(kind, field, value))
                   for field, value in item["properties"].items() if not _same(value, registry["properties"][field].get("default"))]
        # The name was chosen by the AI and could read like another object, so it comes last.
        self.change(operation, item, None, None, {key: item[key] for key in ("name", "at", "properties")}, "，".join(
            ["新增%s %s 在 %s" % (registry["label"], item["id"], context.spot(item["at"]))] + special + ["名为「%s」" % item["name"]] * bool(item["name"])))

    def _remove(self, operation):
        item = self.existing(operation)
        if item is None:
            return
        node, siblings = self.nodes[item["id"]]
        siblings[:] = [other for other in siblings if other is not node]
        del self.items[item["id"]]
        self.change(operation, item, None, {key: item[key] for key in ("name", "at", "properties")}, None, "删除")

    def finish(self):
        """What can only be told once all of it is done. Gives the level of the copy, or None."""
        left, _, width, _ = self.scope.area
        for change in {change["id"]: change for change in self.changes}.values():  # the last one of each object
            item = self.items.get(change["id"])
            if item is None:
                continue
            start, end = self.scope.reach(item)
            old = self.draft.objects.get(item["id"])
            if left <= start and end <= left + width:
                continue
            first, last = self.scope.reach(old) if old else (0, 0)
            if not old or old["at"] != item["at"] or start < first or end > last:  # one that was too wide may shrink
                self.problems.add("outside-area", "巡逻从 x=%s 到 %s，超出允许区域 %s" % (start, end, self.scope.area), "",
                                  group=change["group"], object=item["id"])
        if self.problems:
            return None
        level, errors = validate.check(self.data, self.draft.base)
        groups = {name: next(iter(fields.values())) for name, fields in self.touched.items()}
        for error in errors:
            self.problems.add(error["code"], error["message"], "", group=groups.get(error.get("object")), object=error.get("object"))
        if not errors:
            changed = differences(self.draft.level.data, level.data)
            if not changed <= {change["id"] for change in self.changes}:  # cannot happen, and must not go unnoticed
                self.problems.add("side-effect", "还改动了提案以外的内容：%s" % "、".join(sorted(changed)))
        return None if self.problems else level

    def in_view(self):
        """Other objects that can share a screen with what is changed, before or after."""
        found, ids = set(), {change["id"] for change in self.changes}
        for name in ids:
            for item in filter(None, (self.draft.objects.get(name), self.items.get(name))):
                start, end = self.scope.reach(item)
                for other in self.items.values():
                    first, last = self.scope.reach(other)
                    if other["id"] not in ids and other["kind"] == item["kind"] and other["id"].split(".")[0] == self.scope.room["id"] \
                            and first - end < context.VIEW[0] and start - last < context.VIEW[0] and abs(other["at"][1] - item["at"][1]) < context.VIEW[1]:
                        found.add(other["id"])
        return sorted(found)


def differences(before, after):
    """Everything that differs between two levels: full ids of objects, or the name of the part."""
    parts = []
    for level in (before, after):
        found = {"level." + key: value for key, value in level.items() if key != "rooms"}
        for room in level["rooms"]:
            found.update({"%s %s" % (room["id"], key): value for key, value in room.items() if key != "objects"})
            found.update({item["id"]: item for item in room["objects"]})
        parts.append(found)
    return {key for key in parts[0].keys() | parts[1].keys() if parts[0].get(key) != parts[1].get(key)}


def check(draft, selection, proposal, wanted=None):
    """(result, map data of the candidate or None). `wanted` are the groups to take, all by default."""
    result = {"ok": False}
    try:
        scope = context.Scope(draft, selection)
        result.update(selection_id=selection["selection_id"], base_revision=scope.revision())
        groups = read_groups(proposal, scope)
        names = [group["id"] for group in groups]
        problems = context.Problems()
        for name in wanted or []:
            if name not in names:
                problems.add("unknown-group", "提案里没有组 %s，可选 %s" % (name, "、".join(names)))
        problems.stop()
    except validate.MapError as error:
        return {**result, "errors": error.errors}, None
    wanted = [name for name in names if wanted is None or name in wanted]

    def attempt(chosen):
        trial = Trial(scope)
        for index, group in enumerate(groups):
            if group["id"] in chosen:
                trial.take(group, "/groups/%d" % index)
        return trial, trial.finish()

    needs = {}  # with everything that those need in turn
    result["groups"] = []
    for group in groups:
        direct = group.get("needs", [])
        needs[group["id"]] = set(direct).union(*(needs[name] for name in direct))
        trial, level = attempt(needs[group["id"]] | {group["id"]})
        own = [error for error in trial.problems if error.get("group", group["id"]) == group["id"]]
        broken = [other["id"] for other in result["groups"] if other["id"] in needs[group["id"]] and not other["ok"]]
        if broken and not own:
            own = [{"code": "needs", "message": "它依赖的组 %s 不能用" % "、".join(broken), "pointer": "", "group": group["id"]}]
        result["groups"].append({
            "id": group["id"], "reason": group["reason"], "needs": sorted(needs[group["id"]]), "chosen": group["id"] in wanted, "ok": level is not None and not broken,
            "changes": [change for change in trial.changes if change["group"] == group["id"]], "in_view": trial.in_view(), "errors": own})
    errors = context.Problems()
    for name in wanted:
        for other in sorted(needs[name].difference(wanted)):
            errors.add("needs", "组 %s 要和组 %s 一起用" % (name, other), group=name)
    failed = [error for group in result["groups"] if group["chosen"] for error in group["errors"]]
    trial, level = attempt(wanted) if not errors and not failed else (None, None)
    if trial:
        errors += trial.problems  # each is fine by itself, but not together
    result["errors"] = failed + errors
    if level is None:
        return result, None
    result.update(ok=True, level=level.data["id"], digest=export.digest(export.text_of(level)), changes=trial.changes, in_view=trial.in_view())
    return result, trial.data


def candidate_text(data, base, out):
    """The map as a file in another folder, with the tilesets where they were."""
    data = copy.deepcopy(data)
    for entry in data["tilesets"]:
        key = "source" if "source" in entry else "image"  # one that is part of the map only has the picture outside
        path = (Path(base) / entry[key]).resolve()
        try:
            entry[key] = Path(os.path.relpath(path, Path(out).resolve().parent)).as_posix()
        except ValueError:  # on another drive
            entry[key] = path.as_posix()
    found = json.dumps(data, ensure_ascii=False, indent=1) + "\n"
    # Tiled itself can hold text that is no valid Unicode, such as the name of a file.
    return found if found == validate.utf8_safe(found) else json.dumps(data, indent=1) + "\n"


def tell(result):
    """Adds a `text` for people to the result and to its errors."""
    for error in result["errors"] + [error for group in result.get("groups", []) for error in group["errors"]]:
        place = " ".join(filter(None, [
            "组 %s" % error["group"] if error.get("group") else "", "第 %d 步" % error["step"] if "step" in error else "",
            error.get("object") or ("房间 " + error["room"] if error.get("room") else "")]))
        error["text"] = "%s：%s" % (place, error["message"]) if place else error["message"]
    if result["ok"]:
        result["text"] = "可以采纳，%d 组共 %d 处改动" % (sum(group["chosen"] for group in result["groups"]), len(result["changes"]))
    else:
        result["text"] = "不能采纳，%d 处问题，地图没有改动" % len(result["errors"])


def told(result):
    lines = [result["text"]]
    if "groups" not in result:
        return "\n".join(lines + ["  " + error["text"] for error in result["errors"]])
    for group in result["groups"]:
        lines.append("%s  %s：%s" % ("可用  " if group["ok"] else "不能用", group["id"], group["reason"]) + ("" if group["chosen"] else "（没有选）"))
        lines += ["    " + change["text"] for change in group["changes"]] if group["ok"] else []
        lines += ["    " + error["text"] for error in group["errors"]]
        if group["ok"] and group["in_view"]:
            lines.append("    可能同屏：%s" % "、".join(group["in_view"]))
    shown = [error for group in result["groups"] for error in group["errors"]]
    lines += ["  " + error["text"] for error in result["errors"] if error not in shown]
    if "output" in result:
        lines.append("候选  %s" % result["output"])
    return "\n".join(lines)


def main(argv=None):
    parser = context.arguments("检查 AI 的提案，只在副本上试，不改地图")
    parser.add_argument("--proposal", type=Path, required=True, metavar="FILE", help="提案文件")
    parser.add_argument("--group", action="append", metavar="ID", help="只用这一组，可以写多次，默认全部")
    parser.add_argument("-o", "--output", type=Path, metavar="MAP", help="全部通过时，把改好的地图写到这个新文件")
    args = parser.parse_args(argv)
    if args.output and args.output.suffix != ".tmj":
        parser.error("候选地图的文件名须以 .tmj 结尾")
    base, source = play.origin(parser, args)
    try:
        result, data = check(context.read_map(args.map, base), context.read(args.selection, "选区"), context.read(args.proposal, "提案"), args.group)
        if data and args.output:
            context.save(args.output, candidate_text(data, base, args.output))
            result["output"] = str(args.output)
    except validate.MapError as error:
        result = {"ok": False, "errors": error.errors}
    result = {"ok": result.pop("ok"), "source": source, **result}
    tell(result)
    if args.json:
        print(json.dumps(result, ensure_ascii=False))
    else:
        print(told(result), file=sys.stdout if result["ok"] else sys.stderr)
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
