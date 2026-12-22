#!/usr/bin/env python3
"""Sample Repair Factory zone entry times over several fresh Godot processes (PERF01).

Runs prototype/tests/profile_factory_enter.gd one process at a time, so that no
two samples compete for the CPU, then prints tables and writes one summary JSON.
Percentiles and medians use nearest rank: sorted[ceil(p / 100 * n) - 1].
"""
import argparse
import json
import math
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "prototype"
SCRIPT = "res://tests/profile_factory_enter.gd"
GODOT = "tools/godot-4.7/Godot_v4.7-stable_linux.x86_64"
KINDS = ("load", "first", "reload", "switch", "retry")
# Kinds that exist for many zones; load and reload only ever enter zone 01.
RANKED = ("first", "switch", "retry")
METRICS = ("enter_ms", "frame_ms")
PARTS = ("base_ms", "decode_ms", "build_ms", "res_ms", "scene_ms", "instantiate_ms", "ready_ms", "first_frame_ms")


def percentile(values, p):
    ordered = sorted(values)
    return ordered[max(0, math.ceil(p / 100 * len(ordered)) - 1)]


def spread(values):
    return {"median": percentile(values, 50), "p95": percentile(values, 95),
            "min": min(values), "max": max(values)}


def zone_stats(samples):
    """{kind: {zone: stats}} over all processes."""
    groups = {}
    for s in samples:
        groups.setdefault((s["kind"], int(s["zone"])), []).append(s)
    out = {}
    for kind, zone in sorted(groups, key=lambda k: (KINDS.index(k[0]), k[1])):
        rows = groups[kind, zone]
        stats = {"n": len(rows), "processes": len({s["process"] for s in rows})}
        for metric in METRICS:
            stats[metric] = spread([s[metric] for s in rows])
        for part in PARTS:
            values = [s[part] for s in rows if s.get(part) is not None]
            stats[part] = percentile(values, 50) if values else None
        out.setdefault(kind, {})[zone] = stats
    return out


def top_three(medians):
    return sorted(medians, key=lambda zone: (-medians[zone], zone))[:3]


def rank(samples, kind, metric):
    """Slowest three zones, how many processes agree on each, and the margin."""
    everything, per_process = {}, {}
    for s in samples:
        if s["kind"] == kind:
            everything.setdefault(int(s["zone"]), []).append(s[metric])
            per_process.setdefault(s["process"], {}).setdefault(int(s["zone"]), []).append(s[metric])
    if not everything:
        return None
    medians = {z: percentile(v, 50) for z, v in everything.items()}
    own = [top_three({z: percentile(v, 50) for z, v in zones.items()}) for zones in per_process.values()]
    ordered = sorted(medians, key=lambda zone: (-medians[zone], zone))
    return {
        "top": [{"zone": z, "median_ms": medians[z],
                 "processes_in_top3": sum(z in t for t in own)} for z in ordered[:3]],
        "processes": len(own),
        "fourth": {"zone": ordered[3], "median_ms": medians[ordered[3]]} if len(ordered) > 3 else None,
        "gap_to_fourth_ms": medians[ordered[2]] - medians[ordered[3]] if len(ordered) > 3 else None,
    }


def summarise(samples):
    slowest = {}
    for kind in RANKED:
        ranking = {metric: rank(samples, kind, metric) for metric in METRICS}
        if ranking["enter_ms"]:
            slowest[kind] = ranking
    kinds = {kind: {"zone%02d" % z: s for z, s in zones.items()}
             for kind, zones in zone_stats(samples).items()}
    return kinds, slowest


def print_tables(kinds, slowest):
    number = lambda v: "-" if v is None else "%.2f" % v
    for kind, zones in kinds.items():
        print("\n%s (ms)\nzone      n  procs |  enter med    p95    min    max |  frame med    p95    min    max |  base  decode  build" % kind)
        for zone, s in zones.items():
            cells = [number(s[m][k]) for m in METRICS for k in ("median", "p95", "min", "max")]
            print("%s %5d %5d | %10s %6s %6s %6s | %10s %6s %6s %6s | %5s %7s %6s" % (
                zone, s["n"], s["processes"], *cells, *(number(s[p]) for p in PARTS[:3])))
        if kind in ("load", "reload"):
            for zone, s in zones.items():
                print("  parts (median): resource load %s, scene change %s (instantiate %s, _ready %s), first shown frame %s"
                      % tuple(number(s[p]) for p in PARTS[3:]))
    print("\nslowest three zones (median; in how many processes it is in that process's own top three)")
    for kind, metrics in slowest.items():
        for metric, r in metrics.items():
            top = ", ".join("Z%02d %.2f (%d/%d)" % (t["zone"], t["median_ms"], t["processes_in_top3"], r["processes"]) for t in r["top"])
            gap = "" if r["fourth"] is None else " | 3rd-4th %.2f ms (4th Z%02d)" % (r["gap_to_fourth_ms"], r["fourth"]["zone"])
            print("  %-6s %-8s %s%s" % (kind, metric, top, gap))


def drop_page_cache():
    """Ask the kernel to forget the project's files before a cold start."""
    os.sync()
    for path in PROJECT.rglob("*"):
        if path.is_file():
            fd = os.open(path, os.O_RDONLY)
            try:
                os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_DONTNEED)
            finally:
                os.close(fd)


def cache_environment(cache):
    """Point every user directory and both shader caches (Godot's, Mesa's) at
    the run's own directory, so the machine's caches never leak into a run."""
    env = dict(os.environ)
    for key in ("XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "MESA_SHADER_CACHE_DIR"):
        env[key] = str(cache / key)
    # An inherited switch must not decide whether Mesa caches at all.
    env.pop("MESA_SHADER_CACHE_DISABLE", None)
    return env


def run_process(args, work, cache, passes, retries):
    """One fresh engine; returns its JSON or raises with the end of its log."""
    report, log = work / "process.json", work / "process.log"
    report.unlink(missing_ok=True)
    command = [str(args.godot), *engine_flags(args), "--path", str(PROJECT), "--script", SCRIPT, "--",
               str(report), "passes=%d" % passes, "retries=%d" % retries]
    if args.draw_all:
        command.append("draw=all")
    if not args.headless and not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
        command[:0] = ["xvfb-run", "-a"]
    env = cache_environment(cache)
    problem = ""
    with open(log, "wb") as out:
        proc = subprocess.Popen(command, env=env, stdout=out, stderr=subprocess.STDOUT, start_new_session=True)
        try:
            if proc.wait(timeout=args.timeout):
                problem = "exit code %d" % proc.returncode
        except subprocess.TimeoutExpired:
            problem = "no result after %s s" % args.timeout
        finally:
            # xvfb-run does not pass a kill on to the engine; end the whole group.
            if proc.poll() is None:
                os.killpg(proc.pid, signal.SIGKILL)
                proc.wait()
    text = log.read_text(errors="replace")
    tail = text[-4000:]
    if not problem and "SCRIPT ERROR:" in text:
        problem = "script error"
    if not problem and not report.is_file():
        problem = "no report written"
    if problem:
        raise RuntimeError("Godot process failed: %s\n%s" % (problem, tail))
    return json.loads(report.read_text())


def engine_flags(args):
    flags = ["--audio-driver", "Dummy", "--fixed-fps", "60", "--disable-vsync", "--resolution", args.resolution]
    return ["--headless", *flags] if args.headless else flags


def public(path_text):
    """Keep machine-specific directories out of the report."""
    head, sep, value = path_text.rpartition("=")
    if os.path.isabs(value):
        path = Path(value)
        value = str(path.relative_to(ROOT)) if path.is_relative_to(ROOT) else path.name
    return head + sep + value


def positive(text):
    value = int(text)
    if value < 1:
        raise argparse.ArgumentTypeError("must be 1 or more")
    return value


def not_negative(text):
    value = int(text)
    if value < 0:
        raise argparse.ArgumentTypeError("must be 0 or more")
    return value


def resolution(text):
    parts = text.split("x")
    if len(parts) != 2 or not all(p.isdigit() and int(p) > 0 for p in parts):
        raise argparse.ArgumentTypeError("expected WIDTHxHEIGHT")
    return text


def parse(argv):
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--processes", type=positive, default=20, help="fresh processes (default %(default)s)")
    p.add_argument("--repeat-processes", type=not_negative, default=5,
                   help="how many of them also do later passes and retries (default %(default)s)")
    p.add_argument("--passes", type=positive, default=9, help="route passes in a repeating process (default %(default)s)")
    p.add_argument("--retries", type=not_negative, default=8, help="retries per zone in a repeating process (default %(default)s)")
    p.add_argument("--resolution", type=resolution, default="240x160")
    p.add_argument("--headless", action="store_true", help="no rendering; frame_ms is then not the visible hitch")
    p.add_argument("--cold", action="store_true", help="drop the page cache of prototype/ before each process; only load and first")
    p.add_argument("--fresh-shaders", action="store_true",
                   help="empty shader caches for each process, as on the first launch after installing; only load and first")
    p.add_argument("--draw-all", action="store_true", help="draw the waiting frames too (to check that skipping them changes nothing)")
    p.add_argument("--output", type=Path, help="summary JSON")
    p.add_argument("--godot", type=Path, default=ROOT / GODOT)
    p.add_argument("--timeout", type=positive, default=180, help="seconds per process")
    args = p.parse_args(argv)
    args.godot = args.godot.resolve()
    if not (args.godot.is_file() and os.access(args.godot, os.X_OK)):
        p.error("Godot executable not found: %s" % args.godot)
    if args.cold:
        if not hasattr(os, "posix_fadvise"):
            p.error("--cold needs posix_fadvise (Linux)")
    # Later passes of the same process have warm caches again.
    if args.cold or args.fresh_shaders:
        args.repeat_processes = 0
    if args.output and not args.output.parent.is_dir():
        p.error("output directory does not exist: %s" % args.output.parent)
    return args


def plan(processes, repeating, passes, retries):
    """Spread the repeating processes over the run so drift hits all kinds."""
    repeating = min(repeating, processes)
    chosen = {i * processes // repeating for i in range(repeating)}
    return [(passes, retries) if i in chosen else (1, 0) for i in range(processes)]


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    args = parse(argv)
    samples, meta = [], None
    runs = plan(args.processes, args.repeat_processes, args.passes, args.retries)
    try:
        with TemporaryDirectory() as tmp:
            work = Path(tmp)
            if not args.fresh_shaders:
                # Fills the shader caches that every measured process then reuses:
                # the state of every launch but the first on a machine.
                print("warm-up process (discarded)", flush=True)
                run_process(args, work, work / "warm", 2, 1)
            for index, (passes, retries) in enumerate(runs):
                if args.cold:
                    drop_page_cache()
                print("process %d/%d passes=%d retries=%d" % (index + 1, len(runs), passes, retries), flush=True)
                cache = work / ("fresh%d" % index if args.fresh_shaders else "warm")
                result = run_process(args, work, cache, passes, retries)
                meta = result["meta"]
                samples += [dict(s, process=index) for s in result["samples"]]
    except (RuntimeError, OSError) as error:
        print("ENTER PROFILE FAILED: %s" % error, file=sys.stderr)
        return 1
    kinds, slowest = summarise(samples)
    print_tables(kinds, slowest)
    for key in ("passes", "retries"):
        del meta[key]
    meta.update({
        "processes": args.processes, "repeat_processes": min(args.repeat_processes, args.processes),
        "passes": args.passes, "retries": args.retries, "cold": args.cold,
        "shader_cache": "fresh" if args.fresh_shaders else "warm", "samples": len(samples),
        "percentile": "nearest rank",
        "command": " ".join(["python3", "tools/profile_factory_enter.py", *map(public, argv)]),
        "engine_command": " ".join([public(str(args.godot)), *engine_flags(args), "--path", "prototype",
                                    "--script", SCRIPT, "--", "OUT.json", "passes=N", "retries=N"]),
    })
    if args.output:
        try:
            args.output.write_text(json.dumps({"meta": meta, "kinds": kinds, "slowest": slowest}, indent="\t", ensure_ascii=False) + "\n")
        except OSError as error:
            print("ENTER PROFILE FAILED: cannot write %s (%s)" % (args.output, error.strerror), file=sys.stderr)
            return 1
    print("\nsamples=%d processes=%d" % (len(samples), args.processes))
    return 0


if __name__ == "__main__":
    # The engine has its own process group. Unwind on SIGTERM too, so that it ends
    # and the temporary directory goes.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))
    sys.exit(main())
