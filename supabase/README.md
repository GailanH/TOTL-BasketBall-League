# TOTL backend (draft, not live)

This folder is a ready-to-use design for the shared database behind the TOTL app and website. Nothing here is switched on. There is no account, nothing costs money, and the app doesn't use it yet. Choosing Supabase is still decision D5.

**What it does.** Today each phone keeps its own private copy of the league. With this, there is one league in one place. Phones ask the server to do things ("RSVP me", "record this game"), and the server applies the rules and decides. A phone can't overfill a night, change its own rank or pick an MVP, even if someone tampers with the app.

| Folder or file | What it is |
|---|---|
| `migrations/` | The database itself: 10 files, applied in order |
| `tests/`, `test.sh` | The proof that it works; runs on your own computer |
| `functions/send-push/` | A draft that would send push notifications through Apple |
| `APP_INTEGRATION.md` | How the app would connect, and the decisions still needed from you |

## Testing it

```
supabase/test.sh
```

It starts a throwaway Postgres (the database Supabase uses), builds everything from scratch, runs the checks and deletes it all. It takes about 20 seconds and needs no internet or account. On a Mac: `brew install postgresql@17 node` first. It ends with `TOTAL: … passed, 0 failed`.

**Proven by the tests**
- **Same scoring as the app.** The cases from `MatchScoringTests.swift` and `MatchRecorderTests.swift` pass. The 41-game sample league, read straight from the Swift file, ends at the RP that `SampleLeagueTests.swift` expects. More than 900 random games, with hundreds of edits and deletes, match a second, separately written copy of the rules.
- **Rules can't drift apart.** The tests read the rule numbers from the Swift files. Change one side only and they fail.
- **The last spot goes to one person.** 40 phones going for 5 spots gives exactly 5 confirmed, every time. A game sent 8 times counts once. A mix of about 100 simultaneous actions causes no deadlock and no wrong count.
- **Cheating fails.** Every rule about who can see or do what was tried as a visitor, a member, another member, a pending staff request, staff and an administrator.
- **The tests notice breakage.** The locks, access rules and scoring were broken on purpose, one at a time, and the tests failed each time.

**Not proven**
- It has never run on a real Supabase project. The tests imitate Supabase's logins and live updates. They ran on Postgres 16; a new project may use a newer version.
- The scoring was compared with the Swift tests and a Python copy, not with the Swift code running side by side.
- Push notifications have never reached Apple. `send-push/index.ts` has never run at all.
- Sign-in emails, password resets and phones on bad gym wifi are untested. So is load beyond about 100 connections.

## Rules worth knowing

- A player can cancel until the night starts. After that a confirmed player who isn't there is a no-show; someone on the waitlist can still leave it.
- The waitlist stops moving up when the night starts. Staff can still let in a waitlisted player who is there.
- The no-show penalty never undoes a night the player attended or is checked in to.
- Moving a player from Competitive to Casual or Deactivated frees their spots on nights that haven't started. No push tells them so.
- Nights posted before Season 1 join it when it's created. When a new season starts, nights still to come move into it.
- Correcting a game re-scores it. Anyone the correction doesn't affect keeps their RP exactly.

## What it costs

Checked 2026-12-28. Prices change, so look again before you sign up.

| | Free | Pro, from $25/month |
|---|---|---|
| Members who sign in per month | 50,000 | 100,000 |
| Database | 500 MB | 8 GB |
| Phones connected for live updates at once | 200 | 500 |
| Live-update messages per month | 2 million | 5 million |
| Push sender runs per month | 500,000 | 2 million |
| Automatic backups | **None** | Daily, kept 7 days |
| Sits idle for a week | **Gets paused** | Never paused |

Source: [Supabase pricing](https://supabase.com/pricing.md). A paused project keeps its data and can be resumed from the dashboard ([details](https://supabase.com/docs/guides/platform/free-project-pausing.md)).

**When you'd need to pay.** A league of 60 to 200 players is far below the free size limits. The reasons to pay are backups and not being paused between seasons. Suggestion: stay on Free while building and testing, then move to Pro just before real players sign waivers and pay. Pro has a spend cap that is on by default.

Other costs:
- **Email.** Supabase's built-in email only reaches your own team, at 2 messages an hour ([source](https://supabase.com/docs/guides/auth/auth-smtp)), so real sign-ups need an email service. [Resend](https://resend.com/pricing.md) is free for 3,000 emails a month and 100 a day. It needs a domain you own.
- **Push notifications.** These need the Apple Developer account already in the roadmap ($99/year).

## Going live, step by step

Do this only after deciding on Supabase.

1. Create a Supabase account and a project in a US region. Save the database password in a password manager.
2. Install the Supabase command-line tool, then from the repo folder:
   ```
   supabase login
   supabase link --project-ref <your project ref>
   supabase db push
   ```
   `db push` applies the 10 migrations.
3. In the dashboard, check these settings:
   - **Authentication:** email confirmation on; anonymous sign-ins off; passwords at least 8 characters with letters and numbers (the app's rule).
   - **Authentication > SMTP:** your email service. Raise the hourly email limit (30 to start) before opening sign-ups to a crowd.
   - **Realtime:** turn off "Allow public access" ([why](https://supabase.com/docs/guides/realtime/authorization)).
   - **API:** only the `public` schema is exposed. Never add `private`.
4. Sign up through the app or a test sign-up with your own email. Then make yourself administrator in the SQL Editor:
   ```sql
   select private.bootstrap_administrator('your_username');
   ```
   Nobody becomes administrator just by signing up first.
5. Try it with two phones: sign up, accept the waiver, create a night with 2 spots, RSVP with three accounts, cancel one, record a game, delete an account. Account deletion matters most here, because it touches Supabase's own login table.
6. Run Supabase's Security Advisor. Expect it to flag two things that are intended: the two public views run with their owner's rights, and signed-in members can call elevated functions (each checks who is calling). Look into anything else.
7. Set up backups (below) and practice one restore.
8. Push notifications, later: create an APNs key at Apple and set the four `APNS_…` secrets. Run `supabase functions deploy send-push`, then schedule it:
   ```sql
   select vault.create_secret('https://<project-ref>.supabase.co', 'project_url');
   select vault.create_secret('<secret key>', 'secret_key');
   select cron.schedule('send-push', '* * * * *', $$
     select net.http_post(
       url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url') || '/functions/v1/send-push',
       headers := jsonb_build_object('Content-Type', 'application/json',
         'apikey', (select decrypted_secret from vault.decrypted_secrets where name = 'secret_key')),
       body := '{}'::jsonb) $$);
   ```
   (Turn on the `pg_cron` and `pg_net` extensions first. [Supabase's guide](https://supabase.com/docs/guides/functions/schedule-functions).) Test with one phone before anyone relies on it.

Changing the database later: add a new migration file. Never edit one that has been applied.

## Backups

- **Free:** none are made for you; Supabase recommends exporting regularly ([source](https://supabase.com/docs/guides/platform/backups)). After each game night:
  ```
  supabase db dump -f schema.sql
  supabase db dump -f data.sql --data-only --use-copy
  ```
- **Pro:** automatic and daily, kept 7 days. Still take your own copy at the end of each season.
- Pictures in Supabase Storage aren't included in either.
- The files contain emails, phone numbers and waiver records. Keep them private, and **never put them in this repo, which is public**.
- Restore one into a test project before you rely on it, and check that logins came back too.

## Security in plain language

- **Two keys.** The *publishable* key goes in the app and website, and is safe to share. The *secret* key skips every rule. It only ever lives in Supabase's dashboard ([about the keys](https://supabase.com/docs/guides/api/api-keys)). Older guides call these `anon` and `service_role`.
- **No app can write to a table.** Every change goes through a function that first checks who is asking.
- **Two locks on every table.** If one were left open by mistake, the other still holds. The tests check this.
- **What is recorded can't be typed in.** There is no way for anyone, including an administrator, to enter RP or an award through the app. The server works them out (D13).

| Who | Can see | Can do |
|---|---|---|
| Website visitor | Schedule and leaderboard (usernames, rank, RP) | Join the email waitlist, check if a username is free |
| Member | The league, plus their own email, phone, waiver, RSVPs and no-shows | RSVP, cancel, edit their profile, delete their account |
| Staff | Also every RSVP, no-show, waiver status and the email waitlist | Run nights, record games, start seasons, change a player's tier |
| Administrator | Also members' email and phone | Also change roles |

Nobody can change their own role or tier, or anyone's RP. Whoever controls the Supabase dashboard can do anything, so protect that login with two-factor sign-in.

**Known gaps:** the waitlist form has no protection against bots filling it; add a CAPTCHA when the website goes live. There is no log of who changed a role or tier.
