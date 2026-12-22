#!/usr/bin/env python3
"""Build every Ferric Gharial sheet and the playable page. Needs numpy and Pillow.

    python3 art/enemies/gharial/build.py
"""
import base64
import json
from pathlib import Path

import anim
import arena
import draw
import hero
import kit
import props
from PIL import Image

OUT = Path(__file__).resolve().parent


def sheet(canvases, cols, file, palette):
    s, cell, origin = kit.pack(canvases, cols)
    kit.save(s, OUT / file, palette, transparency=0)
    return {"file": file, "cell": cell, "origin": origin, "columns": cols}


def exploded(name="idle0"):
    """The idle frame taken apart, one tile for each visible part."""
    kit.Canvas.trace = True
    c = draw.frame(**anim.FR[anim.NAMES.index(name)])
    kit.Canvas.trace = False
    seen = kit.visible_parts(c)
    tiles = [Image.fromarray(kit.rgba(c.layers[i], draw.PALETTE), "RGBA") for i in seen]
    tiles = [t.crop(t.getbbox()) for t in tiles]
    x = y = tall = 0
    im = Image.new("RGBA", (460, 300))
    for t in tiles:
        if x + t.width > 456:
            x, y, tall = 0, y + tall + 5, 0
        im.alpha_composite(t, (x, y))
        x += t.width + 6
        tall = max(tall, t.height)
    return im.crop((0, 0, 460, y + tall)), len(seen)


def main():
    frames = anim.render()
    names, stuff = props.build()
    hero.FR.clear(); hero.NAMES.clear()
    fx, clips = hero.effects()
    data = {
        "schema": "zero5-original-boss/v1", "id": "ferric-gharial", "facing": "left", "tick_hz": 60,
        "poles": draw.POLES, "base": draw.PALETTE,
        "boss": {**sheet(frames, 7, "sheet.png", draw.PALETTE), "names": anim.NAMES, "motions": anim.MOTIONS,
                 "tail": [[round(float(v), 1) for v in (*c.tail[0], c.tail[1])] for c in frames]},
        "props": {**sheet(stuff, 6, "props.png", draw.PALETTE), "names": names},
        "hero": {**sheet(hero.build(), 8, "hero.png", hero.PALETTE), "names": hero.NAMES},
        "fx": {**sheet(fx, 8, "fx.png", hero.PALETTE), "clips": clips},
    }
    kit.save(arena.render(), OUT / "arena.png", arena.PAL)
    parts, count = exploded()
    parts.save(OUT / "parts.png", optimize=True)
    data["parts"] = count
    (OUT / "gharial.json").write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n")
    b64 = {k: base64.b64encode((OUT / f).read_bytes()).decode() for k, f in
           (("boss", "sheet.png"), ("props", "props.png"), ("hero", "hero.png"), ("fx", "fx.png"), ("arena", "arena.png"), ("parts", "parts.png"))}
    page = OUT / "demo.template.html"
    if page.exists():
        t = page.read_text()
        for k, v in (("/*DATA*/0", json.dumps(data, ensure_ascii=False)), ("/*IMAGES*/0", json.dumps(b64)), ("/*FIGHT*/", (OUT / "fight.js").read_text()),
                     ("/*BOT*/", (OUT / "bot.js").read_text()), ("/*VIEW*/", (OUT / "view.js").read_text()), ("{{PARTS}}", str(count)), ("{{FRAMES}}", str(len(frames)))):
            assert k in t, k
            t = t.replace(k, v)
        (OUT / "demo.html").write_text(t)
    print(f"boss={len(frames)} props={len(stuff)} hero={len(hero.FR)} fx={len(fx)} parts={count}", {k: data[k]["cell"] for k in ("boss", "props", "hero", "fx")})


if __name__ == "__main__":
    main()
