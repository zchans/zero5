#!/usr/bin/env python3
"""Type registry of the level maps: catalog.json plus one file per module.

A later task adds `modules/<name>.json` instead of editing the core file. It may
add units, layers, terrain, templates and kinds, and give existing kinds, the
room or the level more optional properties through "extend". It cannot change or
replace anything that is already registered.
"""
import json
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
CATALOG = 1
ID = re.compile(r"[a-z][a-z0-9]*(-[a-z0-9]+)*")
TYPES = {"string": str, "int": int, "float": (int, float), "bool": bool}
# Who may change a value: anyone including an AI proposal, a person, or no one
# after the object was created.
EDIT = ("any", "human", "fixed")
SHAPES = ("point", "rectangle")
TABLES = ("units", "layers", "terrain", "templates", "kinds")
PROPERTY = {"label", "type", "format", "unit", "min", "max", "step", "values", "ref", "default", "required", "edit"}


class CatalogError(ValueError):
    def __init__(self, problems):
        super().__init__("\n".join(problems))
        self.problems = problems


def problem(spec, value):
    """What is wrong with a value of this property, or an empty string."""
    kind = spec["type"]
    if not isinstance(value, TYPES[kind]) or isinstance(value, bool) != (kind == "bool"):
        return "%r is not of type %s" % (value, kind)
    if spec.get("format") == "id" and not ID.fullmatch(value):
        return "%r is not a valid id" % value
    if "values" in spec and value not in spec["values"]:
        return "%r is not one of %s" % (value, ", ".join(map(str, spec["values"])))
    if kind in ("int", "float"):
        if not spec.get("min", value) <= value <= spec.get("max", value):  # also refuses NaN
            return "%r is outside %s to %s" % (value, spec.get("min", "any"), spec.get("max", "any"))
        if "step" in spec and value % spec["step"]:
            return "%r is not a multiple of %s" % (value, spec["step"])
    return ""


def _check_properties(where, properties, data, found):
    for name, spec in properties.items():
        at = "%s.%s" % (where, name)
        for key in spec.keys() - PROPERTY:
            found.append("%s: unknown field %s" % (at, key))
        if not spec.get("label") or spec.get("type") not in TYPES or spec.get("edit") not in EDIT:
            found.append("%s: needs a label, a known type and a known edit right" % at)
            continue
        if "unit" in spec and spec["unit"] not in data["units"]:
            found.append("%s: unknown unit %s" % (at, spec["unit"]))
        if "ref" in spec and spec["ref"] not in data["kinds"]:
            found.append("%s: refers to unknown kind %s" % (at, spec["ref"]))
        if ("default" in spec) == bool(spec.get("required")):
            found.append("%s: needs either a default or required" % at)
        elif "default" in spec and problem(spec, spec["default"]):
            found.append("%s: default %s" % (at, problem(spec, spec["default"])))


def _merge(data, module, name, found):
    if module.get("catalog") != CATALOG:
        found.append("%s: catalog version %r is not supported" % (name, module.get("catalog")))
        return
    if module.get("module") != name or not module.get("owner"):
        found.append("%s: needs its file name as module name, and an owner" % name)
    for key in module.keys() - {"catalog", "module", "owner", "extend", *TABLES}:
        found.append("%s: cannot set %s" % (name, key))
    for table in TABLES:
        for key, spec in module.get(table, {}).items():
            if key in data[table]:
                found.append("%s: %s %s is already registered" % (name, table, key))
            else:
                data[table][key] = spec
    for target, extra in module.get("extend", {}).items():
        owner = data[target] if target in ("level", "room") else data["kinds"].get(target)
        if owner is None:
            found.append("%s: extends unknown kind %s" % (name, target))
            continue
        for key, spec in extra.items():
            if key in owner["properties"] or key in data["properties"]:
                found.append("%s: %s.%s is already registered" % (name, target, key))
            elif "default" not in spec:
                found.append("%s: %s.%s needs a default, older maps do not have it" % (name, target, key))
            else:
                owner["properties"][key] = spec
    data["modules"].append(name)


def _check(data, found):
    for name, spec in data["templates"].items():
        if spec.get("kind") not in data["kinds"]:
            found.append("template %s: unknown kind %s" % (name, spec.get("kind")))
    for name, kind in data["kinds"].items():
        if not kind.get("label") or kind.get("shape") not in SHAPES or kind.get("edit") not in EDIT or not kind.get("anchor"):
            found.append("%s: needs a label, an anchor, a known shape and a known edit right" % name)
        if data["layers"].get(kind.get("layer"), {}).get("type") != "objectgroup":
            found.append("%s: unknown object layer %s" % (name, kind.get("layer")))
        for spec in kind.setdefault("properties", {}).values():
            if spec.get("values") == "templates":
                spec["values"] = sorted(t for t, v in data["templates"].items() if v.get("kind") == name)
        _check_properties(name, kind["properties"], data, found)
        for key in kind["properties"].keys() & data["properties"].keys():
            found.append("%s.%s: every object already has this property" % (name, key))
    for name in ("level", "room"):
        _check_properties(name, data[name]["properties"], data, found)
    _check_properties("object", data["properties"], data, found)


def load(folder=HERE):
    """The core registry merged with its modules. Raises CatalogError."""
    folder = Path(folder)
    data = json.loads((folder / "catalog.json").read_text(encoding="utf-8"))
    if data.get("catalog") != CATALOG:
        raise CatalogError(["catalog.json: catalog version %r is not supported" % data.get("catalog")])
    data["modules"] = []
    found = []
    for path in sorted((folder / "modules").glob("*.json")):
        _merge(data, json.loads(path.read_text(encoding="utf-8")), path.stem, found)
    _check(data, found)
    if found:
        raise CatalogError(found)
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
