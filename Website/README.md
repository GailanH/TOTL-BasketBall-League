# TOTL website

Two pages from the same sources:

- `index.html`: the clickable prototype, with a schedule and leaderboard full of sample data.
- `launch.html`: the front door for the fundraising campaign. It has no sample league, and shows a "Pre-launch draft" bar until it's released.

## Launching

1. Fill in `src/launch.ini`: campaign address, waitlist endpoint, contact email, amounts, founder bio, and the answers still to be decided.
2. Run `python3 Website/build.py --release`. It lists anything missing and changes nothing until the list is empty.
3. Host `launch.html` and `social-preview.png` together.

With no `campaignURL`, the waitlist leads and "Campaign opens soon" isn't a link. With it, "Back the campaign" leads everywhere. With no `waitlistEndpoint`, the form is switched off and says so. With one, it posts JSON: `name`, `email`, `side`, `level`, `adult`, `news`, `source`, and shows success only after a 2xx reply. The database's `join_waitlist` function takes only email, name and source today, so something has to sit between them, or the function has to grow. The `news` answer needs storing before anyone is sent news.

## Prototype

`index.html` is the whole site in one file: open it from disk, or host it anywhere static. It makes no outside requests. Pages are hash routes: `#/`, `#/schedule`, `#/leaderboard`, `#/join`, plus links to home sections such as `#/faq`.

Don't edit `index.html` or `launch.html`. Edit `src/`, then rebuild both:

```
python3 Website/build.py
```

| File | What it holds |
|---|---|
| `src/launch.ini` | Settings and words for `launch.html` |
| `src/data.js` | Prototype only: all sample data in one object, and how the backend replaces it |
| `src/rules.js` | The scoring rules, copied from the Swift files |
| `src/app.js`, `src/styles.css`, `src/template.html` | Behavior, look, words. `<!--@prototype-->` and `<!--@launch-->` mark parts for one build only |
| `src/league.js`, `src/boot-*.js` | Prototype's schedule and leaderboard; what each page starts |
| `src/launch-sections.html` | Launch only: the money, what happens next, who's behind it |
| `tools/make_social_image.py` | Draws `social-preview.png` |
| `src/logos/` | Brand SVGs with metadata removed |
| `tools/simulate-season.mjs` | Made the sample standings by playing games with the real rules |

Tests:

```
node --test Website/tests/rules.test.mjs      # same cases as MatchScoringTests.swift, and checks the numbers against the Swift files
python3 Website/tests/site_check.py           # clicks through both pages in Chromium, and checks what blocks a release (needs Playwright)
```

If `CompetitiveRules.swift` or `RankSystem.swift` changes, the first test fails until `src/rules.js` matches.

The prototype goes away, or gets the real backend feeds, when season 1 has dates.
