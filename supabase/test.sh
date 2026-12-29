#!/usr/bin/env bash
# Tests the whole backend on a throwaway local Postgres. Nothing leaves this computer and no
# account is needed. Usage: supabase/test.sh        (exit code 0 = everything passed)
# Needs Postgres 15 or newer, python3, and Node 22.6+ for the push sender's tests.
# Set PG_BIN if Postgres isn't found. KEEP=1 leaves the work folder behind for debugging.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"

if [[ -z "${PG_BIN:-}" ]]; then
  for d in /usr/lib/postgresql/*/bin /opt/homebrew/opt/postgresql@*/bin /usr/local/opt/postgresql@*/bin /Applications/Postgres.app/Contents/Versions/latest/bin; do
    if [[ -x "$d/initdb" ]]; then PG_BIN="$d"; fi
  done
fi
[[ -n "${PG_BIN:-}" ]] || { echo "Postgres not found. On a Mac: brew install postgresql@17"; exit 2; }
export PG_BIN

# Expected numbers are read from the Swift source at test time, so the two can't drift apart.
if [[ -z "${TOTL_WORK:-}" ]]; then
  TOTL_WORK="$(mktemp -d "${TMPDIR:-/tmp}/totl.XXXXXX")"
  export TOTL_WORK
  if [[ -n "${KEEP:-}" ]]; then echo "work folder: $TOTL_WORK"; else trap 'rm -rf "${TOTL_WORK:?}"' EXIT; fi
  cp -R "$here" "$TOTL_WORK/supabase"
  mkdir -p "$TOTL_WORK/gen"
  python3 "$here/tests/from_swift.py" "$here/.." "$TOTL_WORK/gen"
  if [[ "$(id -u)" == 0 ]]; then   # Postgres refuses to run as root
    chown -R postgres "$TOTL_WORK"
    runuser -u postgres -- env TOTL_WORK="$TOTL_WORK" PG_BIN="$PG_BIN" PATH="$PATH" HOME="$TOTL_WORK" bash "$TOTL_WORK/supabase/test.sh"
  else
    bash "$TOTL_WORK/supabase/test.sh"
  fi
  exit
fi

cd "$here"
export PGHOST="$TOTL_WORK/sock" PGPORT=$((20000 + RANDOM % 20000)) PGDATABASE=totl PGUSER=supabase_admin PGOPTIONS="-c client_min_messages=warning"
mkdir -p "$PGHOST"
"$PG_BIN/initdb" -D "$TOTL_WORK/data" -U supabase_admin -A trust -E UTF8 --locale=C >/dev/null
stop() { "$PG_BIN/pg_ctl" -D "$TOTL_WORK/data" -m immediate stop >/dev/null 2>&1 || true; }
trap stop EXIT
"$PG_BIN/pg_ctl" -D "$TOTL_WORK/data" -w -l "$TOTL_WORK/log" \
  -o "-k $PGHOST -p $PGPORT -c listen_addresses='' -c fsync=off -c max_connections=120 -c deadlock_timeout=200ms" start >/dev/null
export PSQL="$PG_BIN/psql -X -q -v ON_ERROR_STOP=1"

$PG_BIN/createdb -O supabase_admin totl
$PSQL -f tests/00_supabase_stub.sql
echo "$("$PG_BIN/postgres" --version)"
for f in migrations/*.sql; do
  PGUSER=postgres $PSQL -1 -f "$f"
done
echo "migrations: $(ls migrations/*.sql | wc -l | tr -d ' ') applied to a fresh database (as a non-superuser, like Supabase)"
$PSQL -f tests/01_harness.sql

broken=0
run() {
  local name; name="$(basename "$1")"
  if ! PGOPTIONS="$PGOPTIONS -c t.file=$name" "${@:2}" >"$TOTL_WORK/out" 2>&1; then broken=1; echo "BROKEN  $name"; fi
  grep -vE '^\s*$' "$TOTL_WORK/out" | head -40 || true
}
for f in tests/[1-9]*.sql; do run "$f" $PSQL -o /dev/null -f "$f"; done
export TOTL_GEN="$TOTL_WORK/gen"
run parity_fuzz.py python3 tests/parity_fuzz.py
run concurrency.sh bash tests/concurrency.sh

echo
$PSQL -A -F ' ' -t -c "select rpad(file, 28), lpad(count(*) filter (where ok)::text, 4) || ' passed', count(*) filter (where not ok) || ' failed' from t.results group by file order by min(n)"
$PSQL -A -t -c "select 'FAILED  ' || file || ': ' || name || coalesce('  [' || detail || ']', '') from t.results where not ok order by n"
read -r passed failed < <($PSQL -A -F ' ' -t -c "select count(*) filter (where ok), count(*) filter (where not ok) from t.results")

if command -v node >/dev/null && node --experimental-strip-types -e '' 2>/dev/null; then
  if node --no-warnings --experimental-strip-types --test --test-reporter=tap tests/apns.test.mjs >"$TOTL_WORK/out" 2>&1; then :; else broken=1; cat "$TOTL_WORK/out"; fi
  n=$(sed -n 's/^# pass //p' "$TOTL_WORK/out"); m=$(sed -n 's/^# fail //p' "$TOTL_WORK/out")
  echo "apns.test.mjs                 ${n:-0} passed ${m:-0} failed"
  passed=$((passed + ${n:-0})); failed=$((failed + ${m:-0}))
else
  echo "SKIPPED apns.test.mjs (needs Node 22.6 or newer)"
fi
echo
echo "TOTAL: $passed passed, $failed failed$([[ $broken == 0 ]] || echo ', and at least one test file stopped early')"
[[ $failed == 0 && $broken == 0 && $passed -gt 0 ]]
