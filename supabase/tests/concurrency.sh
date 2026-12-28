#!/usr/bin/env bash
# Many phones at once. Every racer is its own database connection; a gate holds them all until
# everyone is ready, so they really do collide. Run by test.sh, which owns the work folder.
set -euo pipefail
work="${TOTL_WORK:?run test.sh instead}/race"; mkdir -p "$work"
q() { $PSQL -A -t -c "$1"; }
ok() { q "select t.ok(($1), '$2', ($1)::text)" >/dev/null; }

# race <name>: reads "who|sql" lines and runs them all at the same moment. Output goes to a new
# folder each time; latest <name> says which.
latest() { cat "$work/$1.latest"; }
race() {
  local name="$1" dir n=0 who sql; dir="$(mktemp -d "$work/$1.XXXXXX")"; echo "$dir" >"$work/$name.latest"
  mkfifo "$dir/gate"
  $PSQL -A -t <"$dir/gate" >/dev/null & local gate=$!
  exec 7>"$dir/gate"; echo "select pg_advisory_lock(99);" >&7
  until [[ $(q "select count(*) from pg_locks where locktype='advisory' and objid=99 and granted") == 1 ]]; do sleep 0.02; done
  local pids=()
  while IFS='|' read -r who sql; do
    n=$((n + 1))
    printf "select t.login('%s');\nselect pg_advisory_lock_shared(99);\nselect pg_advisory_unlock_shared(99);\nset role %s;\n%s;\n" \
      "$who" "$([[ $who == '#server' ]] && echo service_role || echo authenticated)" "$sql" >"$dir/$n.sql"
    $PSQL -A -t -v ON_ERROR_STOP=0 -f "$dir/$n.sql" >"$dir/$n.out" 2>&1 7>&- & pids+=($!)
  done
  until [[ $(q "select count(*) from pg_locks where locktype='advisory' and objid=99 and not granted") == "$n" ]]; do sleep 0.02; done
  exec 7>&-; wait $gate
  for p in "${pids[@]}"; do wait "$p" || true; done
}
hits() { cat "$(latest "$1")"/*.out | grep -c -- "$2" || true; }

# --- Two connections and one spot, step by step: the second one must wait for the first.
q "select t.reset(); select t.member(n) from unnest(array['ann','ben','cat']) n; select t.venue(); select t.night(now() + interval '2 days', 1)" >/dev/null
night=$(q "select id from public.game_nights")
two_step() {  # $1 = commit | rollback
  local dir; dir="$(mktemp -d "$work/two.XXXXXX")"; mkfifo "$dir/first"
  $PSQL -A -t <"$dir/first" >"$dir/first.out" 2>&1 & local first=$!
  exec 8>"$dir/first"
  echo "begin; select t.login('ann'); set local role authenticated; select public.rsvp('$night');" >&8
  echo "\\echo READY" >&8
  until grep -q READY "$dir/first.out"; do sleep 0.02; done
  $PSQL -A -t -c "select t.login('ben')" -c "set role authenticated" -c "select public.rsvp('$night')" >"$dir/second.out" 2>&1 8>&- & local second=$!
  local waited=false
  for _ in $(seq 150); do
    if [[ $(q "select count(*) from pg_stat_activity where wait_event_type = 'Lock' and query like '%rsvp%'") == 1 ]]; then waited=true; break; fi; sleep 0.02
  done
  ok "$waited" "last spot: while the first RSVP is unfinished, the second waits ($1)"
  echo "$1;" >&8; exec 8>&-; wait $first; wait $second
}
two_step commit
ok "t.status('$night','ann') = 'confirmed' and t.status('$night','ben') = 'waitlisted'" "last spot: first gets it, second is waitlisted"
q "delete from public.rsvps; update public.game_nights set status = 'scheduled'" >/dev/null
two_step rollback
ok "t.status('$night','ann') is null and t.status('$night','ben') = 'confirmed'" "last spot: if the first falls through, the second gets it"

# --- 40 phones, 5 spots, 5 times.
for round in 1 2 3 4 5; do
  q "select t.reset(); select t.member('r_' || i) from generate_series(1, 40) i; select t.venue(); select t.night(now() + interval '2 days', 5)" >/dev/null
  night=$(q "select id from public.game_nights")
  for i in $(seq 40); do echo "r_$i|select public.rsvp('$night')"; done | race rush
  ok "(select count(*) filter (where status = 'confirmed') = 5 and count(*) filter (where status = 'waitlisted') = 35 from public.rsvps)" "round $round: 40 phones, 5 spots, exactly 5 confirmed"
  ok "(select confirmed_count = 5 and waitlist_count = 35 and status = 'full' from public.game_nights)" "round $round: the counts agree"
  ok "(select max(created_at) filter (where status = 'confirmed') < min(created_at) filter (where status = 'waitlisted') from public.rsvps)" "round $round: nobody on the waitlist was ahead of someone confirmed"
done
ok "$(hits rush confirmed) = 5 and $(hits rush waitlisted) = 35" "each phone was told the truth"

# --- All 5 confirmed players leave at the same moment: the spots refill exactly.
q "select p.username from public.rsvps r join public.profiles p on p.id = r.profile_id where status = 'confirmed'" | sed "s/$/|select public.cancel_rsvp('$night')/" | race leave
ok "(select count(*) filter (where status = 'confirmed') = 5 and count(*) filter (where status = 'waitlisted') = 30 from public.rsvps)" "5 cancel at once: exactly 5 move up"

# --- One player hammering the button.
q "select t.reset(); select t.member('tap'); select t.venue(); select t.night(now() + interval '2 days', 5)" >/dev/null
night=$(q "select id from public.game_nights")
for i in $(seq 10); do echo "tap|select public.rsvp('$night')"; done | race taps
ok "(select count(*) = 1 from public.rsvps) and $(hits taps 'HINT:  already_in') = 9" "10 taps, one RSVP, nine polite refusals"

# --- The same game sent by 8 connections, then 24 different games with shared players.
q "select t.reset(); select t.member('g_' || i, 400) from generate_series(1, 6) i" >/dev/null
lines=$(q "select t.lines('[[\"g_1\",\"A\",10,5,4,1,2],[\"g_2\",\"B\",9,4,3,0,1]]')"); id=$(q "select gen_random_uuid()")
for i in $(seq 8); do echo "ref|select public.record_match('$id', '$lines', 'A')"; done | race resend
ok "(select count(*) = 1 from public.matches) and (select count(*) = 1 from public.seasons)" "one game sent 8 times at once is recorded once, in one season"
for i in $(seq 24); do
  a=$((i % 6 + 1)); b=$(((i + i / 6) % 6 + 1)); if [[ $a == "$b" ]]; then b=$((b % 6 + 1)); fi
  echo "ref|select public.record_match(gen_random_uuid(), '$(q "select t.lines('[[\"g_$a\",\"A\",10,5,4,1,2],[\"g_$b\",\"B\",9,4,3,0,1]]')")', 'A')"
done | race games
ok "(select count(*) = 25 from public.matches)" "24 games recorded at once: all kept"
ok "(select bool_and(rank_points = 400 + coalesce((select sum(rp_delta) from public.games g where g.profile_id = p.id), 0)) from public.profiles p where username like 'g\_%')" "and every player''s RP is exactly the sum of their games"

# --- The league's very first games, on 8 courts at once, with no players in common.
q "select t.reset(); select t.member('f_' || i, 400) from generate_series(1, 16) i" >/dev/null
for i in $(seq 8); do echo "ref|select public.record_match(gen_random_uuid(), '$(q "select t.lines('[[\"f_$i\",\"A\",10,5,4,1,2],[\"f_$((i + 8))\",\"B\",9,4,3,0,1]]')")', 'A')"; done | race first
ok "(select count(*) = 8 from public.matches) and (select count(*) = 1 from public.seasons)" "8 first-ever games at once: all recorded, in one Season 1"

# --- Season button pressed on 6 phones.
for i in $(seq 6); do echo "ref|select public.start_new_season(1)"; done | race season
ok "(select max(number) = 2 from public.seasons) and $(hits season 'HINT:  season_changed') = 5" "6 staff start the new season: it happens once"

# --- Same username, 8 sign-ups.
for i in $(seq 8); do $PSQL -c "select t.signup('Popular', '{}', 'u$i@x.com')" >/dev/null 2>&1 & done; wait
ok "(select count(*) = 1 from public.profiles where lower(username) = 'popular') and (select count(*) = 1 from auth.users where email like 'u%@x.com')" "8 sign-ups for one username: one wins"

# --- Third no-show closing at the same moment as an RSVP for the night it costs.
bad=0
for round in $(seq 10); do
  q "select t.reset(); select t.member('flaky'); select t.venue();
     select t.night(now() - interval '10 days' + i * interval '1 day') from generate_series(1, 3) i; select t.night(now() + interval '2 days');
     insert into public.rsvps (game_night_id, profile_id, status, created_at)
     select id, t.uid('flaky'), case when row_number() over (order by start_at) < 3 then 'noShow' else 'confirmed' end, now() from public.game_nights where start_at < now()" >/dev/null
  third=$(q "select id from public.game_nights where start_at < now() order by start_at desc limit 1"); next=$(q "select id from public.game_nights where start_at > now()")
  printf "ref|select public.close_night('%s')\nflaky|select public.rsvp('%s')\n" "$third" "$next" | race sitout
  if [[ $(q "select coalesce(t.status('$next','flaky'), 'none') in ('none', 'cancelled')") != t ]]; then bad=$((bad + 1)); fi
done
ok "$bad = 0" "10 rounds: an RSVP racing the third no-show never keeps the spot"

# --- 6 push senders share the outbox.
q "select t.reset(); select t.member('n_' || i) from generate_series(1, 120) i; update public.notification_preferences set new_nights = true; select t.venue(); select t.night(now() + interval '2 days')" >/dev/null
for i in $(seq 6); do echo "#server|select 'got ' || id from public.claim_notifications(50)"; done | race push
twice=$(cat "$(latest push)"/*.out | grep got | sort | uniq -d | wc -l)
ok "$twice = 0 and $(hits push got) = (select count(*) from public.notification_outbox where claimed_at is not null) and $(hits push got) > 50" "6 senders at once: no notice handed out twice"

# --- Everything at once: about 90 connections doing different things to the same nights and players.
q "select t.reset(); select t.member('s_' || i, 300) from generate_series(1, 30) i; select t.venue();
   select t.night(now() + i * interval '1 day', 6) from generate_series(1, 3) i; select t.night(now() - interval '1 hour', 6);
   insert into public.rsvps (game_night_id, profile_id, status, created_at) select (select id from public.game_nights where start_at < now()), id, 'confirmed', now() from public.profiles where username in ('s_1','s_2','s_3');" >/dev/null
nights=(); while read -r n; do nights+=("$n"); done < <(q "select id from public.game_nights where start_at > now() order by start_at")
past=$(q "select id from public.game_nights where start_at < now()")
{
  for i in $(seq 30); do echo "s_$i|select public.rsvp('${nights[0]}'); select public.rsvp('${nights[1]}'); select public.cancel_rsvp('${nights[0]}'); select public.rsvp('${nights[2]}')"; done
  for i in $(seq 30); do echo "s_$i|select public.rsvp('${nights[2]}'); select public.cancel_rsvp('${nights[1]}'); select public.rsvp('${nights[0]}')"; done
  for i in 26 27 28 29 30; do echo "s_$i|select public.delete_my_account()"; done
  for i in $(seq 12); do echo "ref|select public.record_match(gen_random_uuid(), '$(q "select t.lines('[[\"s_$i\",\"A\",10,5,4,1,2],[\"s_$((i + 1))\",\"B\",9,4,3,0,1]]')")', 'A', null, '${nights[0]}')"; done
  for c in 4 8 5 9; do echo "ref|select public.save_game_night(id, venue_id, start_at, end_at, 1, $c) from public.game_nights where id = '${nights[1]}'"; done
  echo "ref|select public.close_night('$past')"; echo "boss|select public.reopen_night('$past')"; echo "ref|select public.close_night('$past')"
  for i in 20 21 22; do echo "ref|select public.set_membership('$(q "select t.uid('s_$i')")', 'Casual')"; done
  for i in 1 2 3; do echo "#server|select count(*) from public.claim_notifications(50)"; done
} | race storm
ok "$(hits storm deadlock) = 0" "storm: no deadlocks"
odd=$(cat "$(latest storm)"/*.out | grep ERROR | grep -vE 'already on the list|Competitive|This night is closed|Sign in first|No such member' || true)
ok "$([[ -z "$odd" ]] && echo true || echo false)" "storm: no unexpected errors"; [[ -z "$odd" ]] || echo "$odd" | sort | uniq -c
ok "(select bool_and(confirmed_count = (select count(*) from public.rsvps r where r.game_night_id = n.id and r.status = 'confirmed') and waitlist_count = (select count(*) from public.rsvps r where r.game_night_id = n.id and r.status = 'waitlisted')) from public.game_nights n)" "storm: every count matches its list"
ok "(select bool_and(confirmed_count <= 9) and bool_and(waitlist_count = 0 or confirmed_count >= capacity) from public.game_nights)" "storm: never overfilled, and nobody waits while a spot is open"
ok "not exists (select 1 from public.rsvps r join public.profiles p on p.id = r.profile_id join public.game_nights n on n.id = r.game_night_id where p.deleted_at is not null and r.status in ('confirmed','waitlisted') and n.start_at > now())" "storm: deleted accounts hold no spots"
ok "not exists (select 1 from public.rsvps r join public.profiles p on p.id = r.profile_id join public.game_nights n on n.id = r.game_night_id where p.membership <> 'Competitive' and r.status in ('confirmed','waitlisted') and n.start_at > now())" "storm: players who lost Competitive hold no spots"
ok "(select count(*) = 5 from public.profiles where deleted_at is not null)" "storm: all 5 deletions finished"
ok "(select bool_and(rank_points = 300 + coalesce((select sum(rp_delta) from public.games g where g.profile_id = p.id), 0)) from public.profiles p where username not in ('boss','ref')) and (select count(*) = 12 from public.matches)" "storm: all 12 games recorded and RP still adds up"
