-- Who can see and do what, tried from each seat: visitor, member, another member, staff, admin.
select t.reset(); select t.member('alice', 300), t.member('bob', 200), t.member('newbie', 40, 3), t.member('casual', 0, 5, 'Casual');
select t.member('pending', 100, 0, 'Competitive', 'employee_pending') \g /dev/null
select t.venue() \g /dev/null
select t.night(now() + interval '3 days', 2) as n \gset
select t.record('[["alice","A",10,5,4,1,2],["bob","B",5,3,2,0,1]]', 'A') as m \gset
select t.act(x, format('select public.rsvp(%L)', :'n')) from unnest(array['alice','bob','pending']) x \g /dev/null
select t.act('alice', format('select public.register_device_token(%L,%L)', repeat('ab', 32), 'production')) \g /dev/null
update public.member_private set phone = '210-555-0100';
select t.uid('alice') as alice, t.uid('bob') as bob, (t.game(:'m','bob')).id as bobgame \gset

-- 1. Every table is locked down, including any added later without thinking about it.
select t.is((select string_agg(relname, ',') from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' and not relrowsecurity), null, 'row level security is on for every table');
select t.is((select string_agg(table_name || ' ' || privilege_type || ' ' || grantee, ', ') from information_schema.role_table_grants where table_schema = 'public' and grantee in ('anon', 'authenticated', 'PUBLIC') and privilege_type <> 'SELECT'), null, 'no app role can write to any table');
select t.is((select string_agg(table_name, ',' order by table_name) from information_schema.role_table_grants where table_schema in ('public','private') and grantee in ('anon','PUBLIC')), 'public_leaderboard,public_schedule', 'visitors can read exactly two views');
select t.is((select string_agg(p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) and has_function_privilege('anon', p.oid, 'execute')), 'join_waitlist,now,username_available', 'visitors can run exactly these functions');
select t.is((select string_agg(p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace = 'private'::regnamespace and has_function_privilege('authenticated', p.oid, 'execute')), 'is_admin,is_member,is_staff,now', 'members can run no internal helper beyond the yes/no checks');
select t.is((select string_agg(p.proname, ',') from pg_proc p where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) and p.prosecdef and not coalesce(p.proconfig @> array['search_path=""'], false)), null, 'every elevated function has a fixed search_path');
select t.is((select string_agg(p.proname, ',') from pg_proc p where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) and has_function_privilege('service_role', p.oid, 'execute') and p.proname not in ('claim_notifications', 'finish_notification')), null, 'the push sender runs only its two functions');
select t.ok(not has_schema_privilege('authenticated', 'private', 'usage') and not has_schema_privilege('anon', 'private', 'usage'), 'app roles can''t name anything in the private schema');

-- 2. A visitor
create or replace function t.can(p_role text, p_who text, p_sql text) returns text language plpgsql as $$
declare v text; v_old text := current_setting('request.jwt.claims', true);
begin
  perform t.login(p_who); execute format('set local role %I', p_role);
  begin execute p_sql into v; exception when others then v := 'ERR ' || sqlstate; end;
  execute 'reset role'; perform set_config('request.jwt.claims', v_old, false);
  return v;
end $$;
select t.is(t.can('anon', null, 'select count(*) from public.' || tablename), 'ERR 42501', 'visitor can''t read ' || tablename) from pg_tables where schemaname = 'public' order by tablename;
select t.is(t.can('anon', null, 'select string_agg(place || username || rank, '','' order by place) from public.public_leaderboard'), (select string_agg(row_number || username || private.rank_name(rank_points), ',') from (select row_number() over (order by rank_points desc), * from public.profiles where username in ('alice','bob','pending') order by rank_points desc) q), 'visitor sees the leaderboard: placed Competitive members only');
select t.is((select string_agg(column_name, ',' order by ordinal_position) from information_schema.columns where table_name = 'public_leaderboard'), 'place,username,rank_points,rank,season', 'leaderboard columns: nothing personal');
select t.is((select string_agg(column_name, ',' order by ordinal_position) from information_schema.columns where table_name = 'public_schedule'), 'id,start_at,end_at,status,venue_name,venue_address,latitude,longitude,map_url,capacity,spots_left,waitlist_count', 'schedule columns: no staff notes, no names');
select t.is(t.can('anon', null, 'select status || spots_left || waitlist_count from public.public_schedule'), 'full01', 'visitor sees the schedule');
select t.is(t.can('anon', null, format('select public.rsvp(%L)', :'n')), 'ERR 42501', 'visitor can''t RSVP');
select t.is(t.can('anon', null, 'delete from public.public_schedule returning id'), 'ERR 55000', 'visitor can''t write through a view (it can''t be written at all)');
select t.is(t.can('anon', null, $$select public.join_waitlist('fan@x.com', 'Fan', 'home')$$), '', 'visitor joins the email waitlist');
select t.is(t.can('anon', null, $$select public.join_waitlist('FAN@x.com')$$), '', 'joining twice looks exactly the same');
select t.is(t.can('anon', null, $$select public.join_waitlist('nope')$$), 'ERR P0001', 'bad email refused');
select t.is((select count(*) || max(email) from public.waitlist_signups), '1fan@x.com', 'one row on the list');
select t.is(t.can('anon', null, $$insert into public.waitlist_signups (email) values ('x@x.com') returning id$$), 'ERR 42501', 'visitor can''t write the table directly');
select t.is(t.can('anon', null, $$select public.username_available('alice') || ',' || public.username_available('fresh_one')$$), 'false,true', 'sign-up form can check a name');

-- 3. A member reads the league and only their own private rows
select t.is(t.can('authenticated', 'alice', 'select count(*) from public.profiles'), '7', 'member sees the league''s profiles');
select t.is(t.can('authenticated', 'alice', 'select count(*) from public.games'), '2', 'member sees game lines');
select t.is(t.can('authenticated', 'alice', 'select string_agg(email, '','') from public.member_private'), 'alice@example.com', 'member sees only their own email');
select t.is(t.can('authenticated', 'alice', format('select count(*) from public.member_private where profile_id = %L', :'bob')), '0', 'asking for someone else''s returns nothing');
select t.is(t.can('authenticated', 'alice', 'select count(*) || '' '' || bool_and(profile_id = auth.uid()) from public.waiver_acceptances'), '1 true', 'only their own waiver');
select t.is(t.can('authenticated', 'alice', 'select count(*) || '' '' || bool_and(profile_id = auth.uid()) from public.rsvps'), '1 true', 'only their own RSVPs and no-shows');
select t.is(t.can('authenticated', 'bob', 'select count(*) from public.device_tokens'), '0', 'not someone else''s phone');
select t.is(t.can('authenticated', 'alice', 'select count(*) from public.device_tokens'), '1', 'their own phone');
select t.is(t.can('authenticated', 'alice', 'select count(*) from public.waitlist_signups'), '0', 'not the email waitlist');
select t.is(t.can('authenticated', 'alice', 'select count(*) from public.notification_outbox'), 'ERR 42501', 'not the outbox');
select t.is(t.can('authenticated', null, 'select count(*) from public.profiles'), '0', 'a session without a profile sees nothing');

-- 4. A member tries to cheat
select t.is(t.can('authenticated', 'alice', s), 'ERR 42501', 'cheat: ' || label) from (values
  ('update public.profiles set rank_points = 9999 where id = auth.uid() returning id', 'give myself RP'),
  ('update public.profiles set role = ''administrator'' where id = auth.uid() returning id', 'make myself administrator'),
  ('update public.profiles set membership = ''Competitive'' where id = auth.uid() returning id', 'change my tier in the table'),
  ('update public.profiles set placement_games_remaining = 5 where id = auth.uid() returning id', 'get placement games back'),
  ('delete from public.games returning id', 'delete a bad game'),
  ('update public.games set points = 50 returning id', 'edit my box score'),
  ('insert into public.rsvps (game_night_id, profile_id, status, created_at) values (gen_random_uuid(), auth.uid(), ''confirmed'', ''2000-01-01'') returning id', 'jump the waitlist'),
  ('delete from public.rsvps returning id', 'erase a no-show'),
  ('update public.league_settings set rsvp_cutoff = ''0'' returning id', 'change the cutoff'),
  ('update public.competitive_rules set win_bonus = 50 returning id', 'change the scoring'),
  ('insert into public.waiver_acceptances (profile_id, version, accepted_at, adult_confirmed_at) values (auth.uid(), ''x'', now(), now()) returning id', 'write my own waiver record'),
  ('select private.promote_from_waitlist(gen_random_uuid())', 'call an internal function'),
  ('select private.bootstrap_administrator(''alice'')', 'call the administrator bootstrap'),
  ('select count(*) from public.claim_notifications(10)', 'read everyone''s push tokens'),
  ('select count(*) from auth.users', 'read the logins table')) x(s, label);
-- Every staff and admin function, called by a member, by a pending staff request, and by a session with no profile.
create temp table staff_calls as select * from (values
  (format('select public.record_match(%L,%L,%L)', gen_random_uuid(), t.lines('[["alice","A",50,20,20,9,9],["bob","B",0,0,0,0,0]]'), 'A'), 'record_match'),
  (format('select public.update_game_stats(%L,0,0,0,0,0)', :'bobgame'), 'update_game_stats'), (format('select public.delete_game(%L)', :'bobgame'), 'delete_game'),
  ('select public.start_new_season(1)', 'start_new_season'), (format('select public.set_membership(%L,%L)', :'alice', 'Casual'), 'set_membership'),
  (format('select public.set_role(%L,%L)', :'alice', 'administrator'), 'set_role'), (format('select count(*) from public.night_roster(%L)', :'n'), 'night_roster'),
  (format('select public.check_in(%L,%L)', :'n', :'alice'), 'check_in'), (format('select public.add_walk_in(%L,%L)', :'n', :'alice'), 'add_walk_in'),
  (format('select count(*) from public.walk_in_candidates(%L)', :'n'), 'walk_in_candidates'), (format('select public.night_attendance(%L)', :'n'), 'night_attendance'),
  (format('select public.close_night(%L)', :'n'), 'close_night'), (format('select public.reopen_night(%L)', :'n'), 'reopen_night'), (format('select public.cancel_night(%L)', :'n'), 'cancel_night'),
  ('select public.save_venue(null,''x'',''y'')', 'save_venue'), (format('select public.save_game_night(%L,null,null,null,1,20)', :'n'), 'save_game_night')) x(s, f);
select t.is(t.can('authenticated', w, s), 'ERR 42501', coalesce(w, 'no profile') || ' can''t ' || f) from staff_calls cross join unnest(array['alice', 'pending', null]) w;
select t.refused('alice', format('select public.rsvp(%L,%L)', :'n', :'bob'), 'staff_only', 'can''t RSVP for someone else');
select t.refused('alice', format('select public.cancel_rsvp(%L,%L)', :'n', :'bob'), 'staff_only', 'can''t cancel someone else''s spot');
select t.refused('alice', format('select public.no_show_status(%L)', :'bob'), 'staff_only', 'can''t look up someone else''s no-shows');
select t.is(t.rp('alice') || (select role from public.profiles where id = :'alice'), t.rp('alice') || 'player', 'after all that, alice is still a player');
select t.is((select count(*) from public.matches), 1::bigint, 'and nothing was recorded');
-- Claims in the token other than the user id carry no weight.
select t.throws(format('select set_config(%L,%L,true), public.set_role(%L,%L)', 'request.jwt.claims', jsonb_build_object('sub', :'alice', 'role', 'service_role', 'user_metadata', jsonb_build_object('role', 'administrator')), :'bob', 'employee'), 'admin_only', 'a role written into sign-up metadata is ignored');

-- 5. Staff, and their limits
select t.is(t.can('authenticated', 'ref', 'select count(*) from public.rsvps'), '3', 'staff see every RSVP');
select t.is(t.can('authenticated', 'ref', 'select count(*) from public.waiver_acceptances'), '7', 'staff see who signed the waiver');
select t.is(t.can('authenticated', 'ref', 'select string_agg(email, '','') from public.member_private'), 'ref@example.com', 'employees don''t see members'' email or phone');
select t.is(t.can('authenticated', 'boss', 'select count(*) from public.member_private'), '7', 'administrators do');
select t.is(t.can('authenticated', 'ref', 'select count(*) from public.waitlist_signups'), '1', 'staff read the email waitlist');
select t.refused('ref', format('select public.set_role(%L,%L)', :'alice', 'employee'), 'admin_only', 'employees can''t change roles');
select t.refused('ref', format('select public.set_role(%L,%L)', t.uid('ref'), 'administrator'), 'admin_only', 'or promote themselves');
select t.refused('ref', format('select public.set_membership(%L,%L)', t.uid('ref'), 'Competitive'), 'own_account', 'or change their own tier');
select t.refused('ref', format('select public.set_membership(%L,%L)', t.uid('boss'), 'Deactivated'), 'admin_only', 'or touch another staff member');
select t.refused('boss', format('select public.set_role(%L,%L)', t.uid('boss'), 'player'), 'own_account', 'an administrator can''t change their own role');
select t.refused('boss', format('select public.set_membership(%L,%L)', t.uid('boss'), 'Competitive'), 'own_account', 'or their own tier');
select t.is(t.can('authenticated', 'boss', 'update public.profiles set rank_points = 1 returning id'), 'ERR 42501', 'not even an administrator can type in an RP number');
select t.is(t.can('authenticated', 'ref', format('update public.games set award = ''MVP'' where id = %L returning id', :'bobgame')), 'ERR 42501', 'or pick an MVP');

-- 6. The second layer alone. Suppose a grant is opened by mistake: rows must still be protected.
begin;
grant all on all tables in schema public to anon, authenticated;
select t.is(t.can('authenticated', 'alice', 'update public.' || tb || ' set updated_at = now() returning 1'), null, 'opened grants, still can''t change ' || tb) from unnest(array['profiles','games','matches','rsvps','game_nights','venues','seasons','league_settings','competitive_rules','member_private']) tb;
select t.is(t.can('authenticated', 'alice', 'insert into public.season_results (season_id, profile_id, final_rank_points, final_rank, position, ranked_player_count, was_in_placement, recorded_at) select id, auth.uid(), 1, ''Elite'', 1, 1, false, now() from public.seasons returning 1'), 'ERR 42501', 'opened grants, still can''t insert');
select t.is(t.can('authenticated', 'alice', 'select count(*) from public.notification_outbox'), '0', 'opened grants, the outbox still shows nothing');
select t.is(t.can('anon', null, 'select count(*) from public.' || tablename), '0', 'opened grants, visitor still sees nothing in ' || tablename) from pg_tables where schemaname = 'public' and tablename <> 'rsvps';
\i tests/rollback.inc

-- 7. Live-update channels
create or replace function t.hears(p_who text, p_topic text) returns text language plpgsql as $$
begin perform set_config('realtime.topic', p_topic, false); return t.can(case when p_who is null then 'anon' else 'authenticated' end, p_who, 'select count(*) > 0 from realtime.messages'); end $$;
select t.is(t.hears('alice', 'league'), 'true', 'member hears league updates');
select t.is(t.hears('alice', 'player:' || :'alice'), 'true', 'and their own');
select t.is(t.hears('alice', 'player:' || :'bob'), 'false', 'not someone else''s');
select t.is(t.hears(null, 'league'), 'false', 'visitors hear nothing');
select t.ok((select bool_and(private and payload - 'table' - 'id' = '{}') from realtime.messages), 'messages are private and carry only a table name and an id');
select t.ok(exists (select 1 from realtime.messages where topic = 'league' and payload ->> 'table' = 'matches' and payload ->> 'id' = :'m'), 'recording a game is announced');
begin;
drop function realtime.send(jsonb, text, text, boolean);
set local client_min_messages = error;
select t.is(t.act('ref', format('select public.cancel_rsvp(%L,%L)', :'n', :'bob')), '{pending}', 'if live updates are down, the change still goes through');
\i tests/rollback.inc
