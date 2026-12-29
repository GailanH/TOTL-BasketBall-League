#!/usr/bin/env python3
"""Builds the site from src/. No dependencies.

    python3 Website/build.py             index.html (prototype) and launch.html (pre-launch draft)
    python3 Website/build.py --release   launch.html without the draft bar. Stops and lists what's
                                         missing if anything still needs an answer.

Settings for launch.html are in src/launch.ini.
"""
import argparse
import base64
import configparser
import html
import json
import re
import sys
from pathlib import Path
from urllib.parse import urljoin, urlsplit

HERE = Path(__file__).resolve().parent
SRC = HERE / "src"
FONTS = HERE.parent / "Brand" / "Fonts"
SOCIAL_IMAGE = "social-preview.png"
TITLE = "TOTL (Toe On The Line): ranked basketball in San Antonio"
SUMMARY = "Everyone starts at the same line and earns the climb. Help start San Antonio’s ranked basketball league."


def read(name):
    return (SRC / name).read_text(encoding="utf-8")


def font(name):
    return "data:font/ttf;base64," + base64.b64encode((FONTS / name).read_bytes()).decode()


def script(*names, setup=""):
    js = setup + "\n".join(read(n) for n in names)
    if "</script" in js.lower():
        sys.exit("A script source contains </script, which would end the inline script early.")
    return f"(() => {{\n'use strict';\n{js}\n}})();"


def assemble(target, values):
    """Keep this target's <!--@name--> blocks, drop the other's, and fill in {{values}}."""
    page = read("template.html")
    other = "launch" if target == "prototype" else "prototype"
    page = re.sub(rf"<!--@{other}-->.*?<!--@/{other}-->", "", page, flags=re.S)
    page = re.sub(rf"<!--@/?{target}-->", "", page)
    page = page.replace("{{launch-sections}}", read("launch-sections.html"))
    logo = lambda n: read(f"logos/{n}").strip()
    values = {
        # The header mark sits on cream or ink, so its ink letters take the text color. The
        # orange line never changes.
        "mark": logo("totl-mark.svg").replace('fill="#141414"', 'fill="currentColor"'),
        "lockup-on-dark": logo("totl-logo-on-dark.svg"),
        "css": re.sub(r"\{\{font:(.+?)\}\}", lambda m: font(m[1]), read("styles.css")),
        **values,
    }

    def fill(match):
        if match[1] not in values:
            sys.exit(f"Nothing fills {match[0]} in the {target} build.")
        return values[match[1]]

    return re.sub(r"\{\{([\w-]+)\}\}", fill, page)


def write(path, page):
    path.write_text(page, encoding="utf-8")
    print(f"{path}: {path.stat().st_size / 1024:.0f} KB")


def build_prototype():
    return assemble("prototype", {
        "html-class": "", "form-off": "", "form-button": "Join the waitlist",
        "js": script("rules.js", "data.js", "app.js", "league.js", "boot-prototype.js"),
    })


def build_launch(config_path, release):
    """Returns (page, what blocks a release, what is only worth knowing)."""
    ini = configparser.ConfigParser(interpolation=None)
    ini.optionxform = str
    with open(config_path, encoding="utf-8") as f:
        ini.read_file(f)
    get = lambda section, key: ini.get(section, key, fallback="").strip()
    missing, notes = [], []

    def todo(label):
        return f'<mark class="todo">[{label}]</mark>'

    def words(section, key, label, what):
        value = get(section, key)
        if not value:
            missing.append(f"[{section}] {key}: {what}")
            return todo(label)
        return html.escape(value)

    def url(key):
        value = get("launch", key)
        if value and (urlsplit(value).scheme != "https" or not urlsplit(value).hostname or re.search(r"\s", value)):
            sys.exit(f"[launch] {key} must be a full https:// address, not {value!r}.")
        return value

    def confirmed(key, label, what):
        if get("confirmed", key).lower() == "yes":
            return ""
        missing.append(f"[confirmed] {key}: {what}")
        return todo(label)

    campaign, endpoint, video, site = map(url, ("campaignURL", "waitlistEndpoint", "campaignVideoURL", "siteURL"))
    if not campaign:
        missing.insert(0, "[launch] campaignURL: the campaign page's address")
    if not endpoint:
        notes.append("waitlistEndpoint is empty: the waitlist form is switched off and says so.")
    if not site:
        notes.append("siteURL is empty: most apps won't show the preview image in a shared link.")

    email = get("launch", "contactEmail")
    if email and not re.fullmatch(r"[^\s@<>\"]+@[^\s@<>\"]+\.[^\s@<>\"]+", email):
        sys.exit(f"[launch] contactEmail doesn't look like an email address: {email!r}.")
    if email:
        contact = f'<a href="mailto:{html.escape(email)}">{html.escape(email)}</a>'
    else:
        missing.append("[launch] contactEmail: a public address, needed by the privacy note")
        contact = todo("CONTACT EMAIL")

    new_tab = 'target="_blank" rel="noopener"'
    said = '<span class="sr"> (opens in a new tab)</span>'
    if campaign:
        href = html.escape(campaign)
        header = (f'<a href="#/join" data-nav="join">Waitlist</a>\n'
                  f'      <a href="{href}" {new_tab} class="nav-back"><span class="wide">Back the campaign</span><span class="narrow">Back it</span>{said}</a>')
        actions = (f'<a class="btn btn-main" href="{href}" {new_tab}>Back the campaign{said}</a>'
                   '<a class="btn" href="#/join">Join the waitlist</a>')
    else:
        header = '<a href="#/join" data-nav="join" class="nav-join"><span class="wide">Join the waitlist</span><span class="narrow">Join</span></a>'
        actions = ('<a class="btn btn-main" href="#/join">Join the waitlist</a>'
                   '<span class="btn btn-off">Campaign opens soon</span>')
    if video:
        actions += f'<a class="btn" href="{html.escape(video)}" {new_tab}>Watch the video{said}</a>'

    bio = words("words", "founderBio", "FOUNDER BIO", "who is behind TOTL")
    bio = "".join(f"<p>{part.strip()}</p>" for part in re.split(r"\n\s*\.\s*\n", bio))

    image = urljoin(site.rstrip("/") + "/", SOCIAL_IMAGE) if site else SOCIAL_IMAGE
    tags = {"og:type": "website", "og:site_name": "TOTL", "og:title": TITLE, "og:description": SUMMARY, "og:image": image,
            "og:image:width": "1200", "og:image:height": "630",
            "og:image:alt": "Toe on the line: four pairs of basketball shoes lined up on an orange baseline"}
    if site:
        tags["og:url"] = site
    social = "\n".join(f'<meta property="{k}" content="{html.escape(v)}">' for k, v in tags.items())
    social += '\n<meta name="twitter:card" content="summary_large_image">\n'
    if not release:
        social += '<meta name="robots" content="noindex">\n'
    if not (HERE / SOCIAL_IMAGE).exists():
        missing.append(f"{SOCIAL_IMAGE}: run Website/tools/make_social_image.py")

    amount = lambda key, what: words("amounts", key, "AMOUNT", what)
    settings = json.dumps({"waitlistEndpoint": endpoint}).replace("<", "\\u003c")
    page = assemble("launch", {
        "html-class": ' class="no-bar"' if release else "",
        "draft-bar": "" if release else '<p class="proto"><strong>Pre-launch draft</strong></p>',
        "social": social, "header-actions": header, "main-actions": actions,
        "amount-goal": amount("goal", "the campaign goal"), "amount-courts": amount("courts", "court rental"),
        "amount-insurance": amount("insurance", "insurance"), "amount-kit": amount("kit", "kit"),
        "amount-filming": amount("filming", "filming"),
        "campaign-verb": "is open" if campaign else "opens",
        "campaign-step": "Back it on the campaign page. The link is at the top of this page." if campaign
        else "The link goes on this page that day. People on the waitlist who ask for news get an email.",
        "closing-line": "Back the first season, or join the waitlist to play in it." if campaign
        else "The campaign isn’t open yet. Join the waitlist to play in the first season, and ask for news to hear when the campaign opens.",
        "founder-bio": bio,
        "goal-not-met": words("words", "goalNotMet", "OWNER TO DECIDE", 'the answer to "What if the goal isn\'t met?"'),
        "tax-note": confirmed("taxAnswer", "TO BE CONFIRMED", "check the charity and tax answer"),
        "form-off": "" if endpoint else " disabled",
        "form-note": "" if endpoint else '<p class="proto-note"><strong>The waitlist isn’t open yet.</strong> This form is switched off. Nothing here is sent or saved.</p>',
        "form-button": "Join the waitlist" if endpoint else "Waitlist opens soon",
        "privacy-note": (lambda t: f"<p>{t}</p>" if t else "")(confirmed("privacyNote", "DRAFT, TO BE CONFIRMED", "approve the privacy note")),
        "contact": contact,
        "footer-contact": f"<br>{contact}" if email else "",
        "js": script("rules.js", "app.js", "boot-launch.js", setup=f"const LAUNCH = {settings};\n"),
    })

    # Catch placeholders typed straight into the words or the settings, not only empty ones.
    text = re.sub(r"<(style|script)>.*?</\1>", "", page, flags=re.S)
    known = {"[AMOUNT]", "[FOUNDER BIO]", "[OWNER TO DECIDE]", "[TO BE CONFIRMED]", "[DRAFT, TO BE CONFIRMED]", "[CONTACT EMAIL]"}
    found = set(re.findall(r"\[[A-Z][A-Z0-9 ,.:/'’-]+\]", text)) | set(re.findall(r"\b(?:TODO|TBD|Lorem ipsum)\b", text))
    leftover = found if not missing else found - known
    missing += [f"placeholder text on the page: {x}" for x in sorted(leftover)]
    return page, missing, notes


def main():
    args = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    args.add_argument("--release", action="store_true", help="build launch.html for real")
    args.add_argument("--config", type=Path, default=SRC / "launch.ini", help=argparse.SUPPRESS)  # for the tests
    args.add_argument("--out", type=Path, default=HERE / "launch.html", help=argparse.SUPPRESS)
    args = args.parse_args()

    page, missing, notes = build_launch(args.config, args.release)
    if args.release and missing:
        print("Not released. launch.html was not changed. Still missing:", file=sys.stderr)
        print("\n".join(f"  - {m}" for m in missing), file=sys.stderr)
        if notes:
            print("Also worth knowing:\n" + "\n".join(f"  - {n}" for n in notes), file=sys.stderr)
        sys.exit(1)
    if not args.release and args.out == HERE / "launch.html":
        write(HERE / "index.html", build_prototype())
    write(args.out, page)
    if missing:
        print(f"Draft only: {len(missing)} things block a release. List them with --release.")
    for note in notes:
        print(f"Note: {note}")


if __name__ == "__main__":
    main()
