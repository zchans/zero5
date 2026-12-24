"""Mutate the published skeletons. Re-sign edited graphics so each check stands alone."""

import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "tools/assets"
COMMON = ROOT / "prototype/assets/stages/common"


class Assets(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name)
        self.root = self.base / "common"
        shutil.copytree(COMMON, self.root)
        self.source = self.root / "SOURCE.md"
        self.png = self.root / "walker.png"
        self.meta = self.png.with_suffix(".json")

    def call(self, tool, *args, ok=True):
        result = subprocess.run(
            [sys.executable, TOOLS / tool, self.root, *args],
            capture_output=True,
            text=True,
        )
        log = result.stdout + result.stderr
        self.assertNotIn("Traceback", log)
        self.assertEqual(result.returncode == 0, ok, log)
        return log

    def invalid(self, reason):
        self.assertIn(reason, self.call("check.py", ok=False))

    def replace(self, file, value):
        old = hashlib.sha256(file.read_bytes()).hexdigest()
        if isinstance(value, Image.Image):
            value.save(file)
        else:
            file.write_text(json.dumps(value))
        new = hashlib.sha256(file.read_bytes()).hexdigest()
        self.source.write_text(self.source.read_text().replace(old, new))

    def test_valid(self):
        self.call("check.py")

    def test_dimensions(self):
        self.replace(self.png, Image.open(self.png).crop((0, 0, 300, 48)))
        self.invalid("尺寸")

    def test_palette(self):
        image = Image.open(self.png)
        for i in range(16):
            image.putpixel((i, 12), (i, 9, 7, 255))
        self.replace(self.png, image)
        self.invalid("色数")

    def test_alpha(self):
        image = Image.open(self.png)
        image.putpixel((9, 9), (0, 0, 0, 128))
        self.replace(self.png, image)
        self.invalid("半透明")

    def test_frames(self):
        data = json.loads(self.meta.read_text())
        data["anims"]["attack"]["frames"].pop()
        self.replace(self.meta, data)
        self.invalid("帧数")

    def test_foot(self):
        image = Image.open(self.png)
        tile = image.crop((56, 0, 112, 48))
        image.paste(Image.new("RGBA", tile.size), (56, 0))
        image.paste(tile.crop((0, 2, 56, 48)), (56, 0))
        self.replace(self.png, image)
        self.invalid("脚底")

    def test_body(self):
        data = json.loads(self.meta.read_text())
        data["body"][3] = 22
        self.replace(self.meta, data)
        self.invalid("身体框")

    def test_source(self):
        self.source.write_text(
            "\n".join(
                s for s in self.source.read_text().splitlines() if "walker.png" not in s
            )
        )
        self.invalid("漏记")

    def test_digest(self):
        self.meta.write_text(self.meta.read_text() + " ")
        self.invalid("SHA-256")

    def test_missing(self):
        self.png.unlink()
        self.invalid("walker.png")

    def test_timing(self):
        data = json.loads(self.meta.read_text())
        data["anims"]["tell"]["ticks"] = 7
        self.replace(self.meta, data)
        self.invalid("预告时长")

    def test_horizontal_slip(self):
        im = Image.open(self.png)
        im.paste(im.crop((0, 0, 54, 48)), (2, 0))
        self.replace(self.png, im)
        self.invalid("脚底偏移")

    def test_hover(self):
        file = self.root / "flier.json"
        data = json.loads(file.read_text())
        data["body"][1] += 6
        self.replace(file, data)
        self.invalid("20–28")

    def test_bad_json(self):
        self.meta.write_text("{")
        self.invalid("walker.png")

    def test_frame_reuse(self):
        data = json.loads(self.meta.read_text())
        data["anims"]["hurt"]["frames"] = [1]
        self.replace(self.meta, data)
        self.invalid("重复")

    def test_only_recolor(self):
        im = Image.open(self.png)
        im.paste(im.crop((6 * 56, 0, 7 * 56, 48)), (7 * 56, 0))
        self.replace(self.png, im)
        self.invalid("预告轮廓")

    def test_identical_tells(self):
        file = self.root / "heavy.png"
        im = Image.open(file)
        im.paste(im.crop((6 * 96, 0, 9 * 96, 72)), (12 * 96, 0))
        self.replace(file, im)
        self.invalid("预告轮廓")

    def test_one_pixel_tell(self):
        im = Image.open(self.png)
        tile = im.crop((6 * 56, 0, 7 * 56, 48))
        tile.putpixel(
            (10, 10),
            (
                next(c for n, c in im.getcolors() if c[3])
                if not tile.getpixel((10, 10))[3]
                else (0, 0, 0, 0)
            ),
        )
        im.paste(tile, (7 * 56, 0))
        self.replace(self.png, im)
        self.invalid("预告轮廓")

    def test_tell_matches_idle(self):
        im = Image.open(self.png)
        im.paste(im.crop((0, 0, 56, 48)), (6 * 56, 0))
        self.replace(self.png, im)
        self.invalid("预告轮廓")

    def test_pose_durations(self):
        for times in [[4, 12], [0, 20], [10], [True, 22], [13, 19]]:
            with self.subTest(times=times):
                data = json.loads(self.meta.read_text())
                data["anims"]["tell"]["ticks"] = times
                self.replace(self.meta, data)
                self.invalid("预告时长")

    def test_legacy_timing(self):
        data = json.loads(self.meta.read_text())
        data["version"] = 1
        for key, track in data["anims"].items():
            track["ticks"] = 12 if key == "tell" else 6
        self.replace(self.meta, data)
        self.call("check.py")

    def test_clipped(self):
        im = Image.open(self.png)
        im.putpixel((0, 20), next(c for n, c in im.getcolors() if c[3]))
        self.replace(self.png, im)
        self.invalid("触边")

    def test_stride(self):
        for name in ("walker", "shield", "biped"):
            data = json.loads((self.root / (name + ".json")).read_text())
            im = Image.open(self.root / (name + ".png"))
            w, h = data["frame"]
            fx, fy = data["foot"]
            soles = []
            for i in data["anims"]["move"]["frames"]:
                l, _, r, _ = im.crop((i * w, fy, (i + 1) * w, fy + 1)).getbbox()
                soles.append((l + r - 1) / 2 - fx)
            self.assertGreater(min(soles[::2]), 0)
            self.assertLess(max(soles[1::2]), 0)

    def test_license(self):
        self.source.write_text(self.source.read_text().replace("| 自制 |", "| 未知 |"))
        self.invalid("许可")

    def test_preview(self):
        dst = self.base / "out"
        self.call(
            "preview.py",
            "--actor",
            "walker:attack:1",
            "--actor",
            "flier",
            "--guides",
            "--out",
            dst,
        )
        im = Image.open(dst / "preview-1x.png")
        enlarged = Image.open(dst / "preview-4x.png")
        self.assertEqual(im.size, (240, 160))
        self.assertEqual(enlarged.size, (960, 640))
        self.assertEqual(
            enlarged.tobytes(),
            im.resize((960, 640), Image.Resampling.NEAREST).tobytes(),
        )
        outline = (121, 249, 218, 255)
        self.assertEqual(im.getpixel((24, 98)), outline)
        self.assertEqual(im.getpixel((38, 127)), outline)
        self.assertNotEqual(im.getpixel((39, 127)), outline)
        self.assertNotEqual(im.getpixel((24, 97)), outline)
        self.assertEqual(im.getpixel((113, 127)), (255, 102, 130, 255))

    def test_invalid_selection(self):
        self.call("preview.py", "--actor", "turret", "--actor", "turret", ok=False)
        self.call("preview.py", "--actor", "flier:move:4", ok=False)
        self.call("preview.py", "--out", self.root, ok=False)

    def test_stage(self):
        self.root = self.base / "stage"
        folder = self.root / "map"
        folder.mkdir(parents=True)
        (self.root / "actors").mkdir()
        for ext in (".png", ".json"):
            shutil.copy(COMMON / ("walker" + ext), self.root / "actors")
        # Metadata and actual bytes are checked independently in each directory.
        (self.root / "actors/SOURCE.md").write_text(
            "\n".join(s for s in self.source.read_text().splitlines() if "walker." in s)
        )
        background = Image.new("RGBA", (480, 160), "#112233")
        background.putpixel((0, 30), (255, 0, 0, 255))
        background.save(folder / "mid.png")
        Image.new("RGBA", (16, 16), "#badbad").save(folder / "tiles.png")
        (folder / "SOURCE.md").write_text(
            "\n".join(
                f"| {p.name} | 自制 | fixture | {hashlib.sha256(p.read_bytes()).hexdigest()} |"
                for p in folder.glob("*.png")
            )
        )
        dst = self.base / "out"
        self.call(
            "preview.py",
            "--offset",
            "479",
            "--stamp",
            "tiles:64:32:16:16:0",
            "--out",
            dst,
        )
        im = Image.open(dst / "preview-1x.png")
        self.assertEqual(im.getpixel((1, 30)), (255, 0, 0, 255))
        self.assertEqual(im.getpixel((64, 32)), (186, 219, 173, 255))
        self.assertEqual(im.getpixel((0, 130)), (186, 219, 173, 255))
        background.crop((0, 0, 240, 160)).save(folder / "mid.png")
        self.invalid("背景尺寸")

    def test_redraw(self):
        dst = self.base / "redrawn"
        subprocess.run([sys.executable, TOOLS / "draw_common.py", dst], check=True)
        for file in self.root.glob("*.png"):
            self.assertEqual(
                Image.open(file).tobytes(), Image.open(dst / file.name).tobytes()
            )
            self.assertEqual(
                json.loads(file.with_suffix(".json").read_text()),
                json.loads((dst / file.name).with_suffix(".json").read_text()),
            )

    def test_untracked_png(self):
        shutil.copy(self.png, self.root / "extra.png")
        self.invalid("extra.png")

    def test_missing_hash(self):
        digest = hashlib.sha256(self.png.read_bytes()).hexdigest()
        self.source.write_text(self.source.read_text().replace(digest, ""))
        self.invalid("SHA-256")

    def test_all_poses(self):
        for file in self.root.glob("*.json"):
            spec = json.loads(file.read_text())
            w, h = spec["frame"]
            image = Image.open(file.with_suffix(".png"))
            count = 16 if spec["rig"] in ("W", "S", "F", "T", "J") else 26
            poses = {
                image.crop((i * w, 0, (i + 1) * w, h)).tobytes() for i in range(count)
            }
            self.assertEqual(len(poses), count, file.name)
