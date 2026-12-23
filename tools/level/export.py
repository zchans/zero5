#!/usr/bin/env python3
"""Turns a Tiled map into the level file the game reads, plus an index back into the map.

    python3 tools/level/export.py levels/demo.tmj [-o OUT.json] [--json]
    python3 tools/level/export.py - --base levels [--name NAME] [-o OUT.json] [--json]

The second form reads an unsaved map from standard input. The same content always
gives the same bytes. If anything is wrong with the map, nothing is written.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import validate  # noqa: E402

LINE = 110
INDEX_FORMAT, INDEX_VERSION = "zero5-level-index", 1


def _layout(value, prefix="", indent=0, top=False):
    """JSON text in which everything that fits on a line is on one line."""
    flat = prefix + json.dumps(value, ensure_ascii=False, allow_nan=False)
    if not isinstance(value, (dict, list)) or not value or not top and indent + len(flat) <= LINE:
        return " " * indent + flat
    if isinstance(value, dict):
        items = [_layout(v, json.dumps(k, ensure_ascii=False) + ": ", indent + 2) for k, v in value.items()]
    else:
        items = [_layout(v, "", indent + 2) for v in value]
    opening, closing = "{}" if isinstance(value, dict) else "[]"
    return "%s%s%s\n%s\n%s%s" % (" " * indent, prefix, opening, ",\n".join(items), " " * indent, closing)


def digest(level_text):
    return "sha256:" + hashlib.sha256(level_text.encode("utf-8")).hexdigest()


def text_of(level):
    """The level file of a validate.Level."""
    return _layout(level.data, top=True) + "\n"


def _build(data, base, source):
    """(level text, index as a dict)"""
    level, errors = validate.check(data, base)
    if errors:
        raise validate.MapError(errors)
    level_text = text_of(level)
    return level_text, {"format": INDEX_FORMAT, "schema_version": INDEX_VERSION, "level": level.data["id"],
                        "digest": digest(level_text), "source": validate.utf8_safe(source),
                        "rooms": level.rooms, "objects": level.objects}


def export(data, base, source=""):
    """(level text, index text). Raises validate.MapError."""
    level_text, index = _build(data, base, source)
    return level_text, _layout(index, top=True) + "\n"


def index_path(out):
    return Path(out).with_suffix(".index.json")


def in_the_way(out):
    """A file at the place of the output that is not an earlier export, such as a map or a tileset."""
    for path, kind in ((Path(out), validate.FORMAT), (index_path(out), INDEX_FORMAT)):
        if path.exists():
            try:
                if json.loads(path.read_bytes())["format"] == kind:
                    continue
            except (OSError, ValueError, KeyError, TypeError, RecursionError):
                pass
            return path
    return None


def write(level_text, index_text, out):
    """If the second file cannot be replaced, the first is put back. Should that fail too,
    or two exports write at once, the digest in the index does not match the level."""
    level, index = Path(out), index_path(out)
    level.parent.mkdir(parents=True, exist_ok=True)
    new, old = (index.with_name(".%s.%d.%s" % (index.name, os.getpid(), end)) for end in ("tmp", "old"))
    level_new = level.with_name(".%s.%d.tmp" % (level.name, os.getpid()))
    try:
        new.write_bytes(index_text.encode("utf-8"))
        level_new.write_bytes(level_text.encode("utf-8"))
        had_index = index.is_file()
        if had_index:
            old.write_bytes(index.read_bytes())
            shutil.copystat(index, old)
        os.replace(new, index)
        try:
            os.replace(level_new, level)
        except BaseException:
            if had_index:
                os.replace(old, index)
            else:
                index.unlink()
            raise
    finally:
        for path in (new, old, level_new):
            path.unlink(missing_ok=True)


def run(path, base, source):
    """(result for --json, (level text, index text) or None). Path "-" is standard input."""
    source = validate.utf8_safe(source)
    data, errors = validate.parse(sys.stdin.buffer.read()) if path == "-" else validate.read(path)
    if not errors:
        try:
            level_text, index = _build(data, base, source)
            return ({"ok": True, "source": source, "level": index["level"], "digest": index["digest"]},
                    (level_text, _layout(index, top=True) + "\n"))
        except validate.MapError as error:
            errors = error.errors
    return {"ok": False, "source": source, "errors": errors}, None


def main(argv=None):
    parser = argparse.ArgumentParser(description="把 Tiled 地图导出成关卡文件")
    parser.add_argument("map", metavar="MAP", help="地图文件，- 表示从标准输入读取")
    parser.add_argument("-o", "--output", type=Path, help="关卡文件，默认 build/levels/<关卡编号>.json")
    parser.add_argument("--base", type=Path, help="图块集路径相对的目录，默认是地图所在目录")
    parser.add_argument("--name", default="stdin", help="从标准输入读取时，索引里记录的来源名")
    parser.add_argument("--json", action="store_true", help="输出机器可读的结果")
    validate.use_utf8()
    args = parser.parse_args(argv)
    if args.output and (args.output.suffix != ".json" or args.output.name.endswith(".index.json")):
        parser.error("输出文件名须以 .json 结尾，且不能是 .index.json")
    stdin = args.map == "-"
    base = args.base or (Path() if stdin else Path(args.map).parent)
    name = validate.public(args.name) if stdin and Path(args.name).is_absolute() else args.name
    result, texts = run(args.map, base, name if stdin else validate.public(args.map))
    if texts:
        out = args.output or validate.ROOT / "build/levels" / (result["level"] + ".json")
        problem = ""
        try:
            other = in_the_way(out)
            if other:
                problem = "%s 不是以前导出的文件，没有覆盖它，请换个输出位置。" % other
            else:
                write(*texts, out)
                result.update(output=str(out), index=str(index_path(out)))
        except OSError as error:
            problem = "写不了 %s：%s。" % (out, error.strerror)
        if problem:
            texts = None
            result = {"ok": False, "source": result["source"],
                      "errors": [{"code": "unwritable", "message": problem, "pointer": ""}]}
    if args.json:
        print(json.dumps(result, ensure_ascii=False, indent=2))
    elif texts:
        print("已导出  %s → %s\n%s" % (result["source"], result["output"], result["digest"]))
    else:
        print("未导出，%s 有 %d 处错误" % (result["source"], len(result["errors"])), file=sys.stderr)
        for error in result["errors"]:
            print("  " + validate.describe(error), file=sys.stderr)
    return 0 if texts else 1


if __name__ == "__main__":
    sys.exit(main())
