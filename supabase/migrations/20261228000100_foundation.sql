-- TOTL backend, part 1: schemas, safe defaults, and the league's rule numbers.
--
-- Layout used by every migration here:
--   public   tables and functions the app or website may reach through the API
--   private  helpers the API can never reach (this schema is not exposed)

create schema if not exists private;

-- New functions are callable by nobody until a migration grants them. The first line has to be
-- global: Postgres gives EXECUTE to PUBLIC through a global default.
-- https://supabase.com/docs/guides/database/functions
alter default privileges revoke execute on functions from public;
alter default privileges in schema public revoke execute on functions from anon, authenticated;
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;

-- The one clock every rule reads. The tests replace this function to simulate time; nothing a
-- caller sends can change it.
create function private.now() returns timestamptz
language sql volatile set search_path = '' as $$ select pg_catalog.clock_timestamp() $$;

-- A rule said no. `message` is ready to show to a person; `hint` is a stable code for the app.
create function private.refuse(p_code text, p_message text) returns void
language plpgsql set search_path = '' as $$
begin
  raise exception using errcode = 'P0001', message = p_message, hint = p_code;
end $$;

create function private.touch_updated_at() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.updated_at := private.now();
  return new;
end $$;

-- Mirrors LeagueSettings.swift (plus the current waiver version from Waiver.swift). One row.
create table public.league_settings (
  id                         boolean primary key default true check (id),
  time_zone                  text     not null default 'America/Chicago',
  default_capacity           integer  not null default 20,
  default_duration           interval not null default '2 hours',
  default_start_hour         integer  not null default 19,
  default_courts_in_use      integer  not null default 1,
  min_capacity               integer  not null default 2,
  max_capacity               integer  not null default 200,
  max_duration               interval not null default '8 hours',
  show_cancelled_within      interval not null default '7 days',
  rsvp_cutoff                interval not null default '2 hours',
  rsvp_requires_competitive  boolean  not null default true,
  check_in_opens_before      interval not null default '2 hours',
  reminder_shortly_before    interval not null default '2 hours',
  no_show_penalty_threshold  integer  not null default 3,
  no_show_penalty_nights     integer  not null default 1,
  current_waiver_version     text     not null default '2026-11-draft',
  updated_at                 timestamptz not null default now()
);
insert into public.league_settings default values;
create trigger touch before update on public.league_settings
  for each row execute function private.touch_updated_at();

-- Mirrors CompetitiveRules.swift and GameStatBounds.swift. One row. bigint because Swift uses
-- Int64: both languages then divide the same way (toward zero).
create table public.competitive_rules (
  id                       boolean primary key default true check (id),
  gain_per_stat_unit       bigint not null default 2,
  loss_per_stat_unit       bigint not null default 2,
  per_stat_gain_cap        bigint not null default 15,
  per_stat_loss_cap        bigint not null default 15,
  game_gain_cap            bigint not null default 50,
  game_loss_cap            bigint not null default 20,
  max_game_loss            bigint not null default 30,
  win_bonus                bigint not null default 10,
  winner_minimum_gain      bigint not null default 3,
  mvp_bonus                bigint not null default 5,
  loss_penalty             bigint not null default 15,
  svp_loss_penalty         bigint not null default 7,
  svp_max_gain             bigint not null default 5,
  performance_divisor      bigint not null default 2 check (performance_divisor > 0),
  underdog_bonus_per_metal bigint not null default 5,
  underdog_bonus_cap       bigint not null default 10,
  season_length_months     integer not null default 3,
  placement_games          integer not null default 5,
  placement_multiplier     bigint not null default 2,
  soft_reset_tier_drop     integer not null default 3,
  max_points               bigint not null default 150,
  max_rebounds             bigint not null default 60,
  max_assists              bigint not null default 60,
  max_blocks               bigint not null default 40,
  max_steals               bigint not null default 40,
  updated_at               timestamptz not null default now()
);
insert into public.competitive_rules default values;
create trigger touch before update on public.competitive_rules
  for each row execute function private.touch_updated_at();

-- Mirrors RankSystem.tiers. metal: Rookie 0, Bronze 1, Silver 2, Gold 3, Diamond 4, Elite 5.
create table public.rank_tiers (
  idx          integer primary key,
  name         text   not null unique,
  metal        integer not null,
  min_points   bigint not null unique,
  max_points   bigint not null,
  avg_points   bigint not null,
  avg_rebounds bigint not null,
  avg_assists  bigint not null,
  avg_blocks   bigint not null,
  avg_steals   bigint not null,
  check (max_points >= min_points)
);
insert into public.rank_tiers values
  ( 0, 'Rookie',      0,   0, 100,  5, 3, 2, 0, 1),
  ( 1, 'Bronze III',  1, 101, 150,  6, 3, 2, 0, 1),
  ( 2, 'Bronze II',   1, 151, 200,  7, 4, 2, 0, 1),
  ( 3, 'Bronze I',    1, 201, 250,  8, 4, 3, 0, 1),
  ( 4, 'Silver III',  2, 251, 300,  9, 4, 3, 1, 1),
  ( 5, 'Silver II',   2, 301, 350, 10, 5, 3, 1, 2),
  ( 6, 'Silver I',    2, 351, 400, 11, 5, 3, 1, 2),
  ( 7, 'Gold III',    3, 401, 450, 12, 5, 4, 1, 2),
  ( 8, 'Gold II',     3, 451, 500, 13, 6, 4, 1, 2),
  ( 9, 'Gold I',      3, 501, 550, 14, 6, 4, 1, 2),
  (10, 'Diamond III', 4, 551, 600, 15, 7, 4, 1, 3),
  (11, 'Diamond II',  4, 601, 650, 16, 7, 5, 2, 3),
  (12, 'Diamond I',   4, 651, 700, 17, 8, 5, 2, 3),
  (13, 'Elite',       5, 701, 9223372036854775807, 18, 9, 6, 2, 4);
