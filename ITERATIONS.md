# TOTL Iteration Log

One entry per working session or meaningful change, newest first. Covers **both tracks**: the app (code) and the business (plan, funding, research). Every Claude session should append an entry before it ends.

Entry format:

```
## Iteration N: YYYY-MM-DD: short title
Track: App | Business | Funding | Both
Changed: what was actually done (files, docs, decisions)
Decided: decisions Gailan made (or "none")
Open: what's left / next step
```

---

## Iteration 27: 2026-12-28: Campaign-ready prototype
Track: Both
Changed:
- **Brand in the app:** `Brand/` (theme, Anton + Barlow Condensed, components), logo, icon, launch screen, every screen in light and dark, a new Home (standing, next night, last game, season record). A test checks text contrast.
- **Live scorekeeper** (`LiveScoring/`): tap a player, then a stat; undo; saved after every event and resumable; box score review; records through `MatchRecorder`. Optional projected RP. Encodes the stream overlay's feed (no networking yet).
- **Result reveal** (`Results/`): staff see everyone's RP after a game; players see their own once on next open ("+28 RP, Silver II"), with replay from Home.
- **Demo league** (`Demo/`, ships in release builds, not built on DebugTools): from the login screen, no account. Climb as a player or run a night as staff, both on one invented league kept in memory and labelled as sample data.
- **Rule fixes** found while porting the rules to the backend: re-saving an old game could create RP for a player who had since hit 0; confirmed players could cancel after the start and dodge a no-show; the waitlist moved up mid-night; closing nights out of order could erase attendance; nights stayed in the wrong season; leaving Competitive kept your spots.
- **Crash fix:** Core Data's `RankChange.newRank` starts with "new", which Swift treats as an ownership rule, so reading it could crash the Rank Timeline. Read `RankChange.rank` instead; a test guards new fields.
- **Backend design** (`supabase/`): schema, server-side rules, row-level security, notification outbox, 1,905 local checks (`supabase/test.sh`). Never run on a real Supabase project; the app isn't connected.
- **Website** (`Website/`): clickable league site with sample data, and a campaign launch version that leaves out invented players and refuses a release build until every placeholder is filled.
- **Wireframes** updated: 16 app screens (player and staff rows) plus the site, in the brand.
- CI: `agent/**` branches build with their own screenshots; generated project comes from main only.
Decided (Gailan): the app follows the phone's light/dark setting; backend designed and tested here only; demo offers both player and staff; launch goal is a website that links to the fundraiser.
Open: campaign link, contact email, goal and budget split, founder bio, what happens if the goal isn't met, tax answer and privacy note; waitlist storage; backend choices in `supabase/APP_INTEGRATION.md`; attorney waiver text; Apple Developer account.

## Iteration 26: 2026-12-23: Robustness pass: accounts, reminders, TestFlight readiness
Track: App
Changed:
- Accounts (model v6, `AccountService`, all unit-tested): sign-up requires the player waiver (draft text in `Waiver.swift`, versioned; existing members accept at next launch) and an 18+ confirmation; passwords now PBKDF2 (old hashes still work and are upgraded at login) and need 8+ characters with a letter and a number; 5 wrong passwords lock the account for 15 minutes; "Forgot password?" uses a one-time 6-digit code staff issue (staff can no longer set someone's password); Change Password and Delete Account in Edit Profile (deletion erases personal details, frees RSVP spots, keeps past games anonymized); profile edits validated for format and duplicates; the "GailanH" admin shortcut is gone, the first account on a new install is the administrator.
- Reminders (MVP step 3): local notifications 24h and 2h before nights you're in, with venue and parking notes; tap opens the night; kept in step on login, RSVP, staff edits and app open; offered after your first RSVP; Profile > Notifications to tune them.
- TestFlight readiness: privacy manifest, `ITSAppUsesNonExemptEncryption = NO`, a recovery screen (back up and start fresh) instead of a crash if saved data can't be opened, merge policy for conflicting saves, stream overlay files kept out of the app bundle. Ranks tab title stays "Ranks".
Decided: Gailan: make the app truly robust, whatever would make it better.
Open: attorney-approved waiver text (bump the version); push alerts need the backend (D5); Apple Developer account for TestFlight.

## Iteration 25: 2026-12-23: Fundraising campaign plan
Track: Funding
Changed:
- Wrote the "TOTL Fundraising Campaign Plan" Claude Doc (https://claude.ai/artifact/3ATfNMMMSffrALecDYL2mS). Covers:
  - Platform: a $16,000 GoFundMe business fundraiser for Stage 1 (no platform fee; 2.9% + $0.30 per donation). Indiegogo, which is now all-or-nothing only, is for Stage 2 founding memberships. Equity crowdfunding (Reg CF) is for Stage 3.
  - Campaign page: title, 90-second video beats, story order, a budget table from the cost model, optional thank-you levels, updates and FAQ.
  - App prototype checklist: what's built, and what's still needed before a public beta (shared backend D5, 24h/2h reminders, waiver sign-off, TestFlight public link, demo season).
  - A drawn 5-phase marketing timeline with a go-live gate.
  - A pre-launch checklist (LLC/EIN, business bank account, TrueLoyal check, accountant on taxes and perks, waiver review).
Decided: none yet (asked how a public funding request should look and what the app prototype needs).
Open: goal amount ($16k vs about $13k at a city gym); perks or pure donation; backend D5 (blocks the public beta); launch before or after a test game night; who films the video.

## Iteration 24: 2026-11-16: LLC steps, name meaning, logo drafts
Track: Business
Changed:
- Laid out the Texas LLC steps (TrueLoyal check, name search, registered agent, Form 205 $300, EIN, bank, operating agreement, May 15 annual report; federal BOI reporting no longer applies to US LLCs).
- Recorded the name meaning: TOTL = "Toe On The Line", from how basketball practices start with your toe on the line.
- Logo drafts canvas "TOTL Logo Drafts" (https://claude.ai/artifact/Efmi9LYsgoj9aNjDjfDptu): three directions (A Baseline: black/orange condensed wordmark on a line; B Ranked ladder: gold italic wordmark over the six tier colors; C Free-throw line: lowercase green wordmark under a dashed free-throw arc), each as lockup, app icon, jersey with rank tag, website header. A tweak switches the subline between "Competitive Basketball" (now) and "Competitive Basketball Gym" (later).
Decided: wants "TOTL" as the wordmark with "Toe On The Line · Competitive Basketball" as the subheader (Gym added once there's a building).
Later the same night: added an "A · Colorways" board (core, one-color, tier-color lines). Decided: the official logo is A, ink black with the orange line; the other colorways are for merch and rank graphics.
Then: started the "TOTL Brand" design system (https://claude.ai/artifact/XeYA2GRC7a4CqF9Y4P2Kgk) as the home for every brand decision: name meaning, three-line lockup, Gym rule, official logo + colorways, color tokens incl. tier colors, Anton + Barlow Condensed (OFL), voice, decision log. Six outlined SVG logo files (primary, on-dark, on-light, one-color black, mark, app icon) uploaded there and saved to Project Comp-B/Brand/.
Then: built the "TOTL Brand Hub" page (https://claude.ai/artifact/6AJbLDm43hQJWVKbaha5Wq) as the interactive brand dashboard: court header, left nav, the why, logo levels with a Gym preview switch, usage rules, colorways, copyable color swatches, a rank-tier picker (logo line + jersey tag stripes), a type tester, voice, decision log.
Open: keep the hub and the design system in step on every brand change; jersey tier tags; designer pass on the wordmark; name test and clearance before filing the LLC.

## Iteration 23: 2026-11-16: Stream overlay for Twitch and YouTube
Track: Both (App + Business/marketing)
Changed:
- New `Streaming/overlay.html`: a 1920x1080 OBS Browser-source overlay with a transparent background. Score bug (teams, average tier, score, court, game, target) that expands into a box score (PTS/REB/AST/BLK/STL, tier badge, **RP pace** with projected MVP/SVP). Pop-ups for 3PT/BLK/STL, finals and rank-ups. The box score opens by hotkey (B, 1, 2), on an auto-cycle timer, or automatically at the final, because stream viewers can't click. Outside OBS it shows a fake court and a control panel for previewing.
- Data comes through a feed. Only a demo feed exists (made-up 3-on-3 game to 21, with an RP estimate for the demo only). The live feed's data format is documented in `Streaming/README.md`, along with OBS setup, hotkeys and URL options.
- ROADMAP: new MVP track M7 (live streaming) and decision D12.
Decided: Gailan: stream games on Twitch and YouTube even in the early games, with an overlay that tracks the score and expands to show box scores.
Open: live in-game stat entry in the app; backend feed (needs D5); one stream per court or one switched stream; confirm simulcast rules; camera/OBS kit and venue internet; later a Twitch extension for viewer-clickable box scores.

## Iteration 23: 2026-11-16: Decision: no staff MVP/SVP override
Track: App
Changed: ROADMAP D13 added; the "staff override" item closed without building it.
Decided: Gailan: staff can't change the MVP/SVP. The app picks them from the game data the statistician enters. (Already how it works: editing a game's stats re-scores it and re-picks MVP/SVP.)
Open: none.

## Iteration 22: 2026-11-16: No-show penalty and late check-ins
Track: App
Changed:
- No-show penalty (Gailan): every 3rd no-show in a season (3rd, 6th, ...) means sitting out the next game night. They can't RSVP or walk in, and if they're already on it their spot goes to the waitlist. Counts reset each season. Settings in `LeagueSettings` (`noShowPenaltyThreshold`, `noShowPenaltyNights`); rule in `NoShowPolicy` (pure, tested).
- Late is not a no-show: an RSVP'd player checked in after the start shows a Late badge on the roster and counts as late in the night's attendance. Late never counts toward the penalty.
- Players see "Sitting out" on that night; the roster shows each player's no-shows this season.
Decided: Gailan: penalize after 3 no-shows (per season) with a one-night RSVP pause; mark late arrivals, no penalty.
Open: "a day" read as the next game night; switch to a 24-hour pause if that's what Gailan meant.

## Iteration 21: 2026-11-16: Waiver draft and TestFlight plan
Track: Business + App
Changed:
- Drafted "TOTL Player Waiver (Draft)" as a Claude Doc (https://claude.ai/artifact/UK47xiME4Qddsfw7s8wEuN): Texas-oriented release with conspicuous negligence language, assumption of risk, rules, medical, photo/video/stats consent, electronic acceptance; how the app should collect it (unchecked box, 18+ check, version + timestamp stored, re-accept on new version); questions for the attorney. Not legal advice; needs a Texas attorney.
- TestFlight steps: developer account (individual vs. LLC + D-U-N-S), Free Apps agreement, app record (bundle ID is com.totl.ProjectCompB; rename before first upload if wanted), ITSAppUsesNonExemptEncryption = NO, internal testers first, external testers need Beta App Review and a real test login; builds expire after 90 days.
Decided: none.
Open: individual vs. organization developer account; bundle ID rename; attorney review of the waiver.

## Iteration 20: 2026-11-16: TOTL Dream Desk (3D overview)
Track: Business
Changed:
- Published the "TOTL Dream Desk" artifact (https://claude.ai/artifact/LTpyPwNoCkmmrTiisAMGRX): a top-down 3D desk with a model of the 6-court gym. Every room, staff role and key object opens a panel with how it works, startup cost and what's still open. Desk items: the app (phone), costs (receipt), open questions (legal pad), MVP venues (map), the 3-stage roadmap (index cards) and the ranked ladder (ball).
- Same day, v2: Gailan didn't like the desk look and chose an isometric cutaway instead. Rebuilt as a full-screen isometric model with a stage switch (1 rented gym, 2 own 2-court gym, 3 the 6-court dream), walls nearest the camera drop away, and a stage card with cost and open-question count. Desk props removed; their content moved to stage overviews and the open-questions view.
- First rough 6-court cost estimate, scaled up from the 2-court model: about $1.6M–3.6M cash to open on ~50,000 sq ft.
Decided: none.
Open: replace the scaled estimates with real quotes when the gym stage gets closer; business plan doc still says 100 RP per level (app uses 50).

## Iteration 19: 2026-11-12: Rank timeline front and center on the Ranks tab
Track: App
Changed:
- Ranks tab now has a Leaderboard | My Rank switch (ranked members only; Casual members see just the leaderboard). My Rank is the rank timeline with season stats and past seasons.
- Tapping your standing card, or the new "See My Journey" button under it, switches to My Rank. The corner toolbar icon is gone.
Decided: Gailan: make the rank timeline clearly marked (switch + tappable standing card).
Open: a mini timeline on Home, with the visual design pass.

## Iteration 18: 2026-11-12: Long-lived test game nights
Track: App
Changed:
- DebugTools: "Add Test Game Nights" button (next to Load Sample League) and `-addTestGameNights` launch argument. Adds 8 nights in January 2030 at 2 test venues, from empty to full with a waitlist, so the schedule always looks populated. Idempotent; RSVPs reuse existing Competitive members, no accounts created. Test in SampleLeagueTests.
- Mac sync: iCloud had offloaded some repo files (including git objects), which broke git there; downloaded them back and Gailan set the folder to Keep Downloaded.
Decided: Gailan asked for dummy game nights years ahead for troubleshooting.
Open: none new.

## Iteration 17: 2026-11-06: Tab bar navigation
Track: App
Changed:
- The signed-in app is now a tab bar (Gailan approved the wireframe proposal): Home (welcome, standing, upcoming nights, coaching), Nights (all upcoming game nights), Ranks (leaderboard, with My Timeline in the toolbar), Profile (overview, rank timeline, season history, coaching, edit profile, log out with confirmation), and Staff for staff accounts only (Record Game, Game Nights, Venues, Seasons, accounts, pending approvals with a badge on the tab).
- Each tab has its own navigation stack; all routes are registered once in `AppDestinations` (DashboardView.swift). Screens themselves are unchanged.
- UI tests navigate by tab.
Decided: Gailan: switch to the tab bar.
Open: Gailan's message about what else he liked was cut off.

## Iteration 16: 2026-11-06: Wireframes for the app and website
Track: Both
Changed:
- First wireframes, on a claude.ai design canvas ("TOTL Wireframes", private to Gailan): 6 iPhone screens (Dashboard, Leaderboard, Game Night + RSVP, Rank Timeline + Season Stats, Staff Roster, Staff Record Game) and 4 website pages (Home, Schedule, Leaderboard, Join/Waitlist).
- Proposes a bottom tab bar (Home, Nights, Ranks, Profile) in place of the dashboard's button list, and a website that can launch as Home + Join (waitlist) before the backend exists.
Decided: none yet.
Open: Gailan to review. Then a visual style (colors, logo, type) for mockups; pricing placeholders; website build waits on D5 except Home + waitlist.

## Iteration 15: 2026-10-25: RSVPs and check-in, closing nights, season history
Track: App
Changed:
- MVP step 2. Data model v4 adds `RSVP`. Players RSVP from a night's screen, or join the waitlist when it's full; cancelling moves the first waitlisted player in, and so does a capacity increase. Dashboard rows show spots left and "You're in" / "Waitlist #N". RSVPs close 2 hours before the start; only Competitive members can RSVP (`LeagueSettings.rsvpRequiresCompetitive`).
- Staff Roster per night: check-in, walk-ins while there's room, waitlist, games played tonight, pick the next game, Suggest Teams (`TeamBalancer`, closest RP totals), move players between teams, Record This Game (opens Record Game filled in and linked to the night).
- Closing a night: once it has started, staff close it; RSVPs that never checked in become no-shows and the turnout (attended, walk-ins, no-shows, games) is saved and shown on the Game Nights list. Reopen to fix mistakes. The roster shows each player's past no-shows.
- Season history (data model v5, `SeasonResult`): starting a new season first saves every ranked player's final RP, rank and finishing position. Rank Timeline now shows only the current season, with that season's record, awards, per-game averages and totals; Season History lists every season and opens its timeline. Player Overview shows current-season stats. Leaderboard links to past seasons' final standings.
- Leaderboard collapse bar fixed (onGeometryChange); CI green on it.
- Sample league: the first night has a capacity of 12, so it's full with mia_f and rookie_ray waitlisted; luis_g and rookie_jen haven't RSVP'd.
Decided: Gailan: a completed-night step; season history with per-season stats and averages; the timeline shows the current season only, past seasons stay viewable.
Open: step 3 (reminders) and step 4 (waiver, password reset, validation). Repo visibility (public). Backend (D5).

## Iteration 14: 2026-10-21: MVP build step 1: Venues and Game Nights
Track: App
Changed:
- Underdog bonus now scales with the gap: +5 per metal, capped at +10. Favorites lose the normal amount (Gailan).
- Data model v3 (migrates automatically): `Venue` (name, address, optional lat/long, map link, courts, notes, active) and `GameNight` (venue, start/end, courts in use, capacity, status, notes, season, created by). A `Match` can belong to a game night.
- `GameNightStore` protocol with a Core Data implementation. Screens use plain records (`VenueRecord`, `GameNightRecord`) and never touch Core Data, so a backend (D5) can replace the store. Dates are stored as absolute (UTC) times and shown in San Antonio time. `LeagueSettings.swift` holds time zone, defaults and display windows.
- Staff: Game Nights screen (upcoming and past), create/edit/cancel game nights (times entered in San Antonio time), venues list and editor. Saving reports time/venue/cancel changes for step 3's notifications.
- Players: Upcoming Game Nights on the dashboard (empty state when none), a full list, and a detail screen with Open in Maps, Add to Calendar (system event sheet; no permission needed on iOS 17+) and Share (when and where, for social media and group chats).
- Sample league adds 2 test venues and 6 upcoming nights (1 cancelled). Tests: model rules, formatting, store behaviour; UI tests for staff creating a venue and night and a player opening one.
Decided: push as you go during the MVP build (Gailan).
Open: step 2 (RSVP, waitlist, check-in, balanced teams). Spots left needs RSVPs, so the list shows capacity for now.
Paused 2026-10-21 21:15 (end of day). State at pause:
- Everything committed and pushed (`bf23d21`); the Mac's repo matches GitHub. CI: the app builds and all unit tests and UI tests pass except one: the leaderboard standing card doesn't collapse into the pinned bar in the CI simulator (`testRankJourneyForAClimber`). Not yet confirmed whether that's the test or the app; check on the Mac first.
- Business files in `~/Documents/Project Comp-B` are not in git. Backed up as text in the claude.ai Project (`backup/`) and as original files in the chat.
- The GitHub repo is **public**; planning docs in it are visible to anyone. Gailan to decide whether to make it private.
- Next: step 2 of `APP_MVP_BRIEF.md` (RSVP, waitlist, check-in, balanced teams), after a look at the collapse bar.

## Iteration 13: 2026-10-21: Underdog wins
Track: App
Changed:
- Underdog bonus: if every winner is in a lower metal (Rookie, Bronze, Silver, Gold, Diamond, Elite) than every loser, each winner gets +5 per metal of gap, capped at +10 (`underdogBonusPerMetal`, `underdogBonusCap`). Favorites lose only the normal amount. The results popup says "Underdog win!".
- Sample league gained G41 (Oct 18): three Silvers beat rico_s, jaylen_w and dev_o.
Decided: underdog bonus only with a full metal gap between the teams (Gailan): 3 Silvers vs 3 Golds qualifies; 2 Silvers + 1 Gold vs 3 Golds doesn't.
Decided (follow-up): favorites don't lose extra (losing is already tough); a 2+ metal gap pays +10, never more.
Open: none.

## Iteration 12: 2026-10-21: MVP scope: proof-of-concept league on rented courts
Track: Both
Changed:
- Added the MVP section to `ROADMAP.md` (app, courts, website, social, legal/ops, fundraising prep, cost, order of work) and updated `CLAUDE.md` next steps.
- Researched San Antonio venues: City of SA community-center gyms (Ramirez $30/hr; Garza, Hamilton, Woodlawn Lake $50–90/hr), Alamo City All-Stars Sportsplex (Universal City, $90–100 per full court/hr, multiple courts), Factory of Champions (call), Order On The Court ($36/hr, 1 basketball court). Northside ISD is out (youth non-profits only).
Decided: MVP first. Start by renting courts for a proof of concept. The app is the main selling point, with fundraising and marketing alongside. Coaching, merch and the full 6-court facility are the end goal. Game times and places go on social media and in the app (D10).
Also: wrote `APP_MVP_BRIEF.md` (standalone brief for the app session) with a new notifications section for game locations and times; ROADMAP M1 now points to it.
Open: Gailan exploring Supabase before choosing the backend (D5); set success gates (D11); call venues; TrueLoyal agreement check; name clearance and LLC.

## Iteration 11: 2026-10-21: Anti-inflation rebalance, Your Standing card
Track: App
Changed:
- Fixed the crash when opening the Leaderboard after the Rank Timeline: rebuilt the journey chart from plain Swift Charts (unique ids, axis labels instead of RuleMark annotations). Confirmed by Gailan on the simulator.
- Sample league: 40 games, about 15 per player.
- Rebalanced scoring (simulated): old rules drifted +5.6 RP per player-game (about +83 a season) because winners always gained while losers barely lost, and below-average stats cost half what above-average stats earned. New rules: result-led, with win +10, loss -15, SVP -7 (a great game can still reach +5), MVP +5, winner minimum +3, stat score at half weight, stats ±2 per unit both ways. Drift is now about +0.3 per game. On the sample season, league-wide inflation fell from +1,416 to +367 RP (about 220 of that is placements), with 16 demotions instead of 4.
- Leaderboard: every placed player gets a "Your Standing" card (place of total, tier progress bar, RP to next tier, gaps to the players above and below). The top 3 keep the celebration and also show their gaps. Players in placement get a note. When the card scrolls off it collapses into a pinned bar; tapping the bar jumps to your row.
Decided: larger loss penalties, smaller for the SVP (Gailan). Inflation is handled in the scoring itself, with the season soft reset still re-spreading the ladder each season.
Open: tune with pilot data (D8); consider an underdog adjustment (beating a higher-ranked team pays more).

## Iteration 10: 2026-10-21: Startup cost model, staged launch plan
Track: Business
Changed:
- Built `~/Documents/Project Comp-B/TOTL Startup Cost Model.xlsx` (formulas, all inputs on one Assumptions tab with sources). Tabs: Summary, Assumptions, Pilot League, Facility Monthly, Facility Startup, 3-Year Projection, Launch Checklist, Sources.
- Researched San Antonio inputs: court rental ($36/hr Order On The Court; $50–90/hr City of SA Woodlawn Lake gym), CBRE Q1 2026 warehouse rent ($7.84/sf NNN), SA league prices (YMCA $70–100/team; Sportskind $125 free agent / $925 team), flooring and goal costs, insurance medians, Texas LLC ($300), USPTO ($350/class), SBA 7(a) basics.
- Base-case results: business setup ~$4k. Pilot season (1 night, 60 players, $150 fee) loses ~$1.4k; ~69 players breaks even; ~$17k worst-case cash to launch. Own 2-court facility (15,000 sf warehouse): ~$680k cash to open (~$136k owner/crowdfunding + ~$544k loan at 20% equity), ~$48k/month fixed incl. loan.
- Findings: (1) included coaching as 1-on-1 makes Competitive members worth ~$1/month after coaching cost; break-even 2,700 members. As group clinics: ~1,080 members. (2) Even with group clinics, the facility needs ~$310k more than the startup total during the ramp at 40 net members/month. (3) Texas Health Spa Act: annual plans or auto-pay require SOS registration ($100) + $20–50k security.
Decided: open to renting court time or leasing a 2-court space ("whichever is possible"); takes it in steps. Running TOTL alongside the TrueLoyal job; no set cap on personal investment.
Open: confirm D10 staged launch (proposed); D9 coaching format; get real quotes (court rental, insurance, lease NNN, contractor); set pilot success gates; check TrueLoyal employment agreement for outside-business/IP clauses; levers to close the facility gap (youth club rentals, pricing, smaller/shared space).

## Iteration 9: 2026-10-21: Podium celebration, rank journey timeline
Track: App
Changed:
- Leaderboard: players in 1st–3rd get a celebration header (medal, "You're #1!", one-time confetti, skipped with Reduce Motion). Top-3 rows show medals and a gold/silver/bronze outline for everyone. A "You" tag marks the viewer.
- Rank Timeline is now a season journey: RP after every ranked game, plotted by date with tier boundaries, plus a start → now summary and the list of rank changes. Players who never change tier now see their season too (the old chart needed two tier changes).
- Record Game: "Add Player" opens a searchable player list instead of a menu (scales to many members; the menu never opened in UI tests).
- Sample league backdates the season start to the first sample game. New `-loadSampleLeague` launch argument for UI tests.
Decided: top 3 get a celebratory leaderboard (Gailan's idea); podium medals are visible to everyone.
Open: confirm the look on the simulator; tune copy and animation.

## Iteration 8: 2026-10-18 → 10-21: Running it on the Mac, UI tests, test tooling
Track: App
Changed:
- Ran the app on Gailan's Mac (Xcode, iPhone 17 Pro Max simulator). It launched cleanly on the v2 data model. CI now publishes the generated Xcode project to the `generated-xcodeproj` branch, since the Mac has no XcodeGen.
- UI tests (`UITests/LeagueFlowUITests`): record a game end to end, leaderboard rules, season reset, player view, sign-up. Screenshots go to the `ui-screenshots` branch.
- Games CSV import (real staff feature) gained an optional `date` column and records games oldest first. Shared `CSVTable` reader and `AccountValidation` rules (sign-up uses them).
- `DebugTools/` (Debug builds only, removable): demo launch arguments, plus "Load Sample League" on Edit Player Accounts (18 test players and 18 games, built in because simulator file drag-and-drop didn't work). A test-account CSV import was built and then removed: the sample league covers testing, and real members only come from sign-up.
- The games CSV logic moved out of the Record Game screen into `GameCSVImporter`, shared by the file import and the sample league.
Decided: no member/account import at all (removed; Gailan sees no future need); real accounts always come from sign-up with a user-chosen password; nothing builds on DebugTools.
Open: Gailan to try the sample league; UI test for game flow to confirm green.

## Iteration 7: 2026-10-18: Seasons, win/loss scoring, MVP/SVP
Track: App
Changed:
- Committed and pushed the Aug–Sep work as `a105fb1`.
- Core Data model v2 (versioned, migrates automatically): new `Season` and `Match` entities. `Game` gained team, won, award, isPlacement. `Player` gained placementGamesRemaining. `RankChange` gained season and reason. Removed the template `Item` entity.
- `CompetitiveRules.swift` holds every tunable number. `RankSystem` has rebuilt tier averages that rise with rank, plus per-stat caps. `MatchScoring` handles win/loss, MVP/SVP, and placement.
- `MatchRecorder` is the single path for recording, editing, and deleting games. `SeasonManager` creates seasons and runs the soft reset.
- UI: Record Game (two teams plus winner), team-based CSV import, Seasons screen, placement status on dashboard and overview, a season-scoped leaderboard that hides players in placement, and W/L and MVP/SVP in game lists.
- Tests: RankSystemTests rewritten; new MatchScoringTests and MatchRecorderTests.
- CI fixed: it had been failing since August because of a hard-coded Xcode 16 and iPhone 16 simulator. It now builds and passes all tests (`9c11591`).
Decided: D1 all 5 stats. D2 50 RP per level. D3 3-month seasons with soft reset and placement. D4 winners gain, only the SVP can gain on the losing team, MVP/SVP awards. D5/D6 deferred. D7 start with a rented 2-court gym. Focus on the app.
Open: click through on the Simulator; tune the starting numbers with real games (D8); consider a staff MVP/SVP override and season history views.

## Iteration 6: 2026-10-18: Unified project plan + iteration log
Track: Both
Changed:
- Re-surveyed both source folders (`TOTL-BasketBall-League` repo, `Project Comp-B` business docs). Found the local repo far ahead of GitHub: ~1 month of uncommitted work (see Iteration 5) and stale README/ROADMAP/CLAUDE.md.
- Rewrote `CLAUDE.md` with the new project goal: build the business plan, the prototype app, and the fundraising plan **in parallel**. Business planning is no longer deferred.
- Rewrote `ROADMAP.md` as the unified project plan (App, Business, and Funding tracks, phased, with open decisions).
- Created this log. Mirrored a short version into Claude project memory.
- README rank list updated from 10 tiers to the current 14.
Decided: Project scope = business plan + prototype app + crowdfunding raise, developed together.
Open: commit the uncommitted work; settle the RP open decisions (D1–D4 in ROADMAP.md); start the startup-cost model.

## Iteration 5: 2026-08-11 → 2026-09-13: Staff roles, CSV import, tests (local, UNCOMMITTED)
Track: App
Changed (reconstructed from file timestamps and diff; not yet committed to git):
- Ranked ladder expanded from 10 to 14 tiers (Diamond III–I and Elite) to match the business plan. Elite is the uncapped top tier.
- `RankSystem.rpGain` became the single scoring function for manual entry, CSV import, and game edits. `Game.rpDelta` stores each game's RP effect.
- Ranked play limited to Competitive members (`AppConstants.isRanked`).
- Employee self-registration now requests `employee_pending` and needs approval by existing staff. The hardcoded employee secret key is gone. Added the `administrator` role, and the owner username auto-registers as admin.
- New: `EditGameView` (edit/delete games), CSV batch game upload in `AddGameView`, `GameStatBounds` (stat sanity limits), `SessionStore`, `PasswordField`, `CardStyle`, AppBackground color, app icon.
- Unit test target with `RankSystemTests`, `PasswordHasherTests`, `AppConstantsTests`. CI switched from `xcodebuild build` to `xcodebuild test`.
- Business plan rewritten as `TOTL Business Plan.docx` (2026-08-21) from the original "Project Comp-B" draft.

## Iteration 4: 2026-08-06: Hashing, rank consolidation, XcodeGen + CI (pushed)
Track: App
Changed: commits `cd49512` (passwords salted/hashed via CryptoKit, rank logic consolidated into `RankSystem.swift`, >550 RP "Unranked" bug fixed, vision docs) and `1e70268` (`project.yml` XcodeGen spec, GitHub Actions CI). Both are now on `origin/main`.

## Iteration 3: date unclear (claude.ai chat, against the pre-August code): Bug audit
Track: App
Changed: 7-bug audit produced a `RankUtils.swift` approach and fixes to rank boundaries, timeline chart, RP caps, leaderboard filtering, Unranked comparisons, coaching swipe-to-delete. Most of these were later addressed differently in the repo (`RankSystem.swift`, `isRanked`). **The per-stat vs. total RP cap fix was NOT carried over** (both are still 50).

## Iteration 2: 2026-06-07: Code uploaded to GitHub
Track: App
Changed: initial SwiftUI + Core Data app uploaded (Player/Game/CoachingSession/RankChange, login, dashboard, leaderboard, coaching, rank timeline).

## Iteration 1: 2025-04-19: "Project Comp-B" first draft
Track: Business
Changed: original business concept PDF covering facility layout, staff roles, Casual/Competitive memberships and pricing, two-pronged marketing, and the ranked competitive system.
