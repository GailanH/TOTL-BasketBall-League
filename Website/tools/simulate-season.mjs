// Makes the invented standings in src/data.js, so every sample record, average and RP total
// follows from games scored with the real rules. Run: node Website/tools/simulate-season.mjs
import { readFileSync } from 'node:fs';
const src = readFileSync(new URL('../src/rules.js', import.meta.url), 'utf8');
const { TIERS, tierFor, scoreMatch, softResetPoints } =
  new Function(`${src}; return { TIERS, tierFor, scoreMatch, softResetPoints };`)();

let seed = Number(process.argv[2] || 11);
const rnd = () => { seed = (seed + 0x6d2b79f5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
const gauss = () => Math.sqrt(-2 * Math.log(1 - rnd())) * Math.cos(2 * Math.PI * rnd());

// Invented names. skill = the tier index they play like.
const roster = [
  ['Marlow T.', 14.5], ['Odessa R.', 13], ['Keyon B.', 12.2], ['Bexley M.', 11], ['Tavi G.', 10.4],
  ['Rocco D.', 9.6], ['Junie P.', 9], ['Cassius W.', 8.2], ['Ines V.', 7.4], ['Dorian K.', 6.6],
  ['Paloma S.', 6], ['Thatcher L.', 5.2], ['Wren A.', 4.4], ['Santos J.', 3.6], ['Lennox H.', 2.6],
  ['Imara C.', 1.8], ['Beckett N.', 1], ['Zadie F.', 0.2],
].map(([name, skill]) => ({ name, skill, rp: 0, bias: [0, 1, 2, 3, 4].map(() => gauss() * 0.14) }));

function line(p) {
  const s = Math.max(0, Math.min(13, p.skill)), a = TIERS[Math.floor(s)].averages, b = TIERS[Math.ceil(s)].averages;
  const extra = p.skill > 13 ? 1.12 : 1, form = 1 + gauss() * 0.16;
  return a.map((v, i) => Math.max(0, Math.round((v + (b[i] - v) * (s % 1)) * extra * form * (1 + p.bias[i]) + gauss() * [2.4, 1.3, 1.1, 0.6, 0.8][i])));
}
function season(players, nights, gamesPerNight) {
  for (const p of players) Object.assign(p, { start: p.rp, left: 5, log: [], w: 0, l: 0, mvp: 0, svp: 0, nights: 0, tot: [0, 0, 0, 0, 0] });
  for (let n = 0; n < nights; n++) {
    const here = players.filter(() => rnd() < 0.88);
    here.forEach((p) => p.nights++);
    for (let g = 0; g < gamesPerNight; g++) {
      const pool = here.map((p) => [p, p.rp + gauss() * 60]).sort((a, b) => b[1] - a[1]).map(([p]) => p);
      for (let i = 0; i + 6 <= pool.length; i += 6) {
        const six = pool.slice(i, i + 6).map((p, k) => ({ p, team: 'ABBAAB'[k], stats: line(p), tier: tierFor(p.rp), placement: p.left > 0 }));
        const form = (t) => six.filter((x) => x.team === t).reduce((s, x) => s + x.stats[0] + 1.2 * x.stats[1] + 1.5 * x.stats[2], 0);
        const winner = form('A') + gauss() * 4 >= form('B') ? 'A' : 'B';
        scoreMatch(six, winner).forEach((o, k) => {
          const { p, stats } = six[k];
          const after = Math.max(0, p.rp + o.rpChange);
          p.log.push(after - p.rp); p.rp = after;
          o.won ? p.w++ : p.l++;
          if (o.award === 'MVP') p.mvp++;
          if (o.award === 'SVP') p.svp++;
          if (p.left) p.left--;
          stats.forEach((v, s) => { p.tot[s] += v; });
        });
      }
    }
  }
  return players.filter((p) => !p.left).sort((a, b) => b.rp - a.rp || a.name.localeCompare(b.name)).map((p) => ({
    name: p.name, rankPoints: p.rp, startPoints: p.start, wins: p.w, losses: p.l, mvp: p.mvp, svp: p.svp, nights: p.nights,
    averages: p.tot.map((t) => +(t / p.log.length).toFixed(1)), changes: p.log,
  }));
}
const show = (rows) => rows.map((r) => `        ${JSON.stringify(r)},`).join('\n');
const s1 = season(roster, 12, 4);
roster.forEach((p) => { p.rp = softResetPoints(p.rp); });
const s2 = season(roster, 7, 4);
if (process.argv[3]) for (const s of [s1, s2]) console.log(s.map((r) => `${r.name} ${r.startPoints}>${r.rankPoints} ${tierFor(r.rankPoints).name} ${r.wins}-${r.losses}`).join('\n') + '\n');
else console.log(`// Season 2\n${show(s2)}\n// Season 1\n${show(s1)}`);
