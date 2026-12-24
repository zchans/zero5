#!/usr/bin/env python3
"""Type registry of the level maps: catalog.json plus one file per module.

A later task adds `modules/<name>.json` instead of editing the core file. It may
add units, layers, terrain, templates and kinds, and give existing kinds, the
room or the level more optional properties through "extend". It cannot change or
replace anything that is already registered.
"""
import json
import math
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
CATALOG = 1
ID = re.compile(r"[a-z][a-z0-9]*(-[a-z0-9]+)*")
NAME = re.compile(r"[a-z][a-z0-9]*([_-][a-z0-9]+)*")
NUMBER = (int, float)
LIMIT = 1 << 31  # of any number in a map
TYPES = {"string": str, "int": int, "float": NUMBER, "bool": bool}
# Who may change a value: anyone including an AI proposal, a person, or no one
# after the object was created.
EDIT = ("any", "human", "fixed")
SHAPES = ("point", "rectangle")
LAYERS = ("tilelayer", "objectgroup")
# Fields of an entry in each table: (required, optional), with their JSON types.
TABLES = {
    "units": None,  # name -> description
    "layers": ({"label": str, "type": str}, {}),
    "terrain": ({"label": str, "edit": str, "runtime": str}, {"cell": str, "tileset": str}),
    "templates": ({"label": str, "kind": str, "runtime": str}, {"assets": str}),
    "kinds": ({"label": str, "layer": str, "shape": str, "anchor": str, "edit": str, "preview": dict,
               "runtime": dict, "properties": dict}, {"height": int, "min_width": int, "min_height": int}),
}
PROPERTY = ({"label": str, "type": str, "edit": str},
            {"format": str, "unit": str, "min": NUMBER, "max": NUMBER, "step": int, "values": (list, str), "labels": dict,
             "ref": (str, list), "scope": str, "default": object, "required": bool})
OWNERS = ("level", "room")  # what "extend" may name besides a kind


class CatalogError(ValueError):
    def __init__(self, problems):
        super().__init__("\n".join(problems))
        self.problems = problems


def _is(value, kind):
    """isinstance, but true and false are not numbers."""
    return isinstance(value, kind) and (kind in (bool, object) or not isinstance(value, bool))


def has_type(spec, value):
    return _is(value, TYPES[spec["type"]]) and not (isinstance(value, float) and not math.isfinite(value))


def refs(spec):
    """The kinds that a property can refer to."""
    named = spec.get("ref", [])
    return named if isinstance(named, list) else [named]


def problem(spec, value):
    """What is wrong with a value of this property, or an empty string.

    Whether the object a "ref" names exists is for the caller to check."""
    kind = spec["type"]
    if not has_type(spec, value):
        return "%r is not of type %s" % (value, kind)
    if isinstance(value, NUMBER) and abs(value) > LIMIT:
        return "%r is too large" % value
    if spec.get("format") == "id" and not ID.fullmatch(value):
        return "%r is not a valid id" % value
    if "values" in spec and value not in spec["values"]:
        return "%r is not one of %s" % (value, ", ".join(map(str, spec["values"])))
    if not spec.get("min", value) <= value <= spec.get("max", value):
        return "%r is outside %s to %s" % (value, spec.get("min", "any"), spec.get("max", "any"))
    if "step" in spec and value % spec["step"]:
        return "%r is not a multiple of %s" % (value, spec["step"])
    return ""


def _entry(at, entry, fields, found):
    """Whether an entry is a dict with the required and no unknown fields, each of the right type."""
    if not isinstance(entry, dict):
        found.append("%s: is not an object" % at)
        return False
    required, optional = fields
    known = {**required, **optional}
    wrong = ["needs " + key for key in required if not entry.get(key) and entry.get(key) != {}]
    wrong += ["unknown field " + key for key in entry if key not in known]
    wrong += ["%s has the wrong type" % key for key in entry if key in known and not _is(entry[key], known[key])]
    if entry.get("edit", "any") not in EDIT:
        wrong.append("unknown edit right %s" % entry["edit"])
    found += ["%s: %s" % (at, text) for text in wrong]
    return not wrong


def _property(at, spec, data, found):
    if not _entry(at, spec, PROPERTY, found):
        return
    if spec["type"] not in TYPES:
        found.append("%s: unknown type %s" % (at, spec["type"]))
        return
    text, number = spec["type"] == "string", spec["type"] in ("int", "float")
    wrong = []
    if "unit" in spec and spec["unit"] not in data["units"]:
        wrong.append("unknown unit %s" % spec["unit"])
    if "ref" in spec and not refs(spec) or not all(isinstance(kind, str) and kind in data["kinds"] for kind in refs(spec)):
        wrong.append("refers to unknown kind %s" % spec["ref"])
    if "scope" in spec and (spec["scope"] != "room" or "ref" not in spec):
        wrong.append("scope must be room, and only a ref can have it")
    if spec.get("format", "id") != "id" or {"format", "ref"} & spec.keys() and not text:
        wrong.append("format must be id, and only a string can have a format or a ref")
    if {"min", "max", "step"} & spec.keys() and not number or spec.get("step", 1) < 1:
        wrong.append("only a number can have limits, and step must be positive")
    if "values" in spec and (not isinstance(spec["values"], list) or not spec["values"]):
        wrong.append("values must be a list that is not empty")
    if "labels" in spec and (not isinstance(spec.get("values"), list) or set(spec["labels"]) != set(spec["values"])
                             or not all(isinstance(text, str) and text for text in spec["labels"].values())):
        wrong.append("labels must name every one of the values")
    if ("default" in spec) == spec.get("required", False):
        wrong.append("needs either a default or required")
    if not wrong and "default" in spec:
        wrong = [text for text in [problem(spec, spec["default"])] if text]
        if spec.get("ref") and spec["default"]:
            wrong.append("a reference can only default to an empty string")
        wrong = ["default " + text for text in wrong]
    found += ["%s: %s" % (at, text) for text in wrong]


def _read(path, found):
    """A registry file whose tables are dicts, or None."""
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        found.append("%s: %s" % (path.name, error))
        return None
    if not isinstance(data, dict) or data.get("catalog") != CATALOG:
        found.append("%s: needs catalog version %d" % (path.name, CATALOG))
        return None
    if data.get("module") != ("core" if path.name == "catalog.json" else path.stem) or not data.get("owner"):
        found.append("%s: needs its file name as module name, and an owner" % path.name)
    bad = [key for key in (*TABLES, "extend") if not isinstance(data.get(key, {}), dict)]
    found += ["%s: %s is not an object" % (path.name, key) for key in bad]
    return None if bad else data


def _add_tables(data, module, name, found):
    for key in module.keys() - {"catalog", "module", "owner", "extend", *TABLES}:
        found.append("%s: cannot set %s" % (name, key))
    for table in TABLES:
        for key, entry in module.get(table, {}).items():
            if key in data[table]:
                found.append("%s: %s %s is already registered" % (name, table, key))
            else:
                data[table][key] = entry


def _extend(data, module, name, found):
    for target, extra in module.get("extend", {}).items():
        owner = data[target] if target in OWNERS else data["kinds"].get(target)
        if not isinstance(owner, dict) or not isinstance(owner.get("properties"), dict) or not isinstance(extra, dict):
            found.append("%s: cannot extend %s" % (name, target))
            continue
        for key, spec in extra.items():
            if key in owner["properties"] or key in data["properties"]:
                found.append("%s: %s.%s is already registered" % (name, target, key))
            elif not isinstance(spec, dict) or "default" not in spec:
                found.append("%s: %s.%s needs a default, older maps do not have it" % (name, target, key))
            else:
                owner["properties"][key] = spec


def _check(data, found):
    for table, fields in TABLES.items():
        for name, entry in data[table].items():
            at = "%s %s" % (table, name)
            if not NAME.fullmatch(name) or table == "kinds" and name in OWNERS:
                found.append("%s: not a valid name" % at)
            if fields is None:
                if not entry or not isinstance(entry, str):
                    found.append("%s: needs a description" % at)
            else:
                _entry(at, entry, fields, found)
    if found:
        return
    for name, layer in data["layers"].items():
        if layer["type"] not in LAYERS:
            found.append("layers %s: unknown type %s" % (name, layer["type"]))
    cells = [entry["cell"] for entry in data["terrain"].values() if "cell" in entry]
    if len(set(cells)) < len(cells):
        found.append("terrain: two entries use the same cell")
    for name, template in data["templates"].items():
        if template["kind"] not in data["kinds"]:
            found.append("templates %s: unknown kind %s" % (name, template["kind"]))
    for name, kind in data["kinds"].items():
        if kind["shape"] not in SHAPES:
            found.append("kinds %s: unknown shape %s" % (name, kind["shape"]))
        if data["layers"].get(kind["layer"], {}).get("type") != "objectgroup":
            found.append("kinds %s: unknown object layer %s" % (name, kind["layer"]))
        offset = kind["runtime"].get("offset")
        if not isinstance(kind["runtime"].get("source"), str) or not isinstance(offset, list) \
                or len(offset) != 2 or not all(_is(v, NUMBER) for v in offset):
            found.append("kinds %s: runtime needs a source and an offset" % name)
        for spec in kind["properties"].values():
            if isinstance(spec, dict) and spec.get("values") == "templates":
                spec["values"] = sorted(key for key, t in data["templates"].items() if t["kind"] == name)
        for key in kind["properties"].keys() & data["properties"].keys():
            found.append("%s.%s: every object already has this property" % (name, key))
    owners = {"object": data["properties"], **{key: data[key]["properties"] for key in OWNERS},
              **{name: kind["properties"] for name, kind in data["kinds"].items()}}
    for owner, properties in owners.items():
        for name, spec in properties.items():
            if not NAME.fullmatch(name):
                found.append("%s.%s: not a valid name" % (owner, name))
            _property("%s.%s" % (owner, name), spec, data, found)


def load(folder=HERE, with_modules=True):
    """The core registry, by default merged with its modules. Raises CatalogError."""
    folder, found = Path(folder), []
    data = _read(folder / "catalog.json", found)
    if data is None:
        raise CatalogError(found)
    for table in TABLES:
        data.setdefault(table, {})
    if not isinstance(data.get("properties"), dict) or not data.get("schema_versions") \
            or not all(isinstance(data.get(key), dict) and isinstance(data[key].get("properties"), dict) for key in OWNERS):
        raise CatalogError(found + ["catalog.json: needs schema_versions, properties, level and room"])
    paths = sorted((folder / "modules").glob("*.json")) if with_modules else []
    modules = {path.name: _read(path, found) for path in paths}
    modules = {name: module for name, module in modules.items() if module is not None}
    # All tables first, so that a module can extend a kind of any other module.
    for step in (_add_tables, _extend):
        for name, module in modules.items():
            step(data, module, name, found)
    _check(data, found)
    if found:
        raise CatalogError(found)
    data["modules"] = [Path(name).stem for name in modules]
    return data


def main():
    try:
        data = load()
    except CatalogError as error:
        print(error, file=sys.stderr)
        return 1
    print("catalog %d, map format %s, modules: %s" % (data["catalog"], data["schema_versions"], ", ".join(data["modules"]) or "none"))
    for name, kind in data["kinds"].items():
        print("%s  %s, %s, %s" % (name, kind["label"], kind["shape"], kind["anchor"]))
        for key, spec in kind["properties"].items():
            print("  %s  %s = %r %s" % (key, spec["label"], spec.get("default"), spec.get("unit", "")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
