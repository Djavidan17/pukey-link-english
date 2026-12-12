import test from 'node:test';
import assert from 'node:assert/strict';
import { config, Match } from '../engine.mjs';
import { createLinkServer } from '../server.mjs';

function fixture(settings = {}, count = 4) {
  let seed = 8242;
  const match = new Match(settings, max => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed % max;
  });
  for (let i = 0; i < count; i++) match.addPlayer(String(i), 'player ' + i);
  match.act('0', { type: 'start' });
  return match;
}
function rolls(match) {
  for (let i = 0; match.phase === 'dice' && i < 30; i++) {
    for (const id of [...match.dice.candidates]) {
      if (match.phase !== 'dice') break;
      if (!Object.hasOwn(match.dice.results, id)) match.act(id, { type: 'roll' });
    }
  }
  assert.notEqual(match.phase, 'dice');
}
function firstRound(match) {
  rolls(match);
  if (match.phase === 'souls') {
    for (const { id } of match.living()) {
      if (match.view(id).local.soulOptions) match.act(id, { type: 'choose-soul', choice: 0 });
    }
  }
  match.act(match.active, { type: 'direction', direction: 1 });
  return [...match.roundOrder];
}
function selectAll(match) {
  while (match.phase === 'act') {
    const player = match.player(match.active);
    while (player.overflow) match.act(player.id, { type: 'discard', card: player.hand.at(-1).uid });
    match.act(match.active, { type: 'select', cup: match.available()[0].id });
  }
}

test('Fam favor is available only while three or more party players remain', () => {
  const omit = config.partyRulePool.filter(rule => rule !== 'favor');
  for (const speed of ['normal', 'fast']) {
    const two = fixture({ speed }, 2);
    assert.ok(!two.chooseRules(omit).includes('favor'));
    const four = fixture({ speed }, 4);
    assert.deepEqual(four.chooseRules(omit), ['favor']);
    four.disconnect('3');
    assert.deepEqual(four.chooseRules(omit), ['favor']);
    four.disconnect('2');
    assert.ok(!four.chooseRules(omit).includes('favor'));
  }
});

test('targeted Fam rules expose one shared mark during actions only', () => {
  for (const rule of ['asta', 'decree', 'last', 'favor', 'double', 'limit']) {
    const match = fixture({}, 3);
    match.chooseRules = () => [rule];
    firstRound(match);
    const expected = ['asta', 'decree', 'last', 'favor'].includes(rule) ? match.anchor : undefined;
    for (const player of match.players) assert.equal(match.view(player.id).ruleTarget, expected);
    match.cups.forEach(cup => Object.assign(cup, { abv: 1 }));
    selectAll(match);
    assert.equal(match.phase, 'result');
    assert.equal(match.view('0').ruleTarget, undefined);
    match.beginRound(['0'], 'penalty');
    assert.equal(match.view('0').ruleTarget, undefined);
  }
});

test('the restriction card describes the shared type at each viewer’s level even without that card in hand', () => {
  const match = fixture({}, 2);
  match.chooseRules = () => ['limit'];
  match.randomCard = () => match.card('check');
  firstRound(match);
  match.player('0').hand = [];
  match.player('0').intox = 13;
  const first = match.view('0');
  const second = match.view('1');
  assert.deepEqual(first.local.cards, []);
  assert.equal(first.local.limitedCard.id, 'check');
  assert.equal(first.local.limitedCard.level, 1);
  assert.equal(first.local.limitedCard.required, 13);
  assert.match(first.local.limitedCard.details, /30%/);
  assert.equal(second.local.limitedCard.id, 'check');
  assert.equal(second.local.limitedCard.level, -1);
  assert.equal(second.local.limitedCard.required, 1);
  match.beginRound(['0'], 'penalty');
  assert.equal(match.view('0').local.limitedCard, undefined);
});

test('opening soul picks are private, stack once per drink, and boost the shared pool throughout the match', () => {
  const match = fixture({}, 4);
  for (const { id } of match.players) assert.equal(match.view(id).local.soulOptions, undefined);
  for (const choice of [0, 1]) assert.throws(() => match.act('0', { type: 'choose-soul', choice }), /候选/);
  const random = match.rng;
  const points = [5, 5, 2, 1, 0, 3];
  match.rng = () => points.shift();
  for (const { id } of match.players) match.act(id, { type: 'roll' });
  assert.equal(match.phase, 'dice');
  assert.deepEqual(match.dice.candidates, ['0', '1']);
  assert.equal(match.view('0').local.soulOptions, undefined);
  assert.throws(() => match.act('0', { type: 'choose-soul', choice: 0 }), /候选/);
  rolls(match);
  match.rng = random;
  assert.equal(match.phase, 'souls');
  assert.equal(match.dice.leader, '1');
  const offers = match.players.flatMap(({ id }) => {
    const state = match.view(id);
    const choices = state.local.soulOptions;
    assert.equal(choices.length, 3);
    assert.equal(new Set(choices.map(soul => soul.key)).size, 3);
    assert.ok(state.players.every(player => player.soulOptions === undefined));
    return choices.map((soul, index) => ({ id, soul, choice: index + 1 }));
  });
  const first = offers.find(entry => offers.some(other => other.id !== entry.id && other.soul.key === entry.soul.key));
  const second = offers.find(entry => entry.id !== first.id && entry.soul.key === first.soul.key);
  assert.throws(() => match.act(first.id, { type: 'roll' }), /轮到/);
  assert.throws(() => match.act(first.id, { type: 'choose-soul', choice: 4 }), /候选/);
  match.act(first.id, { type: 'choose-soul', choice: first.choice });
  assert.equal(match.act(first.id, { type: 'choose-soul', choice: first.choice }), false);
  assert.throws(() => match.act(first.id, { type: 'choose-soul', choice: first.choice % 3 + 1 }), /已经完成/);
  match.act(second.id, { type: 'choose-soul', choice: second.choice });
  assert.deepEqual(match.view(second.id).activeSouls, [first.soul]);
  const choicesSeen = match.view(second.id).players;
  assert.equal(choicesSeen.find(player => player.id === first.id).soulKey, first.soul.key);
  assert.equal(choicesSeen.find(player => player.id === second.id).soulKey, first.soul.key);
  assert.equal(match.view(first.id).local.soulOptions, undefined);
  assert.equal(match.phase, 'souls');
  assert.equal(match.round, 0);
  assert.throws(() => match.act(match.dice.leader, { type: 'direction', direction: 1 }), /轮到/);
  const skipped = match.players.filter(({ id }) => id !== first.id && id !== second.id);
  for (const { id } of skipped) {
    match.act(id, { type: 'choose-soul', choice: 0 });
    assert.equal(match.act(id, { type: 'choose-soul', choice: 0 }), false);
    assert.equal(match.view(id).local.soulOptions, undefined);
    assert.equal(match.view(id).players.find(player => player.id === id).soulKey, undefined);
  }
  assert.equal(match.phase, 'direction');
  assert.equal(match.active, '1');
  match.act(match.active, { type: 'direction', direction: 1 });
  const boosts = match.view(first.id).activeSouls;
  for (const { id } of match.players) assert.deepEqual(match.view(id).activeSouls, boosts);
  const baseWeight = Object.values(config.drinks).reduce((total, drink) => total + drink.weight, 0);
  const expectedWeight = baseWeight + boosts.reduce((total, { key }) => total + config.drinks[key].weight, 0);
  for (const kind of ['penalty', 'normal']) {
    const limits = [];
    match.rng = max => { limits.push(max); return 0; };
    match.beginRound(match.order, kind);
    match.rules = [];
    limits.length = 0;
    match.makeCups();
    assert.deepEqual(limits.slice(0, 7), Array(7).fill(expectedWeight));
  }
  assert.throws(() => match.act(first.id, { type: 'choose-soul', choice: first.choice % 3 + 1 }), /候选/);

  const duel = fixture({ mode: 'duel' }, 2);
  assert.equal(duel.view('0').local.soulOptions, undefined);
  assert.deepEqual(duel.view('0').activeSouls, []);
});

test('all seats may skip opening souls and a vacant seat does not block the game', () => {
  const match = fixture({}, 3);
  const scores = [1, 5, 0, 1, 4];
  const random = match.rng;
  match.rng = () => scores.shift();
  rolls(match);
  assert.equal(match.dice.leader, '1');
  match.act('0', { type: 'choose-soul', choice: 0 });
  match.disconnect('1');
  assert.equal(match.phase, 'dice');
  rolls(match);
  match.rng = random;
  assert.equal(match.phase, 'souls');
  assert.equal(match.view('0').local.soulOptions, undefined);
  assert.equal(match.view('2').local.soulOptions.length, 3);
  match.act('2', { type: 'choose-soul', choice: 0 });
  assert.deepEqual(match.view('0').activeSouls, []);
  assert.ok(match.view('0').players.every(player => player.soulKey === undefined));
  assert.equal(match.phase, 'direction');
  match.act(match.active, { type: 'direction', direction: -1 });
  assert.equal(match.phase, 'act');
  assert.equal(match.round, 1);
});

test('party double and triple scale the offered drinks and drinks replaced by a card', () => {
  const match = fixture({ cap: 94 }, 2);
  const [id] = firstRound(match);
  const player = match.player(id);
  match.limitedCard = null;
  for (const [rule, multiplier] of [['double', 2], ['triple', 3]]) {
    match.rules = [rule];
    match.rng = max => Math.min(33, max - 1);
    match.makeCups();
    assert.ok(match.view(id).offer.every(drink => drink.abv === 5 * multiplier));
    const card = match.card('heaven');
    player.hand = [card];
    player.intox = 2;
    match.rng = () => 0;
    match.act(id, { type: 'play', card: card.uid, cup: 1 });
    assert.equal(match.cups[0].abv, -3 * multiplier);
    assert.equal(player.intox, 2);
  }
  assert.equal(match.coins, 0);
});

test('party trick tax uses the rank at play time, charges only valid plays and syncs the new intoxication', () => {
  assert.ok(config.partyRulePool.includes('tax'));
  const match = fixture({ cap: 94 });
  const [id, other] = firstRound(match);
  const player = match.player(id);
  match.rules = ['tax'];
  match.limitedCard = null;
  assert.match(match.view(id).rules[0].description, /Lv\.1 \+4.*Lv\.2 \+3.*Lv\.3 \+2.*Lv\.MAX \+1/);
  for (const [intox, extra] of [[1, 4], [13, 3], [25, 2], [37, 1]]) {
    const card = match.card('check');
    player.hand = [card];
    player.intox = intox;
    const view = match.view(id);
    assert.ok(view.local.cards[0].details.includes('出牌后醉酒值 +' + extra));
    assert.equal(view.local.cards[0].disabled, '');
    assert.throws(() => match.act(id, { type: 'play', card: card.uid, cup: 99 }), /酒杯/);
    assert.equal(player.intox, intox);
    match.act(id, { type: 'play', card: card.uid, cup: 1 });
    assert.equal(match.view(other).players.find(seat => seat.id === id).intox, intox + extra);
  }
  assert.equal(match.coins, 0);

  const coolOff = match.card('cool');
  player.hand = [coolOff];
  player.intox = 2;
  match.act(id, { type: 'play', card: coolOff.uid });
  assert.equal(player.intox, 4, '冷静 resolves before adding the tax');
});

test('party trick tax still counts in simultaneous settlement when hammer ends the turn', () => {
  const match = fixture({}, 2);
  const [first, last] = firstRound(match);
  match.rules = ['tax'];
  match.limitedCard = null;
  match.cups[0].abv = 1;
  match.act(first, { type: 'select', cup: 1 });
  const player = match.player(last);
  const hammer = match.card('hammer');
  player.intox = 33;
  player.hand = [hammer];
  match.act(last, { type: 'play', card: hammer.uid, cup: 2 });
  const result = match.last.entries.find(entry => entry.id === last);
  assert.equal(result.value, 35);
  assert.equal(result.status, '醉倒');
  assert.equal(result.animationCups, 0);
  assert.equal(player.lives, 2);
});

test('duel trick tax still checks and spends 100 coins per card', () => {
  const match = fixture({ mode: 'duel', stage: 2, manualDeal: false }, 2);
  const player = match.player(match.active);
  const card = match.card('check');
  player.hand = [card];
  player.intox = 1;
  match.rules = ['tax'];
  match.coins = 99;
  assert.throws(() => match.act(player.id, { type: 'play', card: card.uid, cup: 1 }), /金币不足/);
  match.coins = 100;
  match.act(player.id, { type: 'play', card: card.uid, cup: 1 });
  assert.equal(match.coins, 0);
  assert.equal(player.intox, 1);
  assert.match(match.view(player.id).rules[0].description, /100金币/);
});

test('4 seats receive 7 cups, keep hidden information private, and rotate last seat into first', () => {
  const match = fixture();
  const order = firstRound(match);
  assert.equal(match.cups.length, 7);
  const [first, second] = order;
  const p = match.player(first);
  p.hand = [match.card('check')];
  p.intox = 26;
  match.rules = [];
  match.limitedCard = null;
  match.act(first, { type: 'play', cup: 1, card: p.hand[0].uid });
  assert.ok(match.view(first).cups[0].visible);
  assert.equal(match.view(second).cups[0].visible, null);
  assert.equal(Object.hasOwn(match.view(second).players[0], 'hand'), false);
  match.cups.forEach(cup => { cup.abv = 1; });
  selectAll(match);
  assert.equal(match.phase, 'result');
  match.act('0', { type: 'continue' });
  assert.deepEqual(match.roundOrder, [order[3], ...order.slice(0, 3)]);
});

test('bell hits accumulate, skip cards, and the last available cup immediately ends actions', () => {
  const match = fixture({ cap: 94 });
  const [first, second, third] = firstRound(match);
  const p = match.player(first);
  match.rules = [];
  match.limitedCard = null;
  p.intox = 50;
  p.hand = Array.from({ length: 6 }, () => match.card('bell'));
  while (p.hand.length) match.act(first, { type: 'play', card: p.hand[0].uid });
  match.act(first, { type: 'select', cup: 1 });
  assert.equal(match.player(second).turn.need, 7);
  assert.equal(match.player(second).turn.forbidden, true);
  match.player(second).hand = [match.card('double')];
  assert.throws(() => match.act(second, { type: 'play', card: match.player(second).hand[0].uid }), /跳过出牌/);
  match.cups.forEach(cup => { cup.abv = 1; });
  selectAll(match);
  assert.equal(match.phase, 'result');
  const summary = match.last.entries.find(entry => entry.id === second);
  assert.equal(summary.cups.length, 6);
  assert.equal(summary.animationCups, 2);
  assert.equal(summary.delta, 6);
  assert.equal(match.last.entries.find(entry => entry.id === third).cups.length, 0);
});

test('cup confirmation validates the full selection before locking any cup', () => {
  const match = fixture({ cap: 94 });
  const [first, second] = firstRound(match);
  const player = match.player(first);
  player.turn.need = 2;
  match.cups[1].broken = true;
  assert.throws(() => match.act(first, { type: 'confirm-cups', cups: [1] }), /本回合所需/);
  assert.throws(() => match.act(first, { type: 'confirm-cups', cups: [1, 1] }), /本回合所需/);
  assert.throws(() => match.act(first, { type: 'confirm-cups', cups: [1, 2] }), /已经无法选择/);
  assert.deepEqual(player.turn.takes, []);
  assert.equal(match.cups[0].owner, null);
  match.act(first, { type: 'confirm-cups', cups: [1, 3] });
  assert.deepEqual(player.turn.takes, [1, 3]);
  assert.equal(match.active, second);
  match.player(second).turn.need = 7;
  const remaining = match.available().map(cup => cup.id);
  match.act(second, { type: 'confirm-cups', cups: remaining });
  assert.equal(match.phase, 'result');
});

test('each drink earns a basic card, with a separate matching card for a sin drink', () => {
  const match = fixture({}, 2);
  const [first, second] = firstRound(match);
  match.rules = [];
  const a = match.player(first);
  const b = match.player(second);
  a.hand = [];
  b.hand = [];
  a.turn.need = 2;
  Object.assign(match.cups[0], { key: 'water', abv: -3 });
  Object.assign(match.cups[1], { key: 'mammotreau', abv: 5 });
  Object.assign(match.cups[2], { key: 'hellmouth', abv: 1 });
  const rolls = [69, 70, 90];
  match.rng = () => rolls.shift();
  match.act(first, { type: 'confirm-cups', cups: [1, 2] });
  match.act(second, { type: 'confirm-cups', cups: [3] });
  assert.deepEqual(a.hand.map(card => card.id), ['check', 'double', 'bless']);
  assert.deepEqual(b.hand.map(card => card.id), ['cool']);
  const firstResult = match.view(first);
  assert.deepEqual(firstResult.local.rewards.bottles, ['water', 'mammotreau']);
  assert.deepEqual(firstResult.last.entries[0].cups.map(({ key, abv }) => [key, abv]), [['water', -3], ['mammotreau', 5]]);
  assert.deepEqual(firstResult.local.rewards.cards.map(card => [card.id, card.drink]),
    [['check', 'water'], ['double', 'mammotreau'], ['bless', 'mammotreau']]);
  assert.deepEqual(match.view(second).local.rewards.cards.map(card => card.id), ['cool']);
  assert.ok(firstResult.last.entries.every(entry => !Object.hasOwn(entry, 'rewards')));
  match.rng = () => 0;
  match.continue();
  assert.equal(match.view(first).local.rewards, undefined);
});

test('fast party mode starts with one life and skips self-penalty on elimination', () => {
  const match = fixture({ speed: 'fast' }, 3);
  const [first] = firstRound(match);
  assert.equal(match.settings.mode, 'party');
  assert.ok(match.players.every(player => player.lives === 1));
  match.rules = [];
  match.player(first).intox = 33;
  match.cups.forEach(cup => Object.assign(cup, { key: 'hellmouth', abv: 1 }));
  selectAll(match);
  assert.equal(match.player(first).lives, 0);
  assert.equal(match.last.entries[0].status, '淘汰');
  assert.equal(match.phase, 'result');
  assert.deepEqual(match.penalty, []);
});

test('three- and four-seat normal matches unlock kiss for everyone at 43 and keep it after a bust', () => {
  for (const [count, finalValue] of [[3, 42], [3, 43], [4, 42], [4, 43]]) {
    const match = fixture({ cap: 43 }, count);
    const [first, second] = firstRound(match);
    match.rules = [];
    match.rng = max => max - 2;
    assert.notEqual(match.randomCard().id, 'kiss');
    match.player(second).intox = finalValue - 1;
    match.cups.forEach(cup => Object.assign(cup, { key: 'hellmouth', abv: 1 }));
    match.cups[0].key = 'asmoretto';
    selectAll(match);
    const rewards = match.view(first).local.rewards.cards.map(card => card.id);
    assert.equal(rewards.includes('kiss'), finalValue === 43);
    if (finalValue === 43) {
      assert.equal(match.player(second).intox, 0);
      assert.equal(match.randomCard().id, 'kiss');
    } else {
      assert.notEqual(match.randomCard().id, 'kiss');
    }
  }
});

test('normal two-seat and all fast rooms can award kiss before anyone reaches 43', () => {
  for (const [speed, count] of [['normal', 2], ['fast', 2], ['fast', 3], ['fast', 4]]) {
    const match = fixture({ speed }, count);
    const [first] = firstRound(match);
    match.rules = [];
    match.rng = max => max - 2;
    assert.equal(match.randomCard().id, 'kiss');
    match.cups.forEach(cup => Object.assign(cup, { key: 'asmoretto', abv: 1 }));
    selectAll(match);
    assert.ok(match.view(first).local.rewards.cards.some(card => card.id === 'kiss'));
  }
});

test('the round offer is public and stays independent of shuffled and modified cups', () => {
  const match = fixture({}, 3);
  const [first, second] = firstRound(match);
  const { offer, cups } = match.view(first);
  assert.equal(offer.length, 5);
  assert.deepEqual(offer, match.view(second).offer);
  assert.deepEqual(offer.map(drink => drink.key), offer.map(drink => drink.key).sort());
  assert.ok(offer.every(drink => !Object.hasOwn(drink, 'id')));
  assert.ok(cups.every(cup => cup.visible === null));
  const initial = structuredClone(offer);
  match.cups[0].abv = 99;
  match.cups[0].key = 'spirit';
  assert.deepEqual(match.view(first).offer, initial);
});

test('mutual kiss transfers each drink gain once without relaying received gain', () => {
  const match = fixture({ cap: 34 }, 2);
  const [a, b] = firstRound(match);
  match.rules = [];
  match.limitedCard = null;
  for (const [from, to, cup] of [[a, b, 1], [b, a, 2]]) {
    const p = match.player(from);
    p.intox = 31;
    p.hand = [match.card('kiss')];
    match.act(from, { type: 'play', card: p.hand[0].uid, target: to });
    match.cups[cup - 1].abv = cup;
    match.act(from, { type: 'select', cup });
  }
  assert.equal(match.player(a).intox, 33);
  assert.equal(match.player(b).intox, 32);
});

test('penalty retains hand and cap, rejects hammer, and another knockout does not repeat penalty', () => {
  const match = fixture({ cap: 34 }, 2);
  const [a, b] = firstRound(match);
  match.rules = [];
  match.limitedCard = null;
  match.cups.forEach(cup => { cup.abv = 1; });
  match.player(a).capLoss = 33;
  match.cups[0].abv = 12;
  match.act(a, { type: 'select', cup: 1 });
  selectAll(match);
  const p = match.player(a);
  assert.equal(p.overkill, 0, 'No points can be transferred from a cap already at one');
  assert.equal(match.cap(match.player(b)), 37);
  assert.equal(p.lives, 2);
  assert.equal(p.intox, 0);
  assert.equal(match.cap(p), 1);
  assert.ok(p.hand.length >= 2);
  match.act('0', { type: 'continue' });
  assert.equal(match.kind, 'penalty');
  assert.deepEqual(match.rules, []);
  p.intox = 3;
  p.hand = [match.card('hammer')];
  assert.throws(() => match.act(a, { type: 'play', card: p.hand[0].uid, cup: 1 }), /自罚轮禁用锤子/);
  match.cups[0].abv = 12;
  match.act(a, { type: 'select', cup: 1 });
  assert.equal(p.lives, 1);
  assert.equal(p.overkill, 0);
  assert.equal(match.cap(match.player(b)), 40, 'A non-drinker still gains three points when another player loses a life');
  assert.equal(p.intox, 0);
  assert.equal(match.cap(p), 1);
  match.act('0', { type: 'continue' });
  assert.equal(match.kind, 'normal');
});

test('life losses and stepped overdrunkenness transfer caps after all busts are decided', () => {
  const match = fixture({}, 4);
  const order = firstRound(match);
  match.rules = [];
  for (const [index, abv] of [34, 44, 54, 64].entries()) {
    Object.assign(match.cups[index], { key: 'hellmouth', abv });
  }
  selectAll(match);
  assert.deepEqual(match.last.entries.map(entry => entry.cap), [34, 34, 34, 34]);
  assert.deepEqual(order.map(id => match.player(id).lives), [2, 2, 2, 2]);
  assert.deepEqual(order.map(id => match.player(id).overkill), [0, 3, 4, 5]);
  assert.deepEqual(order.map(id => match.cap(match.player(id))), [55, 49, 47, 45]);
  const caps = match.view(order[0]).players.map(player => player.cap);
  assert.deepEqual(match.view(order[1]).players.map(player => player.cap), caps);
});

test('a duel draw refunds lives and awards no cap transfers', () => {
  const match = fixture({ mode: 'duel', manualDeal: false }, 2);
  match.rules = [];
  match.cups.forEach(cup => { cup.abv = 64; });
  selectAll(match);
  assert.deepEqual(match.last.entries.map(entry => entry.status), ['同倒平局', '同倒平局']);
  assert.deepEqual(match.players.map(player => player.lives), [3, 1]);
  assert.deepEqual(match.players.map(player => match.cap(player)), [34, 6]);
});

test('terminal settlement skips pending penalty for final survivor; duel has a human-controlled demon', () => {
  const party = fixture({}, 2);
  const [a, b] = firstRound(party);
  party.rules = [];
  party.limitedCard = null;
  party.player(a).lives = 2;
  party.player(b).lives = 1;
  party.cups.forEach(cup => { cup.abv = 42; });
  selectAll(party);
  assert.equal(party.winner, a);
  assert.equal(party.phase, 'ended');
  assert.equal(party.cap(party.player(a)), 37, 'The last spent life still awards three points to the other player');

  const loser = party.last.entries.find(entry => entry.id === b);
  assert.equal(loser.status, '淘汰');
  assert.equal(loser.overkill, false);

  const duel = fixture({ mode: 'duel', stage: 2, bout: 2 }, 2);
  assert.equal(duel.view('1').players[1].cap, 42);
  assert.equal(duel.phase, 'deal');
  duel.act('0', { type: 'lock-in' });
  duel.act('0', { type: 'select', cup: 1 });
  assert.equal(duel.active, '1');
  assert.throws(() => duel.act('0', { type: 'select', cup: 2 }), /还没轮到/);
  duel.act('1', { type: 'select', cup: 2 });
  assert.equal(duel.last.entries[1].cups.length, 1);
});

test('match summary ranks actual cups and successful plays across rounds, including departed players', () => {
  const match = fixture({ cap: 94 }, 3);
  firstRound(match);
  match.rules = [];
  match.limitedCard = null;
  const [host, guest, departed] = match.players;
  const choose = new Map([[host.id, [1]], [guest.id, [2]], [departed.id, [3, 4]]]);
  for (const [index, [key, abv]] of [['hellmouth', 1], ['water', -3], ['spirit', 18], ['water', -6]].entries()) {
    Object.assign(match.cups[index], { key, abv });
  }
  departed.turn.need = 2;
  departed.intox = 1;
  const check = match.card('check');
  departed.hand = [check];
  while (match.phase === 'act') {
    const id = match.active;
    if (id === departed.id) {
      assert.throws(() => match.act(id, { type: 'play', card: check.uid, cup: 99 }), /酒杯/);
      match.act(id, { type: 'play', card: check.uid, cup: 3 });
    }
    match.act(id, { type: 'confirm-cups', cups: choose.get(id) });
  }
  assert.equal(match.view(host.id).summary, undefined);
  match.disconnect(departed.id);
  match.act(host.id, { type: 'continue' });
  assert.equal(match.player(departed.id), undefined);
  match.rules = [];
  Object.assign(match.cups[0], { key: 'water', abv: -3 });
  Object.assign(match.cups[1], { key: 'hellmouth', abv: 2 });
  guest.lives = 1;
  guest.intox = 93;
  while (match.phase === 'act') {
    const id = match.active;
    match.act(id, { type: 'select', cup: id === host.id ? 1 : 2 });
  }
  const playerIds = [host, guest, departed].map(({ id, name }) => ({ id, name }));
  const summary = {
    winner: playerIds[0],
    leaders: {
      drinks: { count: 1, players: playerIds },
      tricks: { count: 1, players: [playerIds[2]] },
      degrees: { count: 18, players: [playerIds[2]] },
      water: { count: 1, players: playerIds }
    }
  };
  assert.deepEqual(match.view(host.id).summary, summary);
  assert.deepEqual(match.view(guest.id).summary, summary);
});

test('overflow discards the confirmed batch atomically and preserves the remaining hand order', () => {
  const match = fixture({}, 2);
  const [id] = firstRound(match);
  const player = match.player(id);
  const [first, second] = player.hand;
  match.draw(player, Array.from({ length: 7 }, () => match.card('check')));
  const original = player.hand.map(item => item.uid);
  assert.equal(match.view(id).local.discardNeed, 2);
  assert.throws(() => match.act(id, { type: 'discard-cards', cards: [first.uid, first.uid] }), /弃置/);
  assert.throws(() => match.act(id, { type: 'discard-cards', cards: [first.uid, -1] }), /弃置/);
  assert.deepEqual(player.hand.map(item => item.uid), original);
  match.act(id, { type: 'discard-cards', cards: [first.uid, second.uid] });
  assert.deepEqual(player.hand.map(item => item.uid), original.slice(2));
  assert.equal(match.view(id).local.discardNeed, 0);
});

test('four HTTP clients complete a match, with revision guards and independent seats', async (t) => {
  const server = createLinkServer();
  await new Promise((done, reject) => server.listen(0, '127.0.0.1', done).once('error', reject));
  t.after(() => new Promise(done => server.close(done)));
  const base = 'http://127.0.0.1:' + server.address().port + '/api/rooms';
  async function call(path, body, seat) {
    const res = await fetch(base + path, {
      method: body ? 'POST' : 'GET',
      headers: {
        ...(body ? { 'Content-Type': 'application/json' } : {}),
        ...(seat ? { Authorization: 'Bearer ' + seat.session } : {})
      },
      body: body ? JSON.stringify(body) : undefined
    });
    return [res.status, await res.json()];
  }
  const [, host] = await call('', { name: '房主', settings: { cap: 34 } });
  const path = '/' + host.code;
  const seats = [host];
  for (let i = 1; i < 4; i++) {
    const [status, seat] = await call(path + '/join', { name: '玩家 ' + (i + 1) });
    assert.equal(status, 201);
    seats.push(seat);
  }
  assert.equal((await call(path + '/state', null, { session: 'invalid' }))[0], 401);
  const views = await Promise.all(seats.map(seat => call(path + '/state', null, seat)));
  const clients = new Map(views.map(([, data], i) => [data.selfId, seats[i]]));
  let view = views[0][1];
  async function move(action, id = view.hostId) {
    const [status, reply] = await call(path + '/action', { revision: view.revision, action }, clients.get(id));
    assert.equal(status, 200, JSON.stringify(reply));
    view = reply;
  }
  await move({ type: 'start' });
  assert.equal((await call(path + '/action', { revision: 0, action: { type: 'start' } }, host))[0], 409);
  assert.equal(view.local.soulOptions, undefined);
  for (let i = 0; i < 100 && view.phase === 'dice'; i++) {
    await move({ type: 'roll' }, view.dice.candidates.find(id => !Object.hasOwn(view.dice.results, id)));
  }
  assert.equal(view.phase, 'souls');
  const soulRevision = view.revision;
  const picks = await Promise.all(seats.map((seat, index) => call(path + '/action', {
    revision: soulRevision, action: { type: 'choose-soul', choice: index === 0 ? 0 : 1 }
  }, seat)));
  for (const [status, state] of picks) assert.equal(status, 200, JSON.stringify(state));
  view = (await call(path + '/state', null, host))[1];
  assert.equal(view.phase, 'direction');
  assert.equal(view.players.find(player => player.id === view.hostId).soulKey, undefined);
  for (let i = 0; i < 1000 && view.phase !== 'ended'; i++) {
    switch (view.phase) {
      case 'dice': await move({ type: 'roll' }, view.dice.candidates.find(id => !Object.hasOwn(view.dice.results, id))); break;
      case 'direction': await move({ type: 'direction', direction: 1 }, view.active); break;
      case 'act': {
        const [, current] = await call(path + '/state', null, clients.get(view.active));
        view = current;
        if (view.local.overflow) await move({ type: 'discard', card: view.local.cards.at(-1).uid }, view.active);
        else await move({ type: 'select', cup: view.cups.find(c => !c.selectedBy && !c.broken).id }, view.active);
        break;
      }
      case 'result': await move({ type: 'continue' }); break;
      default: assert.fail('Unexpected phase: ' + view.phase);
    }
  }
  assert.equal(view.phase, 'ended');
  assert.ok(view.winner);
});
