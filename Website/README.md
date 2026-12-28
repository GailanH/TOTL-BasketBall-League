# TOTL website prototype

`index.html` is the whole site in one file: open it from disk, or host it anywhere static. It makes no outside requests. Pages are hash routes: `#/`, `#/schedule`, `#/leaderboard`, `#/join`, plus links to home sections such as `#/faq`.

Don't edit `index.html`. Edit `src/`, then rebuild:

```
python3 Website/build.py
```

| File | What it holds |
|---|---|
| `src/data.js` | All sample data in one object, and how the backend replaces it |
| `src/rules.js` | The scoring rules, copied from the Swift files |
| `src/app.js`, `src/styles.css`, `src/template.html` | Behavior, look, words |
| `src/logos/` | Brand SVGs with metadata removed |
| `tools/simulate-season.mjs` | Made the sample standings by playing games with the real rules |

Tests:

```
node --test Website/tests/rules.test.mjs      # same cases as MatchScoringTests.swift, and checks the numbers against the Swift files
python3 Website/tests/site_check.py           # clicks through the site in Chromium (needs Playwright)
```

If `CompetitiveRules.swift` or `RankSystem.swift` changes, the first test fails until `src/rules.js` matches.

Before launch: real venues, dates and prices, the backend feeds, a waitlist that sends, a privacy notice for it, attorney-approved waiver wording, and the campaign link. Then remove the "Prototype" marker.
