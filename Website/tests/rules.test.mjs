// node --test Website/tests/rules.test.mjs
// The expected numbers come from Tests/MatchScoringTests.swift.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const src = readFileSync(new URL('../src/rules.js', import.meta.url), 'utf8');
const R = new Function(`${src}; return { TIERS, tierFor, tierNamed, scoreMatch, softResetPoints };`)();
const p = (team, stats, rank = 'Rookie', placement = false) => ({ team, stats, tier: R.tierNamed(rank), placement });
const avg = (team, rank) => p(team, R.tierNamed(rank).averages, rank);
const rp = (players, winner = 'A') => R.scoreMatch(players, winner).map((o) => o.rpChange);
const zero = [0, 0, 0, 0, 0];

test('basic game', () => {
  const g = [p('A', [10, 5, 4, 1, 2]), p('A', [5, 3, 2, 0, 1]), p('B', [9, 4, 3, 0, 1]), p('B', zero)];
  assert.deepEqual(rp(g), [26, 10, -1, -25]);
  assert.deepEqual(R.scoreMatch(g, 'A').map((o) => o.award), ['MVP', null, 'SVP', null]);
});
test('only the SVP can gain in a loss, capped', () => {
  assert.deepEqual(rp([p('A', [30, 10, 8, 2, 3]), p('B', [20, 8, 6, 2, 3]), p('B', [15, 6, 5, 1, 2])]).slice(1), [5, 0]);
  assert.deepEqual(rp([p('A', [5, 3, 2, 0, 1]), p('B', [30, 10, 8, 2, 3]), p('B', zero)]), [15, 5, -25]);
});
test('SVP loses when every loser played badly', () => {
  assert.deepEqual(rp([p('A', [20, 8, 5, 1, 2]), p('B', [2, 1, 1, 0, 0]), p('B', zero)]), [32, -14, -25]);
});
test('winner gain is bounded', () => {
  assert.equal(rp([p('A', [99, 99, 99, 99, 99]), p('B', [5, 3, 2, 0, 1])])[0], 40);
});
test('average game', () => {
  assert.deepEqual(rp([avg('A', 'Rookie'), avg('A', 'Rookie'), avg('B', 'Rookie'), avg('B', 'Rookie')]), [15, 10, -7, -15]);
});
test('placement doubles', () => {
  assert.deepEqual(rp([p('A', [10, 5, 4, 1, 2], 'Rookie', true), p('B', zero, 'Rookie', true)]), [52, -34]);
});
test('MVP is judged against own tier', () => {
  assert.deepEqual(rp([p('A', [18, 9, 6, 2, 4], 'Elite'), p('A', [10, 5, 3, 1, 2]), p('B', [5, 3, 2, 0, 1])]), [10, 25, -7]);
});
test('ties go to points, then first listed', () => {
  const award = (g) => R.scoreMatch(g, 'A').map((o) => o.award);
  assert.equal(award([p('A', [5, 4, 2, 0, 1]), p('A', [6, 3, 2, 0, 1]), p('B', zero)])[1], 'MVP');
  assert.equal(award([p('A', [6, 3, 2, 0, 1]), p('A', [6, 3, 2, 0, 1]), p('B', zero)])[0], 'MVP');
});
test('underdog wins', () => {
  const S = 'Silver I', G = 'Gold III';
  assert.deepEqual(rp([avg('A', S), avg('A', S), avg('A', S), avg('B', G), avg('B', G), avg('B', G)]), [20, 15, 15, -7, -15, -15]);
  assert.deepEqual(rp([avg('A', S), avg('A', S), avg('A', G), avg('B', G), avg('B', G), avg('B', G)]), [10, 10, 15, -7, -15, -15]);
  assert.deepEqual(rp([avg('A', 'Bronze I'), avg('A', 'Bronze II'), avg('B', G), avg('B', 'Gold I')]), [25, 20, -15, -7]);
  assert.deepEqual(rp([avg('A', 'Rookie'), avg('B', 'Diamond II')]), [25, -7]);
});
test('tiers and soft reset', () => {
  assert.equal(R.TIERS.length, 14);
  assert.equal(R.tierFor(100).name, 'Rookie');
  assert.equal(R.tierFor(101).name, 'Bronze III');
  assert.equal(R.tierFor(9999).name, 'Elite');
  assert.equal(R.softResetPoints(525), 351);
  assert.equal(R.softResetPoints(120), 0);
});
test('rules.js matches the Swift tables', () => {
  const swift = readFileSync(new URL('../../RankSystem.swift', import.meta.url), 'utf8');
  const rows = [...swift.matchAll(/Tier\(name: "([^"]+)",\s*minPoints: (\d+),\s*maxPoints: (\S+),\s*averages: StatLine\(points: (\d+),\s*rebounds: (\d+), assists: (\d+), blocks: (\d+), steals: (\d+)/g)];
  assert.equal(rows.length, 14);
  rows.forEach((m, i) => {
    assert.equal(R.TIERS[i].name, m[1]);
    assert.equal(R.TIERS[i].min, +m[2]);
    if (m[3] !== 'Int64.max') assert.equal(R.TIERS[i].max, +m[3]);
    assert.deepEqual(R.TIERS[i].averages, m.slice(4, 9).map(Number));
  });
  const rules = readFileSync(new URL('../../CompetitiveRules.swift', import.meta.url), 'utf8');
  const RULES = new Function(`${src}; return RULES;`)();
  for (const [key, value] of Object.entries(RULES)) {
    assert.equal(+rules.match(new RegExp(`static let ${key}(?:: Int\\d*)? = (\\d+)`))[1], value, key);
  }
});
