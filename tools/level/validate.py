#!/usr/bin/env python3
"""Reads a Tiled map by the rules of README.md and reports everything that is wrong with it.

    python3 tools/level/validate.py levels/demo.tmj [--json]

The map is only read. Every error says where it is: room, object, layer, canvas
position and a JSON pointer into the map.
"""
import argparse
import json
import math
from pathlib import Path, PureWindowsPath
import struct
import sys
import unicodedata
from typing import NamedTuple

sys.path.insert(0, str(Path(__file__).resolve().parent))
import catalog  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
FORMAT = "zero5-level"
CELL = 16
FLIPS = 0xF0000000  # the top four bits of a tile number: flipped or rotated
NUMBER = (int, float)
# Property types as Tiled writes them, where they differ from the registry's.
TILED = {"float": ("float", "int")}
OTHER_SHAPES = ("ellipse", "capsule", "polygon", "polyline", "text", "gid")
TYPE_NAMES = {"string": "文本", "int": "整数", "float": "数字", "bool": "真或假"}
JSON_NAMES = {str: "文本", int: "整数", NUMBER: "数字", list: "列表"}
MAP_FORMAT = {"orientation": ("orthogonal", "方向须为正交"), "tilewidth": (CELL, "图块宽须为 %d px" % CELL),
              "tileheight": (CELL, "图块高须为 %d px" % CELL), "infinite": (True, "画布须设为无限")}
SHOWN = 10  # how many cells or duplicates an error lists


class Level(NamedTuple):
    data: dict     # what the level file holds
    rooms: dict    # room id -> where it is in the map
    objects: dict  # full object id -> where it is in the map


class MapError(ValueError):
    def __init__(self, errors):
        super().__init__("\n".join(describe(e) for e in errors))
        self.errors = errors


class _Malformed(Exception):
    """The part being read cannot be used. The error is already recorded."""


def _whole(value):
    """8.0 becomes 8, so that a number has one spelling."""
    return int(value) if isinstance(value, float) and value.is_integer() else value


def utf8_safe(text):
    return text.encode("utf-8", "replace").decode("utf-8")


def _is_text(text):
    """One line that can be stored: no line breaks, control characters or broken code points."""
    return text == utf8_safe(text) and not any(unicodedata.category(c) in ("Cc", "Zl", "Zp") for c in text)


def _shown(source):
    """A tileset path for reports, without the folders of an absolute one."""
    path = PureWindowsPath(source)
    return path.name if path.root or path.drive else source


def _expected(spec):
    parts = [TYPE_NAMES[spec["type"]]]
    if spec.get("format") == "id":
        parts.append("只含小写字母、数字和连字符，以字母开头")
    if "values" in spec:
        parts.append("可选 " + "、".join(map(str, spec["values"])))
    if "min" in spec and "max" in spec:
        parts.append("%s 到 %s" % (spec["min"], spec["max"]))
    elif "min" in spec:
        parts.append("至少 %s" % spec["min"])
    elif "max" in spec:
        parts.append("至多 %s" % spec["max"])
    if "step" in spec:
        parts.append("%s 的倍数" % spec["step"])
    return "，".join(parts)


class _Reader:
    def __init__(self, base, registry):
        self.base, self.registry = Path(base), registry
        self.errors = []
        self.references = []  # (property value, its spec, name, pointer, where)
        self.known = {}       # full object id -> its kinds, None for one that cannot be used
        self.unread = set()   # rooms of which something was left out, None for a whole room
        self.tiled_ids = set()
        self.tilesets = {}    # first tile number -> (number of tiles, tile -> class)
        self.classes = {}     # tile number -> class, None if it is in no tileset
        self.tilesets_complete = True
        self.finite = False

    def error(self, code, message, pointer, **where):
        entry = {"code": code, "message": utf8_safe(message), "pointer": pointer}
        for key, value in where.items():
            if isinstance(value, float) and not math.isfinite(value):
                value = str(value)
            if value is not None and (key != "value" or isinstance(value, (str, *NUMBER))):
                entry[key] = utf8_safe(value) if isinstance(value, str) else value
        self.errors.append(entry)

    def need(self, node, key, kind, pointer, where, default=None):
        """node[key], which has to be of this JSON type. Without a default it has to be there."""
        value = node.get(key, default)
        if not isinstance(value, kind) or isinstance(value, bool) \
                or isinstance(value, NUMBER) and not abs(value) <= catalog.LIMIT:
            self.error("malformed", "%s 缺失，或者不是正常的%s。" % (key, JSON_NAMES[kind]),
                       "%s/%s" % (pointer, key) if key in node else pointer, **where)
            raise _Malformed
        return value

    def number(self, node, key, pointer, where, default=None):
        return _whole(self.need(node, key, NUMBER, pointer, where, default))

    def tiled_id(self, node, what, pointer, where):
        value = self.need(node, "id", int, pointer, where)
        if (what, value) in self.tiled_ids:
            self.error("malformed", "Tiled 编号 %d 已被另一个%s使用，请换一个没用过的数字。" % (value, what), pointer + "/id", **where)
        self.tiled_ids.add((what, value))
        return value

    def text(self, node, key, pointer, where):
        value = self.need(node, key, str, pointer, where, "")
        if not _is_text(value):
            self.error("malformed", "%s 只能是一行文字，不能含换行等控制字符。" % key, "%s/%s" % (pointer, key), **where)
            raise _Malformed
        return value

    def entries(self, node, key, pointer, where):
        """(pointer, item) for a list of objects; items of another type are reported and left out."""
        for index, item in enumerate(self.need(node, key, list, pointer, where, [] if key == "properties" else None)):
            here = "%s/%s/%d" % (pointer, key, index)
            if isinstance(item, dict):
                yield here, item
            else:
                self.error("malformed", "%s 的第 %d 项不是对象。" % (key, index + 1), here, **where)
                if key != "properties":
                    self.unread.add(where.get("room"))

    def identity(self, node):
        """The valid id of a room or object, or None. properties() reports what is wrong with it."""
        entries = node.get("properties")
        for entry in entries if isinstance(entries, list) else []:
            if isinstance(entry, dict) and entry.get("name") == "id" and entry.get("type", "string") == "string":
                value = entry.get("value")
                return value if not catalog.problem(self.registry["properties"]["id"], value) else None
        return None

    def properties(self, node, specs, pointer, where):
        """Registered properties with their defaults filled in, in alphabetical order."""
        found, seen = {}, set()
        for here, entry in self.entries(node, "properties", pointer, where):
            name, value = entry.get("name"), entry.get("value")
            if not isinstance(name, str) or "value" not in entry or name in seen:
                self.error("malformed", "自定义属性缺少名称或值，或者重名。", here, **where)
                continue
            seen.add(name)
            spec, at = specs.get(name), {**where, "property": name, "value": value}
            if spec is None:
                self.error("unknown-property", "没有登记名为 %s 的属性。" % name, here, **at)
                continue
            wanted, held = "%s %s 应为%s" % (spec["label"], name, _expected(spec)), entry.get("type", "string")
            now = json.dumps(value, ensure_ascii=False)[:60]
            if held not in TILED.get(spec["type"], (spec["type"],)) or not catalog.has_type(spec, value):
                self.error("property-type", "%s，现在是 %s 类型的 %s。" % (wanted, held, now), here, **at)
            elif isinstance(value, str) and not _is_text(value):
                self.error("property-value", "%s %s 只能是一行文字，请删掉换行等控制字符。" % (spec["label"], name), here, **at)
            elif catalog.problem(spec, value):
                self.error("property-value", "%s，现在是 %s。" % (wanted, now), here, **at)
            else:
                found[name] = _whole(value)
                if "ref" in spec and (value or spec.get("required")):
                    self.references.append((value, spec, name, here, where))
        for name, spec in specs.items():
            if name not in seen and spec.get("required"):
                self.error("missing-property", "缺少%s %s，应为%s。" % (spec["label"], name, _expected(spec)), pointer,
                           **where, property=name)
            elif name not in seen:
                found[name] = _whole(spec["default"])
        return dict(sorted(found.items()))

    # Tilesets

    def tileset(self, entry, pointer):
        first = self.need(entry, "firstgid", int, pointer, {})
        source, folder = entry.get("source"), self.base
        name = _shown(source) if isinstance(source, str) else str(entry.get("name", "内嵌图块集"))
        if source is not None:
            path = self.base / str(source)
            folder = path.parent
            try:
                entry = _json(path.read_bytes()) if path.is_file() else None
            except (OSError, ValueError, RecursionError):
                entry = None
        problem = self.tileset_problem(entry, folder)
        if not problem and first in self.tilesets:
            problem = "firstgid 和另一个图块集相同"
        if problem:
            self.tilesets_complete = False
            self.error("tileset", "图块集 %s：%s。" % (name, problem), pointer, value=name)
            return
        self.tilesets[first] = entry["tilecount"], {
            tile["id"]: tile.get("type", "") for tile in entry.get("tiles", [])
            if isinstance(tile, dict) and type(tile.get("id")) is int and isinstance(tile.get("type", ""), str)}

    @staticmethod
    def tileset_problem(entry, folder):
        if not isinstance(entry, dict):
            return "找不到文件，或者文件读不了"
        if type(entry.get("tilecount")) is not int or not isinstance(entry.get("tiles", []), list):
            return "不是图块集文件，请在 Tiled 里选 .tsj 文件"
        if [entry.get(k) for k in ("tilewidth", "tileheight")] != [CELL, CELL]:
            return "图块须为 %d × %d px" % (CELL, CELL)
        image = entry.get("image")
        if not isinstance(image, str) or _png_size(folder / image) != [entry.get(k) for k in ("imagewidth", "imageheight")]:
            return "图片缺失、不是 PNG，或尺寸与图块集记录的不同"
        return ""

    def tile_class(self, gid):
        """The class of a tile, None if it is in no tileset. Ranges may overlap after a tileset grew;
        like in Tiled, a tile then belongs to the last tileset that starts before it."""
        if gid not in self.classes:
            first = max((f for f in self.tilesets if f <= gid), default=None)
            count, classes = self.tilesets.get(first, (0, {}))
            self.classes[gid] = classes.get(gid - first, "") if first is not None and gid - first < count else None
        return self.classes[gid]

    # Rooms

    def cells(self, layer, pointer, where):
        """(column, row) -> tile number."""
        if self.finite:
            return {}  # already reported, and stored in another way
        if layer.get("encoding", "csv") != "csv" or "data" in layer:
            self.error("tile-data", "图块层格式须为 CSV，请在地图属性里修改。", pointer, **where)
            return {}
        found, rows = {}, {}
        for here, chunk in self.entries(layer, "chunks", pointer, where):
            left, top, width, height = (self.need(chunk, k, int, here, where) for k in ("x", "y", "width", "height"))
            data = self.need(chunk, "data", list, here, where)
            if min(width, height) < 1 or len(data) != width * height or not all(type(g) is int and g >= 0 for g in data):
                self.error("tile-data", "图块数据与区块大小不符，或含有非图块编号的值。", here, **where)
                continue
            found.update(((left + i % width, top + i // width), gid) for i, gid in enumerate(data) if gid)
            for row in range(top, top + height):
                rows.setdefault(row, []).append((left, left + width, here))
        overlap = next((after[2] for row in rows.values() for before, after in zip(sorted(row), sorted(row)[1:])
                        if after[0] < before[1]), None)
        if overlap:
            self.error("tile-data", "两个区块重叠，同一格有两份图块数据。", overlap, **where)
        return found

    def terrain(self, layer, pointer, where, size):
        kinds, wrong = {}, {"flipped-tile": [], "unknown-tile": [], "tile-outside-room": []}
        cells = self.cells(layer, pointer, where)
        for cell, gid in sorted(cells.items(), key=lambda item: (item[0][1], item[0][0])):
            kind = self.tile_class(gid & ~FLIPS)
            if gid & FLIPS:
                wrong["flipped-tile"].append(cell)
            if kind in self.registry["terrain"]:
                kinds.setdefault(kind, set()).add(cell)
            elif self.tilesets_complete:
                wrong["unknown-tile"].append(cell)
            if size and not (0 <= cell[0] * CELL < size[0] and 0 <= cell[1] * CELL < size[1]):
                wrong["tile-outside-room"].append(cell)
        for code, found in wrong.items():
            if found:
                first = self.tile_class(cells[found[0]] & ~FLIPS)
                message = {
                    "flipped-tile": "图块不能翻转或旋转。",
                    "unknown-tile": "图块不在任何图块集里。" if first is None else "图块的类别“%s”不是已登记的地形，可用：%s。" % (
                        first, "、".join(self.registry["terrain"])),
                    "tile-outside-room": "图块超出房间范围。",
                }[code]
                self.error(code, "%s共 %d 格。" % (message, len(found)), pointer, **{
                    **where, "cells": [list(cell) for cell in found[:SHOWN]], "count": len(found),
                    "canvas": [where["canvas"][axis] + found[0][axis] * CELL for axis in (0, 1)] if where.get("canvas") else None})
        found = [{"kind": kind, "rect": rect} for kind, group in kinds.items() for rect in _rectangles(group)]
        return sorted(found, key=lambda item: (item["rect"][1], item["rect"][0], item["kind"]))

    def object(self, node, pointer, where, role, room_id, origin, size):
        """(full id, level entry, place) or None if it cannot be used."""
        own = self.identity(node)
        full = "%s.%s" % (room_id, own) if room_id and own else None
        kind = node.get("type")
        spec = self.registry["kinds"].get(kind) if isinstance(kind, str) and "template" not in node else None
        if full:
            self.known.setdefault(full, set()).add(kind if spec else None)
        else:
            self.unread.add(room_id)
        tiled_id = self.tiled_id(node, "对象", pointer, where)
        where = {**where, "tiled_id": tiled_id, "object": full}
        name = self.text(node, "name", pointer, where)
        where["name"] = name or None
        if "template" in node:
            # A template instance leaves out what its template says, so nothing else can be checked.
            self.error("wrong-shape", "不用 Tiled 的对象模板，请选“分离模板”（Detach）。", pointer, **where)
            return None
        kind = self.text(node, "type", pointer, where)
        x, y = (self.number(node, k, pointer, where) for k in ("x", "y"))
        canvas = [origin[0] + x, origin[1] + y] if origin else None
        where["canvas"] = canvas
        if spec is None:
            self.error("unknown-kind", "%s，可选：%s。" % (
                "类别“%s”没有登记" % kind if kind else "对象没有填类别（Class）", "、".join(self.registry["kinds"])),
                pointer, **where, value=kind)
            return None
        if spec["layer"] != role:
            self.error("wrong-layer", "%s要放在“%s”图层（类别 %s）。" % (
                spec["label"], self.registry["layers"][spec["layer"]]["label"], spec["layer"]), pointer, **where)
        values = self.properties(node, {**self.registry["properties"], **spec["properties"]}, pointer, where)
        values.pop("id", None)
        entry = {"id": full, "kind": kind, "name": name, "at": [x, y]}
        if self.number(node, "rotation", pointer, where, 0):
            self.error("rotated", "对象不能旋转。", pointer, **where)
        width, height = (self.number(node, k, pointer, where, 0) for k in ("width", "height"))
        is_point = node.get("point") is True
        if any(node.get(k) for k in OTHER_SHAPES) or is_point != (spec["shape"] == "point"):
            self.error("wrong-shape", "%s要用%s表示，不用模板或其他形状。" % (
                spec["label"], "点" if spec["shape"] == "point" else "矩形"), pointer, **where)
        else:
            numbers = [x, y] if is_point else [x, y, width, height]
            if not all(isinstance(v, int) for v in numbers):
                self.error("not-whole-px", "坐标和尺寸要是整数像素，现在是 %s。" % "、".join(map(str, numbers)), pointer, **where)
            if not is_point:
                entry["size"] = [width, height]
                least = max(spec.get("min_width", 1), 1)
                if width < least:
                    self.error("wrong-size", "%s的宽至少 %d px，现在是 %s。" % (spec["label"], least, width), pointer,
                               **where, property="width", value=width)
                low = max(spec.get("min_height", 1), 1)
                if height != spec.get("height", height) or height < low:
                    fixed = "固定为 %d px" % spec["height"] if "height" in spec else "至少 %d px" % low
                    self.error("wrong-size", "%s的高%s，现在是 %s。" % (spec["label"], fixed, height), pointer,
                               **where, property="height", value=height)
            # A point needs a pixel of the room to its right and below it.
            right, low = (1, 1) if is_point else (width, height)
            if size and not (0 <= x <= size[0] - right and 0 <= y <= size[1] - low):
                self.error("outside-room", "对象超出房间范围，房间为 %d × %d px。" % tuple(size), pointer, **where)
        # Keep previous level bytes when no profile override is requested.
        for key, default in ({"frame": "inherit", "fire": "inherit"} if kind == "guard" else
                             {"loadout": "settings"} if kind == "player_start" else {}).items():
            if values.get(key) == default:
                del values[key]
        entry["properties"] = values
        place = {"tiled_id": tiled_id, "layer_id": where.get("layer_id"), "layer": where["layer"],
                 "canvas": canvas, "pointer": pointer}
        return own, entry, place

    def room(self, group, pointer, where):
        room_id = self.identity(group)
        name = where.pop("layer")
        where.update(room=room_id, name=name or None)
        if room_id is None:
            self.unread.add(None)
        values = self.properties(group, {**self.registry["properties"], **self.registry["room"]["properties"]}, pointer, where)
        size = [values.pop(k, None) for k in ("width", "height")]
        size = size if None not in size else None
        values.pop("id", None)
        origin = [self.number(group, k, pointer, where, 0) for k in ("offsetx", "offsety")]
        where["canvas"] = origin
        if any(v % CELL for v in origin):
            self.error("room-offset", "房间的偏移须为 %d 的倍数。" % CELL, pointer, **where)
        data = {"id": room_id, "name": name, "size": size, "properties": values, "terrain": [], "objects": []}
        place = {"layer_id": where.get("layer_id"), "canvas": origin, "pointer": pointer, "terrain_layer_id": None}
        roles, holders = {}, {}
        for here, layer in self.entries(group, "layers", pointer, where):
            try:
                inside = {"room": room_id, "layer_id": self.tiled_id(layer, "图层", here, where), "canvas": origin}
                inside["layer"] = self.text(layer, "name", here, inside)
                role = self.text(layer, "class", here, inside)
                spec = self.registry["layers"].get(role)
                if spec is None or layer.get("type") != spec["type"]:
                    self.error("unknown-layer", "房间里只能有这几种图层：%s。" % "、".join(
                        "%s（类别 %s）" % (v["label"], k) for k, v in self.registry["layers"].items()), here, **inside, value=role)
                    self.unread.add(room_id)
                    continue
                roles.setdefault(role, []).append((here, inside))
                self.properties(layer, {}, here, inside)
                if any(self.number(layer, k, here, inside, 0) for k in ("offsetx", "offsety", "x", "y")):
                    self.error("layer-offset", "房间里的图层不能单独移动，请把偏移改回 0。", here, **inside)
                if spec["type"] == "tilelayer":
                    data["terrain"] = self.terrain(layer, here, inside, size)
                    place["terrain_layer_id"] = inside["layer_id"]
                    continue
                for at, node in self.entries(layer, "objects", here, inside):
                    try:
                        found = self.object(node, at, {k: v for k, v in inside.items() if k != "canvas"}, role, room_id, origin, size)
                    except _Malformed:
                        continue
                    if found and found[0]:
                        holders.setdefault(found[0], []).append(found[1:])
            except _Malformed:
                self.unread.add(room_id)
        for role, found in roles.items():
            for here, inside in found if len(found) > 1 else []:
                self.error("duplicate-layer", "一个房间只能有一个%s图层。" % self.registry["layers"][role]["label"], here, **inside,
                           others=[other["layer_id"] for _, other in found if other is not inside])
        for own, found in holders.items():
            same = sorted(at["tiled_id"] for _, at in found)[:SHOWN + 1]
            for entry, at in found if len(found) > 1 else []:
                self.error("duplicate-id", "编号 %s 在房间里重复，请给复制出来的对象换一个。" % own, at["pointer"],
                           **{k: v for k, v in at.items() if k != "pointer"}, room=room_id, object=entry["id"],
                           name=entry["name"] or None, property="id", value=own,
                           others=[number for number in same if number != at["tiled_id"]][:SHOWN])
        objects = sorted((item for found in holders.values() for item in found), key=lambda item: item[0]["id"] or "")
        data["objects"] = [entry for entry, _ in objects]
        return data, place, {entry["id"]: at for entry, at in objects}

    def level(self, data):
        specs = self.registry["level"]["properties"]
        versions = self.registry["schema_versions"]
        entries = data.get("properties")
        held = [(i, e) for i, e in enumerate(entries if isinstance(entries, list) else [])
                if isinstance(e, dict) and e.get("name") == "schema_version"]
        value = held[0][1].get("value") if held else None
        if type(value) is not int or value not in versions or held[0][1].get("type") != "int":
            # What the rest means depends on the version, so nothing else is read.
            self.error("schema-version", "地图格式版本 schema_version 应为 %s，不认识的版本不会读取。" % "、".join(map(str, versions)),
                       "/properties/%d" % held[0][0] if held else "", property="schema_version", value=value)
            return None
        head = self.properties(data, specs, "", {})
        for key, (wanted, text) in MAP_FORMAT.items():
            value = data.get(key)
            if value != wanted or isinstance(value, bool) != isinstance(wanted, bool):
                self.error("map-format", "%s，请在地图属性里修改。" % text, "/" + key if key in data else "", value=value)
        self.finite = data.get("infinite") is not True
        for here, entry in self.entries(data, "tilesets", "", {}):
            try:
                self.tileset(entry, here)
            except _Malformed:
                self.tilesets_complete = False
        rooms = []
        for here, layer in self.entries(data, "layers", "", {}):
            try:
                where = {}
                where["layer_id"] = self.tiled_id(layer, "图层", here, {})
                where["layer"] = self.text(layer, "name", here, where)
                role = self.text(layer, "class", here, where)
                if layer.get("type") != "group" or role != self.registry["room"]["class"]:
                    self.error("unknown-layer", "最外层只能放房间，也就是类别为 %s 的图层组。" % self.registry["room"]["class"], here,
                               **where, value=role)
                    self.unread.add(None)
                    continue
                rooms.append(self.room(layer, here, where))
            except _Malformed:
                self.unread.add(where.get("room"))
        layer_ids = {}  # room id -> the layers that have it
        for room, place, _ in rooms:
            layer_ids.setdefault(room["id"], []).append(place["layer_id"])
        for room, place, _ in rooms:
            others = [number for number in sorted(layer_ids[room["id"]])[:SHOWN + 1] if number != place["layer_id"]][:SHOWN]
            if room["id"] and others:
                self.error("duplicate-id", "房间编号 %s 重复。" % room["id"], place["pointer"], room=room["id"],
                           name=room["name"] or None, layer_id=place["layer_id"], canvas=place["canvas"], property="id",
                           value=room["id"], others=others)
        for value, spec, name, here, where in self.references:
            target, room_id = self.known.get(value), value.partition(".")[0]
            if target is None:  # not found, but it may be in a part that was not read
                fine = "." in value and (room_id in self.unread or None in self.unread and room_id not in layer_ids)
            else:
                fine = None in target or any(kind in target for kind in catalog.refs(spec))
            if fine and spec.get("scope") and where.get("room") and room_id != where["room"]:
                self.error("bad-reference", "%s %s 只能填同一个房间里的对象，“%s”在别的房间。" % (spec["label"], name, value),
                           here, **where, property=name, value=value)
            elif not fine:
                kind = "或".join(self.registry["kinds"][kind]["label"] for kind in catalog.refs(spec))
                none = not any(one in kinds for one in catalog.refs(spec) for kinds in self.known.values())
                self.error("bad-reference", "%s %s 指向的“%s”不能用，地图里还没有%s，先摆一个。" % (spec["label"], name, value, kind) if none else
                           "%s %s 要填某个%s的完整编号，写成“房间.对象”，现在的“%s”不存在或不是%s。" % (spec["label"], name, kind, value, kind),
                           here, **where, property=name, value=value)
        if self.errors:
            return None
        rooms.sort(key=lambda room: room[0]["id"])
        fixed = {key: head.pop(name) for key, name in (("schema_version", "schema_version"), ("id", "level_id"),
                                                       ("name", "name"), ("start", "start"))}
        return Level({"format": FORMAT, **fixed, "properties": head, "rooms": [room for room, _, _ in rooms]},
                     {room["id"]: place for room, place, _ in rooms},
                     {key: at for _, _, objects in rooms for key, at in objects.items()})


def _png_size(path):
    try:
        if not path.is_file():
            return None
        with open(path, "rb") as file:
            head = file.read(24)
    except (OSError, ValueError):
        return None
    return list(struct.unpack(">II", head[16:24])) if len(head) == 24 and head[:8] == b"\x89PNG\r\n\x1a\n" else None


def _rectangles(cells):
    """[x, y, width, height] in px. Equal runs in consecutive rows become one rectangle."""
    rows = {}
    for column, row in cells:
        rows.setdefault(row, set()).add(column)
    done, open_runs, previous = [], {}, None
    for row in [*sorted(rows), None]:  # None closes what is left
        columns = rows.get(row, set())
        starts = sorted(x for x in columns if x - 1 not in columns)
        ends = sorted(x for x in columns if x + 1 not in columns)
        before = open_runs if row is not None and row - 1 == previous else {}
        runs = {run: before.get(run, row) for run in zip(starts, ends)}
        done += [(run, top, previous) for run, top in open_runs.items() if run not in runs or before is not open_runs]
        open_runs, previous = runs, row
    return [[first * CELL, top * CELL, (last - first + 1) * CELL, (bottom - top + 1) * CELL]
            for (first, last), top, bottom in done]


def check(data, base):
    """(Level or None, errors). `base` is the folder tileset paths are relative to."""
    try:
        registry = catalog.load()
    except catalog.CatalogError as error:
        return None, [{"code": "catalog", "message": "类型表有误，不是地图的问题。详情：%s" % text, "pointer": ""} for text in error.problems]
    if not isinstance(data, dict):
        return None, [{"code": "unreadable", "message": "这不是 Tiled 的 JSON 地图。", "pointer": ""}]
    reader, level = _Reader(base, registry), None
    try:
        level = reader.level(data)
    except _Malformed:
        pass
    reader.errors.sort(key=lambda e: (e.get("room", ""), e.get("object", ""), e.get("tiled_id", 0), e.get("layer_id", 0),
                                      e["code"], e.get("property", ""), e["pointer"]))
    return level, reader.errors


def _once(pairs):
    found = dict(pairs)
    if len(found) != len(pairs):
        names = [key for key, _ in pairs]
        raise ValueError("%s 写了两次" % next(key for key in names if names.count(key) > 1))
    return found


def _json(raw):
    """Strict: a key that is there twice has no clear meaning."""
    return json.loads(raw.decode("utf-8-sig"), object_pairs_hook=_once)


def parse(raw):
    """(map data, errors) from the bytes of a .tmj file."""
    try:
        return _json(raw), []
    except (ValueError, RecursionError) as error:
        return None, [{"code": "unreadable", "message": utf8_safe("不是有效的 UTF-8 JSON。详情：%s" % error), "pointer": ""}]


def read(path):
    try:
        return parse(Path(path).read_bytes())
    except OSError as error:
        return None, [{"code": "unreadable", "message": "读不到文件：%s" % error.strerror, "pointer": ""}]


def public(path):
    """A path for reports: relative to the repository, or only the name."""
    path = Path(path).resolve()
    return path.relative_to(ROOT).as_posix() if path.is_relative_to(ROOT) else path.name


def describe(error):
    """One readable line."""
    if error.get("object"):
        place = error["object"]
    elif error.get("room"):
        place = "房间 " + error["room"]
    else:
        place = "房间" if error.get("name") else "地图"
    details = [error.get("name"), "图层 %s" % error["layer"] if error.get("layer") else None,
               "Tiled 对象 %d" % error["tiled_id"] if "tiled_id" in error else None,
               "画布 %s, %s" % tuple(error["canvas"]) if "canvas" in error else None]
    details = "，".join(d for d in details if d)
    return "%s%s  %s  [%s]" % (place, "（%s）" % details if details else "", error["message"], error["code"])


def use_utf8():
    """The same output on every system, also when another program reads it."""
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(encoding="utf-8", errors="backslashreplace")


def main(argv=None):
    parser = argparse.ArgumentParser(description="检查 Tiled 地图")
    parser.add_argument("maps", nargs="+", metavar="MAP")
    parser.add_argument("--json", action="store_true", help="输出机器可读的结果")
    use_utf8()
    args = parser.parse_args(argv)
    import export  # it builds on this module
    results = []
    for path in args.maps:
        results.append(export.run(path, Path(path).parent, public(path))[0])
        result = results[-1]
        if not args.json and result["ok"]:
            print("通过  %s  %s" % (result["source"], result["digest"]))
        elif not args.json:
            print("未通过  %s，%d 处" % (result["source"], len(result["errors"])), file=sys.stderr)
            for error in result["errors"]:
                print("  " + describe(error), file=sys.stderr)
    ok = all(result["ok"] for result in results)
    if args.json:
        print(json.dumps({"ok": ok, "maps": results}, ensure_ascii=False, indent=2))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
