-- TOTL backend, part 9: who can do what. Two independent layers:
--   1. grants: which tables and functions a role can touch at all
--   2. row level security: which rows it sees
-- No role that an app or website uses has INSERT, UPDATE or DELETE on any table. Every change
-- goes through a function that checks the caller.

do $$
declare t text;
begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end $$;

revoke all on all tables    in schema public, private from public, anon, authenticated;
revoke all on all sequences in schema public, private from public, anon, authenticated;
revoke all on all functions in schema public, private from public, anon, authenticated, service_role;
revoke all on schema private from public, anon, authenticated;
grant usage on schema public to anon, authenticated, service_role;

-- Layer 1: members (signed in).
grant select on
  public.profiles, public.member_private, public.waiver_acceptances, public.notification_preferences, public.device_tokens,
  public.venues, public.seasons, public.season_results, public.game_nights, public.rsvps, public.matches, public.games,
  public.rank_changes, public.league_settings, public.competitive_rules, public.rank_tiers, public.waitlist_signups
to authenticated;
grant select on public.public_leaderboard, public.public_schedule to anon, authenticated;
-- Trusted server code only (the push sender, SQL scripts). It skips row level security.
grant select, insert, update, delete on all tables in schema public to service_role;

-- Layer 2: rows. (select ...) makes Postgres evaluate the check once per query, not per row.
-- (No role gets USAGE on the private schema: policies and views reach these by reference, and a
-- caller can't even name anything in there.)
grant execute on function private.is_member(), private.is_staff(), private.is_admin() to authenticated;
grant execute on function private.now() to authenticated, anon;   -- used by public_schedule

do $$
declare t text;
begin
  -- The league: any member.
  foreach t in array array['profiles', 'venues', 'seasons', 'season_results', 'game_nights', 'matches', 'games',
                           'rank_changes', 'league_settings', 'competitive_rules', 'rank_tiers'] loop
    execute format('create policy "members read the league" on public.%I for select to authenticated
                    using ((select private.is_member()))', t);
  end loop;
end $$;

create policy "own contact details, or an administrator" on public.member_private for select to authenticated
  using (profile_id = (select auth.uid()) or (select private.is_admin()));
create policy "own waiver, or staff" on public.waiver_acceptances for select to authenticated
  using (profile_id = (select auth.uid()) or (select private.is_staff()));
create policy "own RSVPs and no-shows, or staff" on public.rsvps for select to authenticated
  using (profile_id = (select auth.uid()) or (select private.is_staff()));
create policy "own notification choices" on public.notification_preferences for select to authenticated
  using (profile_id = (select auth.uid()));
create policy "own devices" on public.device_tokens for select to authenticated
  using (profile_id = (select auth.uid()));
create policy "staff read the email waitlist" on public.waitlist_signups for select to authenticated
  using ((select private.is_staff()));
-- notification_outbox has no policy at all: only the push sender reads it.

-- Functions: visitors.
grant execute on function public.join_waitlist(text, text, text), public.username_available(text) to anon, authenticated;
-- Functions: signed in. Each one checks who is calling before doing anything.
grant execute on function
  public.accept_waiver(text, boolean), public.update_my_profile(text, text, text), public.delete_my_account(),
  public.set_notification_preferences(boolean, boolean, boolean),
  public.register_device_token(text, text), public.unregister_device_token(text),
  public.rsvp(uuid, uuid), public.cancel_rsvp(uuid, uuid), public.my_rsvp(uuid), public.no_show_status(uuid),
  -- staff only (checked inside)
  public.night_roster(uuid), public.check_in(uuid, uuid, boolean), public.add_walk_in(uuid, uuid),
  public.walk_in_candidates(uuid), public.night_attendance(uuid), public.close_night(uuid), public.reopen_night(uuid),
  public.save_venue(uuid, text, text, double precision, double precision, text, integer, text, boolean),
  public.save_game_night(uuid, uuid, timestamptz, timestamptz, integer, integer, text), public.cancel_night(uuid),
  public.record_match(uuid, jsonb, text, timestamptz, uuid),
  public.update_game_stats(uuid, bigint, bigint, bigint, bigint, bigint), public.delete_game(uuid),
  public.start_new_season(bigint), public.set_membership(uuid, text),
  -- administrators only (checked inside)
  public.set_role(uuid, text)
to authenticated;
-- Functions: the push sender.
grant execute on function public.claim_notifications(integer), public.finish_notification(uuid, text, text[]) to service_role;
