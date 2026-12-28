"""A second, independent port of the Swift scoring and recorder rules, in Python, run against the
database on random leagues: thousands of games with edits and deletes, compared after every step.
It can't replace running the Swift code itself, but both would have to be wrong the same way."""
import json, os, random, subprocess
random.seed(20261228)

TIERS = [("Rookie",0,100,(5,3,2,0,1)),("Bronze III",101,150,(6,3,2,0,1)),("Bronze II",151,200,(7,4,2,0,1)),("Bronze I",201,250,(8,4,3,0,1)),
 ("Silver III",251,300,(9,4,3,1,1)),("Silver II",301,350,(10,5,3,1,2)),("Silver I",351,400,(11,5,3,1,2)),("Gold III",401,450,(12,5,4,1,2)),
 ("Gold II",451,500,(13,6,4,1,2)),("Gold I",501,550,(14,6,4,1,2)),("Diamond III",551,600,(15,7,4,1,3)),("Diamond II",601,650,(16,7,5,2,3)),
 ("Diamond I",651,700,(17,8,5,2,3)),("Elite",701,2**63-1,(18,9,6,2,4))]
METALS = ["Rookie","Bronze","Silver","Gold","Diamond","Elite"]
UNRANKED = ("Unranked", None, None, (0,0,0,0,0))   # below 0, only while a game is being re-scored
tier = lambda rp: next((t for t in TIERS if t[1] <= rp <= t[2]), UNRANKED)
metal = lambda name: METALS.index(name.split(" ")[0])
trunc = lambda a, b: int(a / b)          # Swift: toward zero

def performance(stats, avg):
    total = 0
    for v, a in zip(stats, avg):
        d = v - a
        total += min(d * 2, 15) if d > 0 else max(d * 2, -15) if d < 0 else 0
    return total

def score(lines, winner):                # lines: (team, stats, tier, placement)
    perf = [performance(s, t[3]) for _, s, t, _ in lines]
    def best(team):
        top = None
        for i, l in enumerate(lines):
            if l[0] == team and (top is None or (perf[i], l[1][0]) > (perf[top], lines[top][1][0])): top = i
        return top
    mvp, svp = best(winner), best("B" if winner == "A" else "A")
    known = [l for l in lines if l[2] is not UNRANKED]
    wins = [metal(l[2][0]) for l in known if l[0] == winner]; losses = [metal(l[2][0]) for l in known if l[0] != winner]
    bonus = min(max(0, min(losses) - max(wins)) * 5, 10) if wins and losses else 0
    out = []
    for i, (team, _, _, placement) in enumerate(lines):
        part, award = trunc(min(max(perf[i], -20), 50), 2), None
        if team == winner:
            change = max(10 + part, 3)
            if i == mvp: award = "MVP"; change += 5
            change = min(change + bonus, 50)
        elif i == svp: award = "SVP"; change = min(-7 + part, 5)
        else: change = min(-15 + part, 0)
        change = max(change, -30)
        out.append((team == winner, award, change * 2 if placement else change))
    return out

class League:
    def __init__(self, _names): self.rp, self.left, self.matches = {}, {}, {}
    def scored(self, m):
        lines = sorted(m["lines"], key=lambda l: l["name"].encode())
        return list(zip(lines, score([(l["team"], l["stats"], tier(self.rp[l["name"]]), l["placement"]) for l in lines], m["winner"])))
    def apply(self, m, before={}):       # before: name -> (scored change, stored change)
        for l, (won, award, change) in self.scored(m):
            if l["name"] in before and before[l["name"]][0] == change: change = before[l["name"]][1]
            old = self.rp[l["name"]]; new = max(0, old + change)
            self.rp[l["name"]] = new; l.update(won=won, award=award, delta=new - old)
            if l["placement"]: self.left[l["name"]] = max(0, self.left[l["name"]] - 1)
    def unapply(self, m):
        for l in m["lines"]:
            self.rp[l["name"]] -= l["delta"]
            if l["placement"]: self.left[l["name"]] = min(5, self.left[l["name"]] + 1)

def stats():
    kind = random.random() * (.3 if low else 1)   # half the leagues are full of bad games near 0 RP
    if kind < .1: return [0] * 5
    if kind < .15: return [random.randint(0, 150), random.randint(0, 60), random.randint(0, 60), random.randint(0, 40), random.randint(0, 40)]
    return [random.randint(0, 28), random.randint(0, 14), random.randint(0, 9), random.randint(0, 4), random.randint(0, 6)]

sql, checks, steps = ["select t.reset();"], 0, dict(record=0, edit=0, delete=0, below=0)
low = False
for round_no in range(12):
    low = round_no % 2 == 1
    names = [random.choice("aAbBzZ_19") + random.choice("aAzZ_09") + f"{chr(97 + i)}{round_no}" for i in range(14)]
    lg = League(names)
    sql.append("select t.reset();")
    for n in names:
        lg.rp[n] = random.choice([0, 0, 10, 25] if low else [0, 0, 5, 20, 40, 90, 101, 260, 330, 450, 560, 690, 760]); lg.left[n] = random.choice([0, 0, 0, 5, 2])
        sql.append(f"select t.member('{n}', {lg.rp[n]}, {lg.left[n]});")
    order = []
    for step in range(110):
        roll = random.random()
        if roll < .72 or not order:
            size = random.choice([(1,1),(2,2),(3,3),(3,2),(5,5)])
            picked = random.sample(names, sum(size)); key = f"m{step}"
            shared = stats()             # sometimes everyone has the same line, to exercise ties
            tie = random.random() < .15
            m = dict(winner=random.choice("AB"), lines=[dict(name=n, team="A" if i < size[0] else "B", stats=list(shared) if tie else stats(), placement=lg.left[n] > 0) for i, n in enumerate(picked)])
            lg.apply(m); lg.matches[key] = m; order.append(key); steps["record"] += 1
            payload = json.dumps([[l["name"], l["team"], *l["stats"]] for l in m["lines"]])
            sql.append(f"select t.record('{payload}', '{m['winner']}') as {key} \\gset")
        else:
            key = random.choice(order[-6:]) if random.random() < (.3 if low else .8) else random.choice(order)
            m = lg.matches[key]; line = random.choice(m["lines"])
            lg.unapply(m)
            steps["below"] += min(lg.rp.values()) < 0
            if roll < .9:
                before = {l["name"]: (o[2], l["delta"]) for l, o in lg.scored(m)}
                if random.random() < .75: line["stats"] = stats()   # otherwise re-saved unchanged
                lg.apply(m, before); steps["edit"] += 1
                sql.append(f"select t.act('ref', format('select public.update_game_stats(%L,{','.join(map(str, line['stats']))})', (t.game(:'{key}','{line['name']}')).id)) \\g /dev/null")
            else:
                m["lines"].remove(line); steps["delete"] += 1
                if len({l["team"] for l in m["lines"]}) == 2: lg.apply(m)
                else: order.remove(key); del lg.matches[key]
                for n in names: lg.rp[n] = max(0, lg.rp[n])
                sql.append(f"select t.act('ref', format('select public.delete_game(%L)', (t.game(:'{key}','{line['name']}')).id)) \\g /dev/null")
        want = " ".join(f"{n}={lg.rp[n]}/{lg.left[n]}" for n in sorted(names, key=str.encode))
        sql.append(f"""select t.ok(got = '{want}', 'league {round_no} step {step}', got) from (select string_agg(username || '=' || rank_points || '/' || placement_games_remaining, ' ' order by username collate "C") got from public.profiles where role = 'player') q;""")
        checks += 1
    want = " ".join(sorted(f"{l['name']}:{l['delta']}:{l['award'] or '-'}" for m in lg.matches.values() for l in m["lines"]))
    sql.append(f"select t.ok(got = '{want}', 'league {round_no}: every line''s RP change and award') from (select string_agg(x, ' ' order by x collate \"C\") got from (select p.username || ':' || g.rp_delta || ':' || coalesce(g.award, '-') x from public.games g join public.profiles p on p.id = g.profile_id) a) q;")

subprocess.run(os.environ["PSQL"].split() + ["-o", "/dev/null"], input="\n".join(sql), text=True, check=True)
print(f"parity fuzz: {steps['record']} random games, {steps['edit']} edits, {steps['delete']} deletes ({steps['below']} passing below 0 RP mid-way) compared with an independent Python port")
