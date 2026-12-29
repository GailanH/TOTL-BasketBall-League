/*
 * The ranked rules, ported 1:1 from the iOS app. Do not tune numbers here:
 * change CompetitiveRules.swift / RankSystem.swift / MatchScoring.swift first, then copy.
 * tests/rules.test.mjs runs the same cases as Tests/MatchScoringTests.swift.
 */
const RULES = {
  gainPerStatUnit: 2, lossPerStatUnit: 2, perStatGainCap: 15, perStatLossCap: 15,
  gameGainCap: 50, gameLossCap: 20, maxGameLoss: 30,
  winBonus: 10, winnerMinimumGain: 3, mvpBonus: 5,
  lossPenalty: 15, svpLossPenalty: 7, svpMaxGain: 5, performanceDivisor: 2,
  underdogBonusPerMetal: 5, underdogBonusCap: 10,
  placementGames: 5, placementMultiplier: 2, softResetTierDrop: 3,
};

const STATS = [
  { key: 'points', label: 'Points', short: 'PTS', max: 150 },
  { key: 'rebounds', label: 'Rebounds', short: 'REB', max: 60 },
  { key: 'assists', label: 'Assists', short: 'AST', max: 60 },
  { key: 'blocks', label: 'Blocks', short: 'BLK', max: 40 },
  { key: 'steals', label: 'Steals', short: 'STL', max: 40 },
];

// name, lowest RP, highest RP (inclusive), averages in STATS order.
const TIERS = [
  ['Rookie', 0, 100, [5, 3, 2, 0, 1]],
  ['Bronze III', 101, 150, [6, 3, 2, 0, 1]],
  ['Bronze II', 151, 200, [7, 4, 2, 0, 1]],
  ['Bronze I', 201, 250, [8, 4, 3, 0, 1]],
  ['Silver III', 251, 300, [9, 4, 3, 1, 1]],
  ['Silver II', 301, 350, [10, 5, 3, 1, 2]],
  ['Silver I', 351, 400, [11, 5, 3, 1, 2]],
  ['Gold III', 401, 450, [12, 5, 4, 1, 2]],
  ['Gold II', 451, 500, [13, 6, 4, 1, 2]],
  ['Gold I', 501, 550, [14, 6, 4, 1, 2]],
  ['Diamond III', 551, 600, [15, 7, 4, 1, 3]],
  ['Diamond II', 601, 650, [16, 7, 5, 2, 3]],
  ['Diamond I', 651, 700, [17, 8, 5, 2, 3]],
  ['Elite', 701, Infinity, [18, 9, 6, 2, 4]],
].map(([name, min, max, averages], index) => ({ name, min, max, averages, index, metal: name.split(' ')[0] }));

const METALS = ['Rookie', 'Bronze', 'Silver', 'Gold', 'Diamond', 'Elite'];

const clamp = (v, lo, hi) => Math.min(Math.max(v, lo), hi);
const tierFor = (rp) => TIERS.find((t) => rp >= t.min && rp <= t.max);
const tierNamed = (name) => TIERS.find((t) => t.name === name);

function statScore(value, average) {
  const d = value - average;
  if (d > 0) return Math.min(d * RULES.gainPerStatUnit, RULES.perStatGainCap);
  if (d < 0) return Math.max(d * RULES.lossPerStatUnit, -RULES.perStatLossCap);
  return 0;
}
/** stats is an array in STATS order. No per-game cap: this is what picks MVP and SVP. */
const performanceScore = (stats, tier) => stats.reduce((sum, v, i) => sum + statScore(v, tier.averages[i]), 0);
const baseRP = (stats, tier) => clamp(performanceScore(stats, tier), -RULES.gameLossCap, RULES.gameGainCap);
const underdogBonus = (gap) => Math.min(gap * RULES.underdogBonusPerMetal, RULES.underdogBonusCap);

/** One player's change, before the 0 RP floor. `best` = best line on their team (MVP or SVP). */
function rpChange({ stats, tier, won, best, underdog = 0, placement = false }) {
  const statPart = Math.trunc(baseRP(stats, tier) / RULES.performanceDivisor);
  let change;
  if (won) {
    change = Math.max(RULES.winBonus + statPart, RULES.winnerMinimumGain);
    if (best) change += RULES.mvpBonus;
    change = Math.min(change + underdog, RULES.gameGainCap);
  } else if (best) {
    change = Math.min(-RULES.svpLossPenalty + statPart, RULES.svpMaxGain);
  } else {
    change = Math.min(-RULES.lossPenalty + statPart, 0);
  }
  change = Math.max(change, -RULES.maxGameLoss);
  return placement ? change * RULES.placementMultiplier : change;
}

/** Whole game. players: [{ team, stats, tier, placement }] */
function scoreMatch(players, winner) {
  const perf = players.map((p) => performanceScore(p.stats, p.tier));
  const bestOn = (test) => players.reduce((best, p, i) => {
    if (!test(p)) return best;
    if (best < 0 || perf[i] > perf[best]) return i;
    if (perf[i] === perf[best] && p.stats[0] > players[best].stats[0]) return i;
    return best;
  }, -1);
  const mvp = bestOn((p) => p.team === winner);
  const svp = bestOn((p) => p.team !== winner);
  const metal = (p) => METALS.indexOf(p.tier.metal);
  const high = Math.max(...players.filter((p) => p.team === winner).map(metal));
  const low = Math.min(...players.filter((p) => p.team !== winner).map(metal));
  const bonus = underdogBonus(Math.max(0, low - high));
  return players.map((p, i) => {
    const won = p.team === winner;
    const best = i === mvp || i === svp;
    return {
      won, award: i === mvp ? 'MVP' : i === svp ? 'SVP' : null,
      rpChange: rpChange({ stats: p.stats, tier: p.tier, won, best, underdog: won ? bonus : 0, placement: p.placement }),
    };
  });
}

const softResetPoints = (rp) => TIERS[Math.max(0, tierFor(rp).index - RULES.softResetTierDrop)].min;
