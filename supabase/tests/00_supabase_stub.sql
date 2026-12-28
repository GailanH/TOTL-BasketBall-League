-- TEST ONLY. A stand-in for the parts of a Supabase project the migrations rely on, so they can
-- run on plain Postgres. Run as the cluster superuser. It copies Supabase's risky defaults on
-- purpose (every new table and function open to anon), so the tests prove our own lock-down.
create role anon nologin noinherit;
create role authenticated nologin noinherit;
create role service_role nologin noinherit bypassrls;
create role authenticator login noinherit;
grant anon, authenticated, service_role to authenticator;
create role supabase_auth_admin nologin noinherit;
-- Like Supabase: the role that owns our tables is NOT a superuser, but skips row security.
create role postgres login nosuperuser createdb createrole bypassrls;
grant anon, authenticated, service_role, supabase_auth_admin to postgres with inherit false;
alter database totl owner to postgres;
grant all on schema public to postgres, anon, authenticated, service_role;
alter default privileges for role postgres in schema public grant all on tables    to anon, authenticated, service_role;
alter default privileges for role postgres in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges for role postgres in schema public grant all on sequences to anon, authenticated, service_role;

create schema auth authorization supabase_auth_admin;
create table auth.users (
  id uuid primary key default gen_random_uuid(), email text, encrypted_password text,
  raw_app_meta_data jsonb, raw_user_meta_data jsonb, created_at timestamptz default now()
);
create unique index on auth.users (lower(email));
alter table auth.users owner to supabase_auth_admin;
grant usage on schema auth to postgres, anon, authenticated, service_role;
grant all on auth.users to postgres;
create function auth.uid() returns uuid language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''),
                  nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid
$$;

create schema realtime;
create table realtime.messages (id bigint generated always as identity, topic text, extension text, event text, payload jsonb, private boolean);
alter table realtime.messages enable row level security;
alter table realtime.messages owner to postgres;   -- Supabase lets postgres add policies here
create function realtime.topic() returns text language sql stable as $$ select nullif(current_setting('realtime.topic', true), '') $$;
create function realtime.send(payload jsonb, event text, topic text, private boolean default true) returns void
language sql security definer as $$
  insert into realtime.messages (topic, extension, event, payload, private) values ($3, 'broadcast', $2, $1, $4) $$;
grant usage on schema realtime to postgres, anon, authenticated, service_role;
grant select, insert on realtime.messages to anon, authenticated, service_role;
