-- TEST ONLY. Assertions, a movable clock, and shortcuts for making members and nights.
create schema t;
grant usage on schema t to public;
create table t.results (n bigint generated always as identity, file text, name text, ok boolean, detail text, tx bigint default txid_current());
create table t.clock (at timestamptz);
create sequence t.tick minvalue 0 start 0;
grant select on t.clock to postgres;
grant usage on t.tick to postgres;

-- The simulated clock: exactly the time that was set on the first read, then 1 ms later each read.
create or replace function private.now() returns timestamptz language sql volatile security definer set search_path = '' as $$
  select coalesce((select at + nextval('t.tick') * interval '1 millisecond' from t.clock), clock_timestamp())
$$;
create function t.at(p timestamptz) returns void language plpgsql security definer as $$
begin delete from t.clock; if p is not null then insert into t.clock values (p); end if; perform setval('t.tick', 0, false); end $$;

create function t.ok(p boolean, p_name text, p_detail text default null) returns void language plpgsql security definer as $$
begin
  insert into t.results (file, name, ok, detail) values (current_setting('t.file', true), p_name, coalesce(p, false), p_detail);
  if p is not true then raise warning 'FAILED: % %', p_name, coalesce('(' || p_detail || ')', ''); end if;
end $$;
create function t.is(p_actual anyelement, p_expected anyelement, p_name text) returns void language sql as $$
  select t.ok(p_actual is not distinct from p_expected, p_name, format('got %s, expected %s', p_actual, p_expected)) $$;
-- Runs a statement as the current role; it must fail with this hint (our codes) or SQLSTATE.
create function t.throws(p_sql text, p_code text, p_name text) returns void language plpgsql as $$
declare v_state text; v_hint text; v_msg text;
begin
  begin
    execute p_sql;
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate, v_hint = pg_exception_hint, v_msg = message_text;
    perform t.ok(p_code in (v_state, v_hint), p_name, format('got %s/%s: %s', v_state, v_hint, v_msg));
    return;
  end;
  perform t.ok(false, p_name, 'no error was raised');
end $$;

-- Sign in as someone, or as a visitor (null). Follow with: set role authenticated / anon.
create function t.uid(p_name text) returns uuid language sql stable security definer as $$
  select id from public.profiles where lower(username) = lower(p_name) $$;
create function t.login(p_name text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', case when p_name is null then '' else
    jsonb_build_object('sub', t.uid(p_name), 'role', 'authenticated')::text end, false);
end $$;

-- A sign-up, inserted by the role Supabase Auth uses.
create function t.signup(p_name text, p_meta jsonb default '{}', p_email text default null) returns uuid
language plpgsql security definer as $$
declare v uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, raw_user_meta_data) values (v, coalesce(p_email, p_name || '@example.com'),
    jsonb_build_object('username', p_name, 'membership', 'Competitive', 'adult_confirmed', 'true',
                       'waiver_version', (select current_waiver_version from public.league_settings)) || p_meta);
  return v;
end $$;
create function t.member(p_name text, p_rp bigint default 100, p_placement integer default 0,
                         p_membership text default 'Competitive', p_role text default 'player') returns uuid
language plpgsql security definer as $$
declare v uuid := t.signup(p_name);
begin
  update public.profiles set rank_points = p_rp, placement_games_remaining = p_placement, membership = p_membership,
    role = p_role, last_rank = private.rank_name(p_rp) where id = v;
  return v;
end $$;
create function t.reset() returns void language plpgsql security definer as $$
begin
  perform set_config('request.jwt.claims', '', false);
  perform t.at(null);
  truncate auth.users, public.profiles, public.venues, public.seasons, public.game_nights, public.matches, public.games,
    public.rsvps, public.waitlist_signups, realtime.messages cascade;
  perform t.member('boss', 0, 5, 'Casual', 'administrator');
  perform t.member('ref', 0, 5, 'Casual', 'employee');
end $$;
create function t.venue(p_name text default 'Gym', p_courts integer default 2) returns uuid language sql security definer as $$
  insert into public.venues (name, address, court_count) values (p_name, '1 Main St, San Antonio, TX', p_courts) returning id $$;
create function t.night(p_start timestamptz, p_capacity integer default 10, p_venue uuid default null) returns uuid
language plpgsql security definer as $$
declare v uuid;
begin
  insert into public.game_nights (venue_id, season_id, start_at, end_at, capacity)
  values (coalesce(p_venue, (select id from public.venues order by created_at limit 1)), private.active_season_id(),
          p_start, p_start + interval '2 hours', p_capacity) returning id into v;
  return v;
end $$;
create function t.act(p_name text, p_sql text) returns text language plpgsql as $$
declare v text; v_before text := current_setting('request.jwt.claims', true);
begin
  perform t.login(p_name);
  execute 'set local role authenticated';
  execute p_sql into v;
  execute 'reset role';
  perform set_config('request.jwt.claims', v_before, false);
  return v;
end $$;
create function t.status(p_night uuid, p_name text) returns text language sql stable security definer as $$
  select status from public.rsvps where game_night_id = p_night and profile_id = t.uid(p_name) $$;
create function t.names(p_night uuid, p_status text) returns text language sql stable security definer as $$
  select string_agg(p.username, ',' order by r.is_walk_in, r.created_at) from public.rsvps r join public.profiles p on p.id = r.profile_id
  where r.game_night_id = p_night and r.status = p_status $$;
create function t.rp(p_name text) returns bigint language sql stable security definer as $$
  select rank_points from public.profiles where lower(username) = lower(p_name) $$;
-- '[["a1","A",10,5,4,1,2], ...]' to the lines record_match takes.
create function t.lines(p jsonb) returns jsonb language sql stable security definer as $$
  select jsonb_agg(jsonb_build_object('profile_id', t.uid(l ->> 0), 'team', l ->> 1, 'points', l -> 2, 'rebounds', l -> 3,
    'assists', l -> 4, 'blocks', l -> 5, 'steals', l -> 6) order by o) from jsonb_array_elements(p) with ordinality x(l, o) $$;
create function t.record(p jsonb, p_winner text, p_at timestamptz default null, p_night uuid default null) returns uuid
language plpgsql as $$
declare v uuid := gen_random_uuid(); r text;
begin
  r := t.act('ref', format('select public.record_match(%L, %L, %L, %L, %L)', v, t.lines(p), p_winner, p_at, p_night));
  return v;
end $$;
create function t.game(p_match uuid, p_name text) returns public.games language sql stable security definer as $$
  select g from public.games g where match_id = p_match and profile_id = t.uid(p_name) $$;
grant execute on all functions in schema t to public;
create function t.refused(p_who text, p_sql text, p_code text, p_name text) returns void language sql as $$
  select t.throws(format('select t.act(%L, %L)', p_who, p_sql), p_code, p_name) $$;
grant execute on all functions in schema t to public;
