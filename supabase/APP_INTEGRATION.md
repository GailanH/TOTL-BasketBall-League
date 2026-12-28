# Connecting the app (plan, nothing built)

How the SwiftUI app would move from Core Data on each phone to the backend in this folder. No Swift file has been changed.

## The short version

Views already go through `GameNightStore` for venues, nights and RSVPs, so a `SupabaseGameNightStore` can take over there. Accounts, recorded games, seasons and the leaderboard still use Core Data directly. They need the same kind of protocol first, and that is the larger half of the work.

## `GameNightStore` and the server

| App call | Server |
|---|---|
| `venues`, `upcomingGameNights`, `allGameNights`, `gameNight` | Read `venues` and `game_nights` (counts included) |
| `saveVenue`, `saveGameNight`, `cancelGameNight` | `save_venue`, `save_game_night`, `cancel_night` |
| `rsvp`, `cancelRSVP`, `myRSVP`, `noShowStatus` | `rsvp`, `cancel_rsvp`, `my_rsvp`, `no_show_status` |
| `roster`, `walkInCandidates` | `night_roster`, `walk_in_candidates` (staff) |
| `setCheckedIn`, `addWalkIn`, `closeGameNight`, `reopenGameNight` | `check_in`, `add_walk_in`, `close_night`, `reopen_night` |
| `gamesPlayed` | Count `games` by `matches.game_night_id` |
| `MatchRecorder.record` / `updateStats` / `delete` | `record_match` / `update_game_stats` / `delete_game` |
| `SeasonManager.startNewSeason` | `start_new_season(number of the season being ended)` |
| `AccountService.register`, `login`, passwords | Supabase Auth |
| `acceptWaiver`, `updateProfile`, `deleteAccount` | `accept_waiver`, `update_my_profile`, `delete_my_account` |
| Leaderboard | `profiles`, or the `public_leaderboard` view |

`TeamBalancer` stays in the app. It only suggests teams.

## What has to change

1. **The store becomes `async`.** Every protocol method becomes `async throws`, and views need loading and error states. Do this first, with Core Data still behind it, so it can be tested on its own.
2. **Ids instead of usernames.** The server identifies players by UUID. Put `profileID` in `RSVPRecord` and `MemberSummary`.
3. **The server's clock decides.** The `now:` parameters go away.
4. **Errors.** A refusal arrives with a message that can be shown as is, plus a code in `hint` (`night_full`, `closed`, `sitting_out`, …) that maps to `RSVPPolicy.Refusal`. New ones: `waiver_needed`, `waiver_outdated`, `season_changed`.
5. **Sign in by email.** Supabase signs people in by email, not username. A username lookup would expose emails. Password reset by email replaces staff reset codes. The app's "5 wrong passwords" lockout goes away; Supabase limits attempts per network address instead ([limits](https://supabase.com/docs/guides/auth/rate-limits)).
6. **Sign-up.** Send this as user metadata: `username`, `membership`, `wants_staff_access`, `adult_confirmed`, `waiver_version`. Call `username_available` first, because Supabase may hide the server's own wording when a sign-up fails.
7. **Deleting an account.** Ask for the password and sign in again before calling `delete_my_account`. The database can't check passwords.
8. **The waiver version is in two places.** The text is in the app; the required version is in `league_settings`. Release the app update first, then change the server. The other order blocks RSVPs for everyone on the old app.

## Offline

- **Reading:** keep the last schedule, own RSVPs and leaderboard on the phone and show "as of 6:42 PM". Core Data can become that cache.
- **RSVP and cancel:** need a connection. Never show "You're in" before the server has said so.
- **Recording games:** gym wifi will drop. Save the game on the phone first with a new id, then send it, and retry with **the same id**. The server counts it once. Send waiting games oldest first, because RP depends on order.
- **Live updates:** listen to the private channels `league` and `player:<user id>`. Each message says only what changed; read it again from the server. Also refresh whenever the app opens.

## Moving existing accounts

Passwords can't come along. The app stores PBKDF2 hashes, and Supabase imports only bcrypt and Argon2 ([source](https://supabase.com/docs/guides/platform/migrating-to-supabase/auth0)).

**Recommended: start fresh.** Only test accounts exist, and everyone signs up again before Season 1. If real RP ever has to move, create each login with Supabase's admin tools (including the `username` metadata), set `rank_points` and `placement_games_remaining` in the SQL Editor, and send password-reset emails. Imported players still accept the waiver in the app. Old games recorded without a match have no place in the new database.

## Build order

1. Make `GameNightStore` async, still on Core Data.
2. Add protocols for accounts, games and seasons, and the leaderboard.
3. Create the Supabase project (README steps 1–4). Add the `supabase-swift` package. Connect sign-up, sign-in, waiver and deletion.
4. Nights and RSVPs, then the staff roster. Try it with two phones.
5. Recording games, with the save-first-then-send queue.
6. Leaderboard, history, live updates.
7. Website: `public_schedule`, `public_leaderboard`, `join_waitlist`.
8. Push notifications: register the phone with `register_device_token`, deploy `send-push`.

Not designed yet: profile pictures (needs a storage bucket and rules), live in-game stats for the stream overlay, coaching sessions, and payments.

## Decisions for Gailan

**Before connecting anything**
1. **Supabase, yes or no** (D5).
2. **Free or Pro when real players join?** Suggested: Pro ($25/month) from the first real waiver, for backups.
3. **Sign in by email instead of username?** Suggested: yes.

**League rules the server makes real.** The server currently does what the app does. Each of these can change.

4. **Cancelling late.** A player can cancel after RSVPs close, even mid-game-night, and avoid a no-show. The settings file says cancelling should stay open only "until the start". Suggested: stop it at the start, or count it as a late cancel.
5. **Moving up late.** When someone cancels minutes before the start, the next waitlisted player is confirmed and becomes a no-show if they don't come. Suggested: stop moving people up at the RSVP cutoff and let staff add walk-ins.
6. **Choosing Competitive.** Anyone can pick it at sign-up without paying or being approved. Should staff approve it?
7. **Nights before Season 1.** Season 1 begins with the first recorded game. Nights created earlier belong to no season, so their no-shows and attendance stop counting. Suggested: start Season 1 by hand before posting nights.
8. **Season change.** Nights already scheduled stay in the old season. Move them to the new one?
9. **Losing Competitive.** A player moved to Casual or Deactivated keeps their upcoming spots. Free them?
10. **Who can start a season?** Any staff member today. It resets everyone's rank, so administrators only may be safer.

**Privacy and notifications**

11. **Waiver records after deletion.** The record stays but the name and email are erased, so it no longer shows who signed. Ask the attorney.
12. **Contact details.** Only administrators see members' email and phone. Should staff at the door see them too?
13. **Push defaults.** Changes and results are on, new nights are off until someone opts in, and "you're in" is always sent. OK?
14. **Leaderboard on the public website** shows usernames and RP. Should players be able to opt out?
