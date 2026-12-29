#!/usr/bin/env python3
"""Clicks through both built pages in Chromium. Needs: pip install playwright (and a Chromium).

    python3 Website/tests/site_check.py [folder for screenshots]
"""
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from playwright.sync_api import sync_playwright

SITE = Path(__file__).resolve().parent.parent
PAGE = (SITE / "index.html").as_uri()
SHOTS = Path(sys.argv[1]) if len(sys.argv) > 1 else None
ROUTES = ["", "schedule", "leaderboard", "join"]
problems = []


def ok(cond, what):
    print(("ok    " if cond else "FAIL  ") + what)
    if not cond:
        problems.append(what)


# Visible text under 4.5:1 against its nearest solid background. The phone's Home screen is a
# picture of the app (role=img), whose accent on cream is 4.47:1, so it's left out.
CONTRAST = r"""() => {
  const lum = c => { const f = c.map(v => (v/=255) <= .03928 ? v/12.92 : ((v+.055)/1.055)**2.4); return .2126*f[0]+.7152*f[1]+.0722*f[2]; };
  const parse = s => (s.match(/[\d.]+/g) || []).map(Number);
  const out = [], walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  while (walker.nextNode()) {
    const n = walker.currentNode, el = n.parentElement;
    if (!n.data.trim() || !el.checkVisibility({visibilityProperty:true}) || el.closest('.sr,script,style,svg,[aria-hidden=true],[role=img],.skip') || el.closest('label')?.querySelector(':disabled')) continue;
    let b = el; while (b && (parse(getComputedStyle(b).backgroundColor)[3] ?? 1) === 0) b = b.parentElement;
    const bg = parse(getComputedStyle(b || document.body).backgroundColor), cs = getComputedStyle(el), fg = parse(cs.color);
    const [x, y] = [lum(fg.slice(0,3)), lum(bg.slice(0,3))].sort((p, q) => q - p), r = (x+.05)/(y+.05);
    if (r < 4.5) out.push(`${r.toFixed(2)} "${n.data.trim().slice(0, 40)}"`);
  }
  return out;
}"""

with sync_playwright() as p:
    browser = p.chromium.launch()
    for scheme in ("light", "dark"):
        for w, h in ((360, 740), (390, 844), (768, 1024), (1024, 768), (1440, 900)):
            ctx = browser.new_context(viewport={"width": w, "height": h}, color_scheme=scheme)
            page = ctx.new_page()
            noise = []
            page.on("console", lambda m: noise.append(m.text) if m.type in ("error", "warning") else None)
            page.on("pageerror", lambda e: noise.append(str(e)))
            page.on("request", lambda r: noise.append("request " + r.url[:80]) if not r.url.startswith(("file:", "data:", "blob:")) else None)
            for r in ROUTES:
                page.goto(PAGE + "#/" + r)
                page.wait_for_timeout(80)
                tag = f"{r or 'home'} {w}px {scheme}"
                wide = page.evaluate("document.documentElement.scrollWidth - document.documentElement.clientWidth")
                low = page.evaluate(CONTRAST)
                ok(wide <= 0, f"{tag}: no sideways scroll ({wide})")
                ok(not low, f"{tag}: text contrast {low[:4] or ''}")
                if SHOTS:
                    page.screenshot(path=SHOTS / f"{r or 'home'}-{w}-{scheme}.png", full_page=True)
            ok(not noise, f"{w}px {scheme}: no console errors or outside requests {noise[:3] or ''}")
            ctx.close()

    ctx = browser.new_context(viewport={"width": 1280, "height": 800}, accept_downloads=True, reduced_motion="reduce")
    page = ctx.new_page()
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    shown = lambda: page.locator(".page:not([hidden])").get_attribute("data-page")
    y = lambda: page.evaluate("scrollY")

    # Every internal link goes to a real page.
    page.goto(PAGE)
    for href in sorted(set(page.eval_on_selector_all("a[href^='#/']", "a => a.map(x => x.getAttribute('href'))"))):
        page.evaluate("h => { location.hash = h }", href)
        page.wait_for_timeout(40)
        ok(shown() != "missing", f"link {href} -> {shown()}")
    page.evaluate("location.hash = '#/nope'"); page.wait_for_timeout(40)
    ok(shown() == "missing", "unknown address shows the not-found page")

    # Back returns to the page and the scroll position; title follows.
    page.goto("about:blank"); page.goto(PAGE)
    page.locator("#home-top").scroll_into_view_if_needed(); page.wait_for_timeout(80); before = y()
    page.click("text=Full leaderboard"); page.wait_for_timeout(80)
    ok(shown() == "leaderboard" and y() == 0 and "Leaderboard" in page.title(), "leaderboard link opens at the top")
    page.go_back(); page.wait_for_timeout(120)
    ok(shown() == "home" and abs(y() - before) < 3, f"back restores home at {before} (got {y()})")

    # Ranking example.
    rp = lambda: page.evaluate("[...document.querySelector('#rp').childNodes].slice(0, 2).map(n => n.textContent).join('')")
    ok(rp() == "+26RP" and "GOLD II" in page.inner_text("#move").upper(), "example starts as a rank-up, +26")
    page.locator("#tier").focus(); page.keyboard.press("End")
    ok("ELITE" in page.inner_text("#tier-now").upper() and page.locator("[name=underdog]").is_disabled(), "slider reaches Elite; no underdog win from the top")
    for i, name in ((0, "Rookie"), (13, "Elite"), (6, "Silver I")):
        box = page.locator("#steps").bounding_box()
        page.mouse.click(box["x"] + box["width"] * (i + .5) / 14, box["y"] + box["height"] - 8)
        ok(page.locator("#tier").input_value() == str(i), f"tapping step {i + 1} selects {name}")
    page.locator("#calc label:has-text('Loss')").click(); page.uncheck("[name=best]")
    for k in ("points", "rebounds", "assists", "blocks", "steals"):
        page.fill(f"#s-{k}", "0")
    ok(rp() == "−25RP", f"worst loss is -25 ({rp()})")
    page.check("[name=placement]"); ok(rp() == "−50RP", "placement doubles it")

    # Phone.
    ok(page.inner_text(".rv-rp") == "+25 RP" and "GOLD II" in page.inner_text(".rv-tier").upper(), "reduced motion shows the final result at once")
    page.click("#ph-continue"); ok(not page.is_visible("#reveal") and page.is_visible(".ph-stand"), "Continue shows the Home screen")
    page.click("#replay"); ok(page.is_visible("#reveal"), "the reveal replays")
    for scheme in ("light", "dark"):
        moving = browser.new_context(viewport={"width": 1280, "height": 800}, color_scheme=scheme, device_scale_factor=2)
        m = moving.new_page(); m.goto(PAGE)
        ok(m.text_content(".rv-rp") == "+0 RP", f"{scheme}: the count waits until the phone is on screen")
        phone = m.locator("#phone"); phone.scroll_into_view_if_needed(); m.wait_for_timeout(1300)
        mid = int(m.inner_text(".rv-rp").split()[0]); ok(0 < mid < 25, f"{scheme}: counting up ({mid})")
        if SHOTS: phone.screenshot(path=SHOTS / f"phone-counting-{scheme}.png")
        m.wait_for_function("document.querySelector('.settled')"); m.wait_for_timeout(700)
        ok(m.inner_text(".rv-rp") == "+25 RP", f"{scheme}: lands on +25")
        if SHOTS: phone.screenshot(path=SHOTS / f"phone-rankup-{scheme}.png")
        m.click("#ph-continue")
        if SHOTS: phone.screenshot(path=SHOTS / f"phone-home-{scheme}.png")
        moving.close()

    # Schedule.
    page.goto(PAGE + "#/schedule")
    total = page.locator("#nights .night").count()
    page.click("#venue-filter >> text=Sample Gym C")
    ok(0 < page.locator("#nights .night").count() < total, "gym filter narrows the list")
    page.click("#venue-filter >> text=All gyms")
    ok(page.locator("#nights .cancelled .night-actions *").count() == 0, "a cancelled night has no calendar or map action")
    with page.expect_download() as d:
        page.locator("#nights [data-ics]").first.click()
    raw = Path(d.value.path()).read_bytes()
    ics = raw.decode()
    ok(ics.startswith("BEGIN:VCALENDAR\r\n") and ics.endswith("END:VCALENDAR\r\n") and max(map(len, raw.split(b"\r\n"))) <= 75, f"calendar file {d.value.suggested_filename}")
    ok("LOCATION:Sample Gym A\\, 100 Placeholder St" in ics.replace("\r\n ", ""), "calendar file has the place")

    # Leaderboard.
    page.goto(PAGE + "#/leaderboard")
    page.fill("#search", "gold"); ok(page.locator("#board .who").count() >= 1, "search by tier")
    page.fill("#search", "zzz"); ok("No player matches" in page.inner_text("#board"), "empty search explains itself")
    page.fill("#search", "")
    page.locator("#board .who").nth(4).focus(); page.keyboard.press("Enter")
    ok(page.locator("#board .chart").count() == 1, "Enter opens a season line")
    page.locator("#podium button").nth(1).click(); ok(page.locator("#board .who[aria-expanded=true]").count() == 1, "podium opens its player")
    page.select_option("#season", "s1"); ok("Final standings" in page.inner_text("#season-note"), "finished season")

    # Join.
    page.goto(PAGE + "#/membership"); page.click("text=Join as Casual")
    ok(page.locator("[name=side][value=Casual]").is_checked(), "membership choice carries over")
    ok(not page.is_checked("#news"), "news consent starts unchecked")
    page.click("#join-form button[type=submit]")
    ok(page.locator(".err:not(:empty)").count() == 4 and page.evaluate("document.activeElement.id") == "name", "empty form shows 4 errors and focuses the first")
    page.fill("#name", "<b>Test</b>"); page.fill("#email", "nope"); page.click("#join-form button[type=submit]")
    ok("name@example.com" in page.inner_text("#email-err"), "bad email is caught")
    if SHOTS: page.screenshot(path=SHOTS / "join-errors.png")
    page.fill("#email", "test@example.com"); page.locator("#level input").first.check(); page.check("#adult")
    page.click("#join-form button[type=submit]")
    ok("Prototype: nothing was sent." in page.inner_text("#join-done") and page.locator("#join-done b").count() == 0, "success says nothing was sent; input is escaped")
    ok(page.evaluate("localStorage.length + sessionStorage.length + document.cookie.length") == 0, "nothing stored")
    if SHOTS: page.screenshot(path=SHOTS / "join-done.png")
    page.click("#again"); ok(page.is_visible("#join-form") and page.input_value("#name") == "", "start over clears the form")

    # Keyboard: the first Tab is the skip link, and it doesn't break the route.
    page.goto("about:blank"); page.goto(PAGE + "#/schedule"); page.keyboard.press("Tab"); page.keyboard.press("Enter")
    ok(shown() == "schedule" and page.evaluate("document.activeElement.id") == "main", "skip link")
    ok(not errors, f"no script errors {errors}")

    # ---------- launch.html ----------

    build = lambda *a: subprocess.run([sys.executable, str(SITE / "build.py"), *map(str, a)], capture_output=True, text=True)
    tmp = Path(tempfile.mkdtemp())
    draft = (SITE / "launch.html").read_text(encoding="utf-8")
    refused = build("--release")
    ok(refused.returncode == 1 and "campaignURL" in refused.stderr and "founderBio" in refused.stderr, "release is refused and says what's missing")
    ok((SITE / "launch.html").read_text(encoding="utf-8") == draft, "a refused release leaves launch.html alone")

    ini = (SITE / "src" / "launch.ini").read_text(encoding="utf-8")
    filled = {"campaignURL": "https://campaign.example/totl", "waitlistEndpoint": "https://api.example/waitlist",
              "campaignVideoURL": "https://video.example/totl", "contactEmail": "hello@example.com", "siteURL": "https://site.example/",
              "goal": "$5", "courts": "$1", "insurance": "$1", "kit": "$1", "filming": "$2",
              "founderBio": "Test bio.\n  .\n  Second <b>paragraph</b>.", "goalNotMet": "Test answer.", "taxAnswer": "yes", "privacyNote": "yes"}

    def config(**change):
        text = ini
        for key, value in {**filled, **change}.items():
            text, n = re.subn(rf"(?m)^{key} =.*$", lambda _: f"{key} = {value}", text)
            assert n == 1, key
        path = tmp / "launch.ini"
        path.write_text(text, encoding="utf-8")
        return path

    for key, value in (("campaignURL", ""), ("goal", ""), ("taxAnswer", "no"), ("founderBio", "[BIO HERE]")):
        r = build("--release", "--config", config(**{key: value}), "--out", tmp / "no.html")
        ok(r.returncode == 1 and not (tmp / "no.html").exists(), f"release is refused with {key} = {value or 'empty'}")
    r = build("--config", config(campaignURL="javascript:alert(1)"), "--out", tmp / "no.html")
    ok(r.returncode != 0, "a campaign address that isn't https is refused")
    r = build("--release", "--config", config(), "--out", tmp / "release.html")
    ok(r.returncode == 0, f"release builds once everything is filled in {r.stderr}")
    release = (tmp / "release.html").read_text(encoding="utf-8")
    ok('class="todo"' not in release and "Pre-launch draft" not in release and "noindex" not in release and "Second &lt;b&gt;" in release, "release has no placeholders or draft bar, and settings are escaped")
    ok('content="https://site.example/social-preview.png"' in release, "release has a full preview image address")
    names = re.findall(r'"name":"([^"]+)"', (SITE / "src" / "data.js").read_text(encoding="utf-8"))
    ok(len(names) > 20 and not [n for n in {*names, "Sample Gym", "Placeholder St", "[PRICE]"} if n in draft or n in release], "no sample players, gyms or prices in either launch build")

    for kind, uri in (("draft", (SITE / "launch.html").as_uri()), ("release", (tmp / "release.html").as_uri())):
        for scheme in ("light", "dark"):
            for w, h in ((360, 740), (390, 844), (768, 1024), (1024, 768), (1440, 900)):
                ctx = browser.new_context(viewport={"width": w, "height": h}, color_scheme=scheme, reduced_motion="reduce")
                page = ctx.new_page(); noise = []
                page.on("console", lambda m: noise.append(m.text) if m.type in ("error", "warning") else None)
                page.on("pageerror", lambda e: noise.append(str(e)))
                page.on("request", lambda r: noise.append("request " + r.url[:80]) if not r.url.startswith(("file:", "data:")) else None)
                for route in ("", "join"):
                    page.goto(uri + "#/" + route); page.wait_for_timeout(80)
                    page.evaluate("document.querySelectorAll('details').forEach(d => d.open = true)")
                    tag = f"launch {kind} {route or 'home'} {w}px {scheme}"
                    wide = page.evaluate("document.documentElement.scrollWidth - document.documentElement.clientWidth")
                    over = page.evaluate("Math.max(0, document.querySelector('.bar nav').getBoundingClientRect().right - innerWidth)")
                    low = page.evaluate(CONTRAST)
                    ok(wide <= 0 and over == 0 and not low, f"{tag}: fits, contrast {wide} {over} {low[:3] or ''}")
                    if SHOTS:
                        page.evaluate("document.querySelectorAll('details').forEach(d => d.open = false)")
                        page.screenshot(path=SHOTS / f"launch-{kind}-{route or 'home'}-{w}-{scheme}.png", full_page=True)
                ok(not noise, f"launch {kind} {w}px {scheme}: no console errors or outside requests {noise[:3] or ''}")
                ctx.close()

        ctx = browser.new_context(viewport={"width": 1280, "height": 800}, reduced_motion="reduce")
        page = ctx.new_page(); page.goto(uri)
        for href in sorted(set(page.eval_on_selector_all("a[href^='#/']", "a => a.map(x => x.getAttribute('href'))")) | {"#/schedule", "#/leaderboard"}):
            page.evaluate("h => { location.hash = h }", href); page.wait_for_timeout(40)
            ok(shown() != "missing", f"launch {kind}: link {href} -> {shown()}")
        page.goto("about:blank"); page.goto(uri + "#/schedule"); page.wait_for_timeout(80)
        ok(0 <= page.locator(".opens").bounding_box()["y"] < 800, f"launch {kind}: old schedule link lands on the honest line")
        back = page.locator("a:has-text('Back the campaign')")
        page.goto(uri + "#/")
        mains = page.eval_on_selector_all(".top .nav-back, .top .nav-join, .key .btn-main, .closing .btn-main", "e => e.map(x => x.textContent.replace(/\\s+/g, ' '))")
        if kind == "draft":
            ok(back.count() == 0 and page.locator(".btn-off").count() == 2 and not page.locator("a:has-text('opens soon')").count(), "draft: 'Campaign opens soon' is not a link")
            ok(len(mains) == 3 and all("waitlist" in m for m in mains), f"draft: the waitlist leads in header, hero and closing {mains}")
            page.goto(uri + "#/join"); page.wait_for_timeout(50)
            ok("isn’t open yet" in page.inner_text("#join-form") and page.locator("#name").is_disabled() and page.locator("#join-form [type=submit]").is_disabled(), "draft: the form says it isn't open and is switched off")
            page.evaluate("document.querySelector('#join-form').dispatchEvent(new Event('submit', {cancelable: true, bubbles: true}))")
            ok(not page.is_visible("#join-done"), "draft: a forced submit does nothing")
        else:
            ok(len(mains) == 3 and all("Back the campaign" in m for m in mains) and back.count() == 3, f"release: the campaign leads in header, hero and closing {mains}")
            ok(all(back.nth(i).get_attribute("target") == "_blank" and "noopener" in back.nth(i).get_attribute("rel") for i in range(3)), "release: campaign links open a new tab with noopener")
            sent, answer = [], {"status": 500}
            page.route("https://api.example/**", lambda route: (sent.append(route.request.post_data_json) if route.request.method == "POST" else None, route.fulfill(status=answer["status"] if route.request.method == "POST" else 204, headers={"Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "*"}))[-1])
            page.goto(uri + "#/join"); page.wait_for_timeout(50)
            page.click("#join-form [type=submit]"); ok(not sent and page.locator(".err:not(:empty)").count() == 5, "release: an empty form isn't sent")
            page.fill("#name", "Test"); page.fill("#email", "test@example.com"); page.locator("[name=side]").first.check(force=True)
            page.locator("#level input").first.check(); page.check("#adult"); page.click("#join-form [type=submit]"); page.wait_for_timeout(200)
            ok("not on the waitlist" in page.inner_text("#send-err") and page.input_value("#name") == "Test", "release: a failed send says so and keeps the answers")
            answer["status"] = 201; page.click("#join-form [type=submit]"); page.wait_for_timeout(200)
            ok("You’re on the waitlist".upper() in page.inner_text("#join-done").upper() and sent[-1]["email"] == "test@example.com" and sent[-1]["news"] is False, "release: success only after the endpoint accepts")
        ok(page.evaluate("localStorage.length + sessionStorage.length + document.cookie.length") == 0, f"launch {kind}: nothing stored")
        ctx.close()
    browser.close()

print(f"\n{len(problems)} problems")
sys.exit(bool(problems))
