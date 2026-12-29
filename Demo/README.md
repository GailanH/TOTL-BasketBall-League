# Demo mode

"Explore the demo league" on the login screen: a sample league anyone can try without an account. It ships in Release builds (unlike `DebugTools/`, which it doesn't use).

- `DemoMode.swift`: on/off switch, the demo session, and the small helpers the rest of the app calls.
- `DemoLeague.swift`: builds the league in its own in-memory database. Games go through `MatchRecorder` and seasons through `SeasonManager`, so every RP number, award and rank change is computed by the real rules. The same seed always gives the same league.
- `DemoLeagueData.swift`: the invented players, venues and schedule.
- `DemoRootView.swift`: chooser, loading, and the "DEMO LEAGUE · SAMPLE DATA" bar.
- `DemoWindow.swift`: shows the app's normal screens in a window below that bar, so sheets can't cover it.
- Results the demo player hasn't seen are tracked apart from real players' (`DemoMode.revealTracker`), so the reveal works and leaves nothing behind.
- `DemoGuide.swift`: the "Try this" card on Home.

If `CompetitiveRules` changes, the league changes with it. If `DemoLeagueTests` then says the demo player isn't close to a rank-up, try another `DemoLeagueData.seed`.

To remove it: delete this folder and `Tests/DemoLeagueTests.swift`, the demo tests in `UITests/LeagueFlowUITests.swift`, and every line marked `// Demo mode hook`.
