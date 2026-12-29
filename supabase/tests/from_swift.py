"""Reads the rule numbers, the sample league and its expected results out of the Swift source,
and writes them as SQL. If someone retunes a rule in Swift and not here, test.sh fails."""
import re, sys
from pathlib import Path

repo, out = Path(sys.argv[1]), Path(sys.argv[2])
read = lambda p: (repo / p).read_text()
q = lambda s: "'" + str(s).replace("'", "''") + "'"
snake = lambda s: re.sub(r"([A-Z])", lambda m: "_" + m.group(1).lower(), s)

# --- rule numbers
sql = []
rules = re.findall(r"static let (\w+)(?:: \w+)? = (-?\d+)\s*$", re.sub(r"//.*", "", read("CompetitiveRules.swift")), re.M)
assert len(rules) == 20, f"CompetitiveRules.swift: expected 20 numbers, found {len(rules)}"
rules += [(n, v) for n, v in re.findall(r"static let (max\w+): Int64 = (\d+)", read("GameStatBounds.swift"))]
for name, value in rules:
    sql.append(f"select t.is((select {snake(name)}::bigint from public.competitive_rules), {value}::bigint, 'rule {name} matches Swift');")

settings = re.sub(r"//.*", "", read("LeagueSettings.swift"))
for name, expr in re.findall(r"static let (\w+): (?:TimeInterval) = ([\d* ]+)", settings):
    sql.append(f"select t.is((select extract(epoch from {snake(name)})::bigint from public.league_settings), ({expr})::bigint, 'setting {name} matches Swift');")
for name, value in re.findall(r"static let (default\w+|noShow\w+)(?:: Int16)? = (\d+)\s*$", settings, re.M):
    sql.append(f"select t.is((select {snake(name)} from public.league_settings), {value}, 'setting {name} matches Swift');")
lo, hi = re.search(r"capacityRange: ClosedRange<Int16> = (\d+)\.\.\.(\d+)", settings).groups()
sql.append(f"select t.is((select min_capacity || '-' || max_capacity from public.league_settings), '{lo}-{hi}', 'capacity range matches Swift');")
sql.append(f"select t.is((select rsvp_requires_competitive from public.league_settings), {re.search(r'rsvpRequiresCompetitive = (true|false)', settings).group(1)}, 'rsvpRequiresCompetitive matches Swift');")
sql.append(f"select t.is((select time_zone from public.league_settings), {q(re.search(r'identifier: .(America/[A-Za-z]+)', settings).group(1))}, 'time zone matches Swift');")
sql.append(f"select t.is((select current_waiver_version from public.league_settings), {q(re.search(r'currentVersion = .([^\"]+)', read('Waiver.swift')).group(1))}, 'waiver version matches Swift');")

tier = re.compile(r'Tier\(name: "([^"]+)",\s*minPoints: (\d+),\s*maxPoints: ([\w.]+),\s*averages: StatLine\(points: (\d+),\s*rebounds: (\d+), assists: (\d+), blocks: (\d+), steals: (\d+)\)')
tiers = tier.findall(read("RankSystem.swift"))
assert len(tiers) == 14, f"RankSystem.swift: expected 14 tiers, found {len(tiers)}"
for i, (name, lo, hi, *avg) in enumerate(tiers):
    hi = "9223372036854775807" if hi == "Int64.max" else hi
    want = "|".join([name, lo, hi, *avg])
    sql.append(f"select t.is((select concat_ws('|', name, min_points, max_points, avg_points, avg_rebounds, avg_assists, avg_blocks, avg_steals) from public.rank_tiers where idx = {i}), {q(want)}, 'tier {name} matches Swift');")
(out / "constants.sql").write_text("\n".join(sql) + "\n")

# --- sample league
src = read("DebugTools/SampleLeague.swift")
members = re.findall(r'^\s*\("(\w+)", "(\w+)", (\d+|nil)\)', src, re.M)
assert len(members) == 18
sql = []
for name, membership, rp in members:
    placed = rp != "nil" or membership != "Competitive"
    sql.append(f"select t.member({q(name)}, {0 if rp == 'nil' else rp}, {0 if placed else 5}, {q(membership)});")
games = {}
for row in re.findall(r"^(G\d+,.*)$", src, re.M):
    g, date, user, team, result, *stats = row.split(",")
    games.setdefault(g, []).append((date, user, team, result, *map(int, stats)))
assert len(games) == 41
order = sorted(games, key=lambda g: games[g][0][0])  # stable: oldest first, like the importer
for g in order:
    rows = games[g]
    winner = next(r[2] for r in rows if r[3] == "W")
    lines = "[" + ",".join('["%s","%s",%d,%d,%d,%d,%d]' % (r[1], r[2], *r[4:]) for r in rows) + "]"
    sql.append(f"select t.record('{lines}', '{winner}', '{rows[0][0]} America/Chicago');")
(out / "sample.sql").write_text("\n".join(sql) + "\n")

expected = re.findall(r'rp\("(\w+)"\)\.0, (\d+)', read("Tests/SampleLeagueTests.swift"))
assert len(expected) >= 6
(out / "sample_expected.sql").write_text("\n".join(
    f"select t.is(t.rp({q(n)}), {v}::bigint, 'sample league: {n} ends at {v} RP, as SampleLeagueTests.swift says');" for n, v in expected) + "\n")
