-- TOTL backend, part 2: the league's data. Text values (roles, statuses, awards) are spelled
-- exactly like the Swift raw values, so the app can decode them without a mapping table.

-- Everything about a member that the rest of the league may see.
-- id equals the Supabase Auth user id. auth_user_id is the live link to that login: it becomes
-- null when the login is deleted, while the (anonymized) profile stays so past games survive.
create table public.profiles (
  id                        uuid primary key,
  auth_user_id              uuid references auth.users (id) on delete set null,
  username                  text not null check (username ~ '^[A-Za-z0-9_]{3,20}$'),
  role                      text not null default 'player'
                              check (role in ('player', 'employee_pending', 'employee', 'administrator')),
  membership                text check (membership in ('Casual', 'Competitive', 'Deactivated')),
  rank_points               bigint not null default 0 check (rank_points >= 0),
  last_rank                 text,
  placement_games_remaining integer not null default 5 check (placement_games_remaining >= 0),
  avatar_path               text check (length(avatar_path) <= 200),
  deleted_at                timestamptz,
  created_at                timestamptz not null default now(),
  updated_at                timestamptz not null default now()
);
create unique index profiles_username_key on public.profiles (lower(username));
-- Partial on purpose: Postgres then doesn't treat it as a key column, so unlinking a login
-- doesn't need the row lock that would block other people's RSVPs.
create unique index profiles_auth_user_key on public.profiles (auth_user_id) where auth_user_id is not null;
create index profiles_leaderboard_idx on public.profiles (rank_points desc) where membership = 'Competitive';

-- What only the member and administrators may see.
create table public.member_private (
  profile_id uuid primary key references public.profiles (id) on delete cascade,
  email      text not null,
  phone      text check (length(phone) <= 30),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Append-only: one row per version a member accepted.
create table public.waiver_acceptances (
  id                 uuid primary key default gen_random_uuid(),
  profile_id         uuid not null references public.profiles (id),
  version            text not null,
  accepted_at        timestamptz not null,
  adult_confirmed_at timestamptz not null,
  unique (profile_id, version)
);

create table public.notification_preferences (
  profile_id uuid primary key references public.profiles (id) on delete cascade,
  new_nights boolean not null default false,
  changes    boolean not null default true,
  results    boolean not null default true,
  updated_at timestamptz not null default now()
);

create table public.device_tokens (
  id           uuid primary key default gen_random_uuid(),
  profile_id   uuid not null references public.profiles (id) on delete cascade,
  token        text not null unique check (token ~ '^([0-9a-f]{2})+$' and length(token) <= 1000),
  environment  text not null check (environment in ('sandbox', 'production')),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
create index device_tokens_profile_idx on public.device_tokens (profile_id);

create table public.venues (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (btrim(name) <> ''),
  address     text not null check (btrim(address) <> ''),
  latitude    double precision check (latitude between -90 and 90),
  longitude   double precision check (longitude between -180 and 180),
  map_url     text check (map_url ~* '^https?://'),
  court_count integer not null default 1 check (court_count >= 1),
  notes       text not null default '',
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table public.seasons (
  id         uuid primary key default gen_random_uuid(),
  number     bigint not null unique,
  name       text not null,
  start_at   timestamptz not null,
  end_at     timestamptz not null,
  is_active  boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
-- There can never be two active seasons, whatever the code does.
create unique index seasons_one_active on public.seasons (is_active) where is_active;

create table public.season_results (
  id                  uuid primary key default gen_random_uuid(),
  season_id           uuid not null references public.seasons (id) on delete cascade,
  profile_id          uuid not null references public.profiles (id),
  final_rank_points   bigint not null,
  final_rank          text not null,
  position            bigint not null default 0,   -- 0 = unplaced
  ranked_player_count bigint not null,
  was_in_placement    boolean not null,
  recorded_at         timestamptz not null,
  unique (season_id, profile_id)
);
create index season_results_profile_idx on public.season_results (profile_id);

create table public.game_nights (
  id              uuid primary key default gen_random_uuid(),
  venue_id        uuid not null references public.venues (id),
  season_id       uuid references public.seasons (id),
  start_at        timestamptz not null,
  end_at          timestamptz not null,
  courts_in_use   integer not null default 1 check (courts_in_use >= 1),
  capacity        integer not null default 20 check (capacity > 0),
  status          text not null default 'scheduled'
                    check (status in ('scheduled', 'full', 'cancelled', 'completed')),
  notes           text not null default '',
  created_by      uuid references public.profiles (id),
  -- Kept in step by a trigger on rsvps, so members see how full a night is without being able
  -- to see who is on the list.
  confirmed_count integer not null default 0,
  waitlist_count  integer not null default 0,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  check (end_at > start_at)
);
create index game_nights_start_idx on public.game_nights (start_at);
create index game_nights_season_idx on public.game_nights (season_id, start_at);
create index game_nights_venue_idx on public.game_nights (venue_id);

create table public.rsvps (
  id            uuid primary key default gen_random_uuid(),
  game_night_id uuid not null references public.game_nights (id) on delete cascade,
  profile_id    uuid not null references public.profiles (id),
  status        text not null check (status in ('confirmed', 'waitlisted', 'cancelled', 'noShow')),
  created_at    timestamptz not null,          -- sets the waitlist order
  checked_in_at timestamptz,
  is_walk_in    boolean not null default false,
  updated_at    timestamptz not null default now(),
  unique (game_night_id, profile_id)
);
create index rsvps_profile_idx on public.rsvps (profile_id, status);

create table public.matches (
  id            uuid primary key default gen_random_uuid(),
  season_id     uuid not null references public.seasons (id),
  game_night_id uuid references public.game_nights (id) on delete set null,
  played_at     timestamptz not null,
  winning_team  text not null check (winning_team in ('A', 'B')),
  recorded_by   uuid references public.profiles (id),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index matches_season_idx on public.matches (season_id, played_at);
create index matches_night_idx on public.matches (game_night_id);

-- One player's line in a match (the app's `Game`).
create table public.games (
  id           uuid primary key default gen_random_uuid(),
  match_id     uuid not null references public.matches (id) on delete cascade,
  profile_id   uuid not null references public.profiles (id),
  team         text not null check (team in ('A', 'B')),
  points       bigint not null check (points >= 0),
  rebounds     bigint not null check (rebounds >= 0),
  assists      bigint not null check (assists >= 0),
  blocks       bigint not null check (blocks >= 0),
  steals       bigint not null check (steals >= 0),
  won          boolean not null default false,
  award        text check (award in ('MVP', 'SVP')),
  is_placement boolean not null default false,
  rp_delta     bigint not null default 0,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  unique (match_id, profile_id)
);
create index games_profile_idx on public.games (profile_id);

create table public.rank_changes (
  id         uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles (id),
  season_id  uuid references public.seasons (id),
  new_rank   text not null,
  reason     text check (reason in ('game', 'seasonReset')),   -- null = the starting rank
  changed_at timestamptz not null
);
create index rank_changes_profile_idx on public.rank_changes (profile_id, changed_at);
create index rank_changes_season_idx on public.rank_changes (season_id);

create table public.waitlist_signups (
  id         uuid primary key default gen_random_uuid(),
  email      text not null,
  name       text,
  source     text,
  created_at timestamptz not null default now()
);
create unique index waitlist_email_key on public.waitlist_signups (lower(email));

do $$
declare t text;
begin
  foreach t in array array['profiles', 'member_private', 'notification_preferences', 'device_tokens',
                           'venues', 'seasons', 'game_nights', 'rsvps', 'matches', 'games'] loop
    execute format('create trigger touch before update on public.%I
                    for each row execute function private.touch_updated_at()', t);
  end loop;
end $$;

-- Two short-lived locks used across the functions. Everything that moves RP takes the first, so
-- two scorekeepers saving at the same moment are handled one after the other. Everything that
-- touches several nights takes the second, so two such jobs can't deadlock.
create function private.lock_league() returns void language sql volatile set search_path = ''
  as $$ select pg_catalog.pg_advisory_xact_lock(7078, 1) $$;
create function private.lock_many_nights() returns void language sql volatile set search_path = ''
  as $$ select pg_catalog.pg_advisory_xact_lock(7078, 2) $$;

-- Who is calling. All of these go by the signed-in user's id, never by anything in the request.
create function private.is_member() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles where auth_user_id = auth.uid() and deleted_at is null)
$$;
create function private.is_staff() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles
                 where auth_user_id = auth.uid() and deleted_at is null and role in ('employee', 'administrator'))
$$;
create function private.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles
                 where auth_user_id = auth.uid() and deleted_at is null and role = 'administrator')
$$;

-- The caller's profile id, or a 42501 (HTTP 403) error.
create function private.require_member() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare v_id uuid;
begin
  select id into v_id from public.profiles where auth_user_id = auth.uid() and deleted_at is null;
  if v_id is null then
    raise exception using errcode = '42501', message = 'Sign in first.', hint = 'not_signed_in';
  end if;
  return v_id;
end $$;
create function private.require_staff() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare v_id uuid := private.require_member();
begin
  if not private.is_staff() then
    raise exception using errcode = '42501', message = 'Only staff can do this.', hint = 'staff_only';
  end if;
  return v_id;
end $$;
create function private.require_admin() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare v_id uuid := private.require_member();
begin
  if not private.is_admin() then
    raise exception using errcode = '42501', message = 'Only an administrator can do this.', hint = 'admin_only';
  end if;
  return v_id;
end $$;
