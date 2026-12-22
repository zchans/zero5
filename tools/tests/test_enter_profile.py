"""Unit tests of the zone entry sampling driver, with a fake Godot. No display."""
from contextlib import redirect_stderr, redirect_stdout
import io
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
from tempfile import TemporaryDirectory
import time
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import profile_factory_enter as tool  # noqa: E402

# Writes the report the real script would write, and logs where its caches are.
FAKE = """#!%s
import json, os, sys
keys = ("XDG_DATA_HOME", "XDG_CACHE_HOME", "MESA_SHADER_CACHE_DIR")
with open(os.path.join(os.path.dirname(os.path.abspath(sys.argv[0])), "calls"), "a") as log:
    log.write(json.dumps([os.environ[k] for k in keys]) + "\\n")
report = sys.argv[sys.argv.index("--") + 1]
sample = {"kind": "first", "zone": 1, "ordinal": 1, "enter_ms": 2.0, "frame_ms": 5.0}
json.dump({"meta": {"passes": 1, "retries": 0}, "samples": [sample]}, open(report, "w"))
""" % sys.executable


def made_up(kind, zone, process, value):
    return {"kind": kind, "zone": zone, "process": process, "enter_ms": value, "frame_ms": value + 3}


class StatisticsTest(unittest.TestCase):
    def test_nearest_rank(self):
        values = [5, 1, 4, 2, 3]
        self.assertEqual(tool.percentile(values, 50), 3)
        self.assertEqual(tool.percentile(values, 95), 5)
        self.assertEqual(tool.percentile(list(range(1, 41)), 95), 38)
        self.assertEqual(tool.percentile([7], 0), 7)

    def test_ranking_and_stability(self):
        medians = [{1: 9, 2: 8, 3: 7, 4: 1}, {1: 9, 2: 8, 3: 1, 4: 7}, {1: 9, 2: 8, 3: 7, 4: 1}]
        samples = [made_up("retry", z, p, v) for p, zones in enumerate(medians) for z, v in zones.items()]
        r = tool.rank(samples, "retry", "enter_ms")
        self.assertEqual([(t["zone"], t["processes_in_top3"]) for t in r["top"]], [(1, 3), (2, 3), (3, 2)])
        self.assertEqual(r["processes"], 3)
        self.assertEqual(r["fourth"], {"zone": 4, "median_ms": 1})
        self.assertEqual(r["gap_to_fourth_ms"], 6)
        self.assertIsNone(tool.rank(samples, "switch", "enter_ms"))

    def test_repeating_processes_are_spread(self):
        runs = tool.plan(20, 5, 9, 8)
        self.assertEqual([i for i, run in enumerate(runs) if run == (9, 8)], [0, 4, 8, 12, 16])
        self.assertEqual(runs.count((1, 0)), 15)
        self.assertEqual(tool.plan(2, 5, 9, 8), [(9, 8)] * 2)

    def test_report_hides_local_directories(self):
        self.assertEqual(tool.public("--output=/somewhere/private/a.json"), "--output=a.json")
        self.assertEqual(tool.public(str(tool.ROOT / "tools/x")), "tools/x")


class DriverTest(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.directory = Path(tmp.name)
        self.godot = self.directory / "godot"
        self.report = self.directory / "summary.json"

    def run_tool(self, script, *args):
        self.godot.write_text(script)
        self.godot.chmod(0o755)
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = tool.main(["--headless", "--godot", str(self.godot), "--output", str(self.report), *args])
        return code, out.getvalue() + err.getvalue()

    def caches(self):
        return [json.loads(line) for line in (self.directory / "calls").read_text().splitlines()]

    def test_warm_caches_are_shared_and_private(self):
        code, text = self.run_tool(FAKE, "--processes", "2")
        self.assertEqual(code, 0, text)
        calls = self.caches()
        self.assertEqual(len(calls), 3)  # with the discarded warm-up
        self.assertEqual(calls, [calls[0]] * 3)
        report = json.loads(self.report.read_text())
        self.assertEqual(report["meta"]["shader_cache"], "warm")
        self.assertEqual(report["kinds"]["first"]["zone01"]["n"], 2)
        self.assertNotIn(str(self.directory), self.report.read_text())

    def test_fresh_caches_differ_per_process(self):
        code, text = self.run_tool(FAKE, "--processes", "2", "--fresh-shaders")
        self.assertEqual(code, 0, text)
        calls = self.caches()
        self.assertEqual(len(calls), 2)
        for first, second in zip(*calls):
            self.assertNotEqual(first, second)
        meta = json.loads(self.report.read_text())["meta"]
        self.assertEqual((meta["shader_cache"], meta["repeat_processes"]), ("fresh", 0))

    def test_bad_arguments(self):
        for args in (["--processes", "0"], ["--passes", "0"], ["--retries", "-1"], ["--resolution", "240"],
                     ["--processes", "1.5"], ["--unknown"], ["--output", str(self.directory / "no/x.json")]):
            with self.subTest(args=args), self.assertRaises(SystemExit) as raised:
                self.run_tool(FAKE, *args)
            self.assertEqual(raised.exception.code, 2)
        self.assertFalse((self.directory / "calls").exists())

    def test_failures_propagate(self):
        head = "#!%s\n" % sys.executable
        for body, expected in (("print('boom'); sys.exit(1)", "exit code 1"),
                               ("print('SCRIPT ERROR: x')", "script error"),
                               ("print('quiet')", "no report written"),
                               ("import time; time.sleep(30)", "no result after")):
            with self.subTest(expected=expected):
                code, text = self.run_tool(head + "import sys\n" + body, "--timeout", "3")
                self.assertEqual(code, 1, text)
                self.assertIn(expected, text)
                self.assertFalse(self.report.exists())

    def test_termination_ends_the_engine(self):
        pid_file = self.directory / "pid"
        self.godot.write_text("#!%s\nimport os, time\nopen(%r, 'w').write(str(os.getpid()))\ntime.sleep(30)\n"
                              % (sys.executable, str(pid_file)))
        self.godot.chmod(0o755)
        driver = subprocess.Popen([sys.executable, "-B", tool.__file__, "--headless", "--godot", str(self.godot)],
                                  env=dict(os.environ, TMPDIR=str(self.directory)), stdout=subprocess.DEVNULL)
        self.addCleanup(driver.kill)
        deadline = time.monotonic() + 10
        while not (pid_file.exists() and pid_file.read_text()) and time.monotonic() < deadline:
            time.sleep(0.02)
        engine = int(pid_file.read_text())
        driver.send_signal(signal.SIGTERM)
        self.assertEqual(driver.wait(timeout=10), 143)
        with self.assertRaises(ProcessLookupError):
            os.kill(engine, 0)
        self.assertEqual(sorted(p.name for p in self.directory.iterdir()), ["godot", "pid"])


if __name__ == "__main__":
    unittest.main()
