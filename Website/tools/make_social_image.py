#!/usr/bin/env python3
"""Draws social-preview.png (1200x630) from the brand. Needs Playwright with Chromium.

    python3 Website/tools/make_social_image.py
"""
import re
import sys
sys.dont_write_bytecode = True
from pathlib import Path
from playwright.sync_api import sync_playwright

SITE = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(SITE))
from build import font, read  # noqa: E402

symbol = re.search(r"<symbol.*?</symbol>", read("template.html"), re.S)[0]
foot = lambda x, flip: f'<use href="#sole" x="0" y="0" width="54" height="140" transform="translate({x + 54 if flip else x} 0) scale({-1 if flip else 1} 1)"/>'
pairs = "".join(foot(x, True) + foot(x + 66, False) for x in (78, 380, 700, 1002))
page = f"""<!doctype html><meta charset="utf-8"><style>
@font-face {{ font-family: Anton; src: url({font('Anton-Regular.ttf')}); }}
@font-face {{ font-family: BC; src: url({font('BarlowCondensed-Bold.ttf')}); }}
* {{ margin: 0 }} body {{ width: 1200px; height: 630px; background: #F4EFE6; color: #141414; position: relative; overflow: hidden }}
h1 {{ position: absolute; left: 60px; top: 74px; font: 400 185px/.859 Anton; white-space: nowrap }}
.line {{ position: absolute; top: 232px; width: 100%; height: 22px; background: #E2672A }}
.floor {{ position: absolute; inset: 254px 0 0; background: repeating-linear-gradient(90deg, #C99757 0 1px, transparent 1px 46px) #D8A86A }}
p {{ position: absolute; left: 0; right: 0; bottom: 0; background: #141414; color: #F4EFE6; font: 700 50px/1 BC; padding: 38px 60px 44px }}
.sole-rubber {{ fill: #141414 }} .sole-tread {{ fill: none; stroke: #D8A86A; stroke-width: 2 }}
</style><h1>TOE ON THE LINE</h1><div class="line"></div>
<div class="floor"><svg width="1200" height="160"><defs>{symbol}</defs>{pairs}</svg></div>
<p>TOTL: ranked basketball for adults in San Antonio</p>"""

with sync_playwright() as p:
    browser = p.chromium.launch()
    tab = browser.new_page(viewport={"width": 1200, "height": 630})
    tab.set_content(page)
    tab.evaluate("document.fonts.ready")
    tab.screenshot(path=SITE / "social-preview.png")
    browser.close()
print(SITE / "social-preview.png")
