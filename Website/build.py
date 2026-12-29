#!/usr/bin/env python3
"""Builds index.html, one self-contained file, from src/. No dependencies.

    python3 Website/build.py
"""
import base64
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
SRC = HERE / "src"
FONTS = HERE.parent / "Brand" / "Fonts"


def font(name: str) -> str:
    return "data:font/ttf;base64," + base64.b64encode((FONTS / name).read_bytes()).decode()


def logo(name: str) -> str:
    return (SRC / "logos" / name).read_text().strip()


css = re.sub(r"\{\{font:(.+?)\}\}", lambda m: font(m[1]), (SRC / "styles.css").read_text())
js = "\n".join((SRC / f).read_text() for f in ("rules.js", "data.js", "app.js"))
if "</script" in js:
    raise SystemExit("A source file contains </script, which would end the inline script early.")

# The header mark sits on cream or ink, so its ink letters take the text color. The orange line
# never changes.
mark = logo("totl-mark.svg").replace('fill="#141414"', 'fill="currentColor"')

page = (SRC / "template.html").read_text()
for key, value in {
    "mark": mark,
    "lockup-on-dark": logo("totl-logo-on-dark.svg"),
    "css": css,
    "js": f"(() => {{\n'use strict';\n{js}\n}})();",
}.items():
    page = page.replace("{{" + key + "}}", value)

left = re.findall(r"\{\{[\w:.-]+\}\}", page)
if left:
    raise SystemExit(f"Unfilled placeholders: {left}")

out = HERE / "index.html"
out.write_text(page)
print(f"{out}: {out.stat().st_size / 1024:.0f} KB")
