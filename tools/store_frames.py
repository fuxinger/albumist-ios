#!/usr/bin/env python3
"""The App Store screenshots with their sentence and iPhone frame (A83).

  python3 tools/store_frames.py RAW OUT [--bezel BEZEL.png] [--font FONT.otf]

RAW holds the simulator's pictures of StoreShotsUITests, named
<motif>-<name>-<language>-<width>x<height>.png (store-shots.yml; .jpg for draft placeholders). For each one OUT gets
<motif>-<language>-<width>x<height>.png at exactly the simulator's size (Apple: 1206 x 2622 for
"iPhone with Dynamic Island (medium display)", required; 1320 x 2868 for the large display):
the sentence of the motif from design/store-shots/sentences.json above, the screen in Apple's
iPhone frame below, slightly cut off at the bottom (docs/launch/SCREENSHOTS_VIDEO_PLAN.md).
RGB without alpha: App Store Connect refuses images with an alpha channel.

Apple's product bezel (Design Resources) and SF Pro are not in this public repository (their
licences allow use, not redistribution); .github/workflows/store-frames.yml downloads them from
Apple for each run. Without them a drawn frame and the system font stand in (drafts only).
Rendered with Playwright's Chromium (node, require('playwright')).
"""
from __future__ import annotations

import base64
import html
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SENTENCES = ROOT / "design/store-shots/sentences.json"
NAME = re.compile(r"^(\d)-[a-z0-9-]+-(de|en)-(\d+)x(\d+)\.(png|jpg)$")


def screen_hole(bezel: Path) -> tuple[int, int, int, int]:
    """The transparent screen area of a bezel PNG: (left, top, right, bottom), searched from the
    centre outwards (the corners outside the frame are transparent too)."""
    from PIL import Image
    image = Image.open(bezel).convert("RGBA")
    alpha = image.getchannel("A")
    w, h = image.size
    cx, cy = w // 2, h // 2
    if alpha.getpixel((cx, cy)) > 10:
        raise SystemExit(f"{bezel}: the centre is not transparent, no screen found")

    def walk(dx: int, dy: int) -> int:
        x, y = cx, cy
        while 0 <= x + dx < w and 0 <= y + dy < h and alpha.getpixel((x + dx, y + dy)) <= 10:
            x, y = x + dx, y + dy
        return x if dx else y

    return walk(-1, 0), walk(0, -1), walk(1, 0) + 1, walk(0, 1) + 1


def data_url(path: Path, kind: str) -> str:
    return f"data:{kind};base64," + base64.b64encode(path.read_bytes()).decode()


def page(shot: Path, motif: str, language: str, width: int, height: int, bezel: Path | None, font: Path | None) -> str:
    sentences = json.loads(SENTENCES.read_text())
    entry = sentences["motifs"][motif]
    dark = int(motif) in sentences["dark"]
    text = entry[language]
    kind = "image/jpeg" if shot.suffix == ".jpg" else "image/png"
    sub = entry.get("sub", {}).get(language, "")
    ink, soft, ground = ("#f5f5f7", "#a1a1a6", "#000000") if dark else ("#1d1d1f", "#6e6e73", "#ffffff")
    # The device: 84 % of the width, at the same place on every picture (they are seen side by side),
    # cut off a little at the bottom. The sentence above it shrinks until it fits (`FIT`).
    device_w = round(width * 0.84)
    top = round(height * entry.get("device_top", 0.215))
    font_face = ""
    family = "-apple-system, 'SF Pro Display', 'Inter Display', 'Inter', system-ui, sans-serif"
    if font:
        font_face = f"@font-face {{ font-family: 'Store'; src: url({data_url(font, 'font/otf')}); font-weight: 700; }}"
        family = "'Store', " + family
    if bezel:
        from PIL import Image
        bw, bh = Image.open(bezel).size
        left, top_hole, right, bottom = screen_hole(bezel)
        scale = device_w / bw
        device_h = round(bh * scale)
        screen = (f"left:{left * scale:.2f}px; top:{top_hole * scale:.2f}px; "
                  f"width:{(right - left) * scale:.2f}px; height:{(bottom - top_hole) * scale:.2f}px;")
        frame = (f'<img class="shot" src="{data_url(shot, kind)}" style="{screen} border-radius:{device_w * 0.11:.1f}px">'
                 f'<img class="bezel" src="{data_url(bezel, "image/png")}" style="width:{device_w}px; height:{device_h}px">')
    else:
        # Drafts only: a plain dark frame round the screen.
        rim = round(device_w * 0.032)
        inner_w = device_w - 2 * rim
        inner_h = round(inner_w * height / width)
        device_h = inner_h + 2 * rim
        frame = (f'<div class="rim" style="width:{device_w}px; height:{device_h}px; border-radius:{device_w * 0.14:.1f}px">'
                 f'<img class="shot" src="{data_url(shot, kind)}" style="left:{rim}px; top:{rim}px; '
                 f'width:{inner_w}px; height:{inner_h}px; border-radius:{device_w * 0.112:.1f}px"></div>')
    size = width * 0.083
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>
{font_face}
html, body {{ margin:0; width:{width}px; height:{height}px; overflow:hidden; background:{ground}; }}
.text {{ position:absolute; left:{width * 0.08:.0f}px; right:{width * 0.08:.0f}px; top:{height * 0.058:.0f}px;
  font-family:{family}; font-weight:700; color:{ink}; text-align:center; }}
h1 {{ margin:0; font-size:{size:.1f}px; line-height:1.12; letter-spacing:-0.015em; font-weight:700; white-space:pre; }}
p {{ margin:{size * 0.45:.1f}px 0 0; font-size:{size * 0.48:.1f}px; font-weight:600; color:{soft}; letter-spacing:0; }}
.device {{ position:absolute; left:{(width - device_w) / 2:.1f}px; top:{top}px; width:{device_w}px; height:{device_h}px; }}
.shot {{ position:absolute; object-fit:cover; }}
.bezel {{ position:absolute; left:0; top:0; }}
.rim {{ position:absolute; left:0; top:0; background:#1d1d1f; box-shadow:0 0 0 {max(2, device_w * 0.004):.1f}px #3a3a3c; }}
</style></head><body>
<div class="text"><h1>{html.escape(text)}</h1>{f"<p>{html.escape(sub)}</p>" if sub else ""}</div>
<div class="device">{frame}</div>
<script>{FIT % (width * 0.84, top - height * 0.035)}</script>
</body></html>"""


# The sentence keeps its own line breaks and shrinks (with its second line) until no line is wider
# than the text column and the whole sentence ends above the device.
FIT = """
document.fonts.ready.then(() => {
  const box = document.querySelector('.text'), h1 = box.querySelector('h1'), p = box.querySelector('p');
  const fits = () => h1.scrollWidth <= %f + 1 && box.getBoundingClientRect().bottom <= %f;
  let size = parseFloat(getComputedStyle(h1).fontSize);
  for (let i = 0; i < 40 && !fits(); i++) {
    size *= 0.97;
    h1.style.fontSize = size + 'px';
    if (p) p.style.fontSize = (size * 0.48) + 'px';
  }
  document.body.dataset.fitted = fits() ? 'yes' : 'no';
});
"""


RENDER = r"""
const { chromium } = require('playwright');
const jobs = JSON.parse(require('fs').readFileSync(process.argv[2], 'utf8'));
(async () => {
  const browser = await chromium.launch();
  for (const job of jobs) {
    const page = await browser.newPage({ viewport: { width: job.width, height: job.height }, deviceScaleFactor: 1 });
    await page.goto('file://' + job.html);
    await page.waitForFunction(() => document.body.dataset.fitted !== undefined);
    if (await page.evaluate(() => document.body.dataset.fitted) !== 'yes') throw new Error('sentence does not fit: ' + job.html);
    await page.screenshot({ path: job.png, fullPage: false });
    await page.close();
  }
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
"""


def main() -> None:
    args = sys.argv[1:]
    bezel = Path(args[args.index("--bezel") + 1]) if "--bezel" in args else None
    font = Path(args[args.index("--font") + 1]) if "--font" in args else None
    raw, out = Path(args[0]), Path(args[1])
    out.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp())
    jobs = []
    for shot in sorted(list(raw.glob("*.png")) + list(raw.glob("*.jpg"))):
        match = NAME.match(shot.name)
        if not match:
            print(f"skipped {shot.name}: not <motif>-<name>-<language>-<w>x<h>.png")
            continue
        motif, language, width, height = match.group(1), match.group(2), int(match.group(3)), int(match.group(4))
        html = work / (shot.stem + ".html")
        html.write_text(page(shot, motif, language, width, height, bezel, font))
        jobs.append({"html": str(html), "png": str(out / f"{motif}-{language}-{width}x{height}.png"),
                     "width": width, "height": height})
    (work / "jobs.json").write_text(json.dumps(jobs))
    (work / "render.js").write_text(RENDER)
    subprocess.run(["node", str(work / "render.js"), str(work / "jobs.json")], check=True)
    from PIL import Image
    for job in jobs:
        image = Image.open(job["png"]).convert("RGB")   # no alpha channel (App Store Connect)
        assert image.size == (job["width"], job["height"]), job
        image.save(job["png"], optimize=True)
        print(f"framed {Path(job['png']).name}")


if __name__ == "__main__":
    main()
