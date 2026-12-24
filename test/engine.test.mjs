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
test('drunk starts clockwise immediately, with a sorted menu, hidden cups and no cards', () => {
  for (const size of [2, 3, 4]) for (const speed of ['normal', 'fast']) {
    const m = fixture({mode:'drunk', speed, cap:94}, size);
    const first = Number(m.active);
    assert.equal(m.phase, 'act');
    assert.equal(m.cups.length, 2 * size - 1);
    assert.equal(m.dice, null);
    assert.throws(() => m.act(m.active, {type:'choose-soul', choice:1}));
    assert.throws(() => m.act(m.active, {type:'play', card:1}));
    for (let round=0; round<6; ++round) {
      for (let seat=0; seat<size; ++seat) {
        const id = String((first + round + seat) % size);
        assert.equal(m.active, id);
        const v = m.view(id);
        assert.equal(v.direction, 1);
        assert.deepEqual([v.rules,v.activeSouls,v.local.cards], [[],[],[]]);
        const bonus = (round+1)%3===0 ? 1 : 0;
        assert.equal(v.offer.length, 2*size-1+bonus);
        assert.equal(v.offer.filter(d=>['water','spirit'].includes(d.key)).length,bonus);
        assert.deepEqual(v.offer.map(d=>d.key),m.cups.map(c=>c.key).sort());
        assert.ok(v.offer.every(d=>!d.reward && !d.id && !d.slot));
        assert.ok(!v.local.soulOptions && v.cups.every(c => !c.visible));
        const cup=m.cups[m.cups.length-1-seat];
        cup.abv = 1;
        m.act(id, {type:'confirm-cups', cups:[cup.id]});
      }
      assert.equal(m.phase, 'result');
      for (const p of m.players) {
        assert.equal(p.hand.length, 0);
        assert.equal(p.lives, speed === 'fast' ? 1 : 3);
        assert.deepEqual(m.view(p.id).local.rewards.cards, []);
      }
      m.act(m.hostId, {type:'continue'});
    }
  }
});
test('drunk extra cup skips a penalty at a multiple of three', () => {
  const m = fixture({mode:'drunk'},4);
  m.round = 3;
  m.beginRound(m.players.map(p=>p.id),'penalty');
  assert.equal(m.round,3);
  assert.equal(m.cups.length,7);
  assert.equal(m.roundOffer.length,7);
});

test('drunk penalties keep the current order, skip eliminated seats and break exact ties without dice', () => {
  const m = fixture({mode:'drunk'});
  const [a,b,c,d] = m.order;
  m.phase = 'result';
  m.penalty = [c,a];
  m.player(b).lives = 0;
  m.reseat = true;
  m.continue();
  assert.deepEqual(m.roundOrder, [a,c]);
  m.penalty = [];
  m.continue();
  assert.deepEqual(m.roundOrder, [c,d,a]);
  m.decideWinner([a,c].map(id => ({id,excess:1,cap:34})));
  assert.equal(m.phase,'ended');
  assert.ok([a,c].includes(m.winner));
});
test('party redraws only free slots at each handoff, preserving cup identity and private knowledge', () => {
  for (const size of [2, 3, 4]) {
    const match = fixture({}, size);
    const [first, second] = firstRound(match);
    match.player(first).turn.need = 1;
    const [taken, known, other, broken] = match.cups;
    known.boosted = true;
    match.player(first).known = [known.id];
    if (broken) broken.broken = true;
    const before = match.view(first);
    assert.equal(before.shuffleId, match.view(second).shuffleId);
    const initial = before.cups.map(cup => cup.slot);
    assert.equal(new Set(initial).size, initial.length);
    // Force the identity permutation to exercise the no-op guard.
    match.rng = max => max - 1;
    match.act(first, { type: 'confirm-cups', cups: [taken.id] });
    const next = match.view(second);
    assert.equal(next.active, second);
    assert.notEqual(next.shuffleId, before.shuffleId);
    assert.notDeepEqual(next.cups.map(cup => cup.slot), initial);
    assert.equal(taken.slot, taken.id);
    if (broken) assert.equal(broken.slot, broken.id);
    assert.equal(new Set(next.cups.map(cup => cup.slot)).size, next.cups.length);
    const inspected = match.view(first).cups.find(cup => cup.id === known.id);
    assert.equal(inspected.visible.abv, known.abv);
    assert.equal(inspected.boosted, true);
    assert.equal(next.cups.find(cup => cup.id === known.id).visible, null);
    assert.equal(known.slot, other.id);
    assert.deepEqual(next.cups.map(cup => cup.slot), match.view(first).cups.map(cup => cup.slot));
    assert.deepEqual(match.view(second), next);
  }
});

test('turn timeout selects only available cups without replacement and respects forced draws', () => {
  for (const size of [2, 3, 4]) {
    const match = fixture({ speed: size === 2 ? 'fast' : 'normal' }, size);
    const [first, second] = firstRound(match);
    assert.throws(() => match.timeoutTurn(second));
    match.rng = () => 0;
    const player = match.player(first);
    player.overflow = true;
    assert.throws(() => match.timeoutTurn(first));
    player.overflow = false;
    match.timeoutTurn(first);
    assert.deepEqual(player.turn.takes, [2]);
    assert.equal(match.active, second);
    assert.throws(() => match.timeoutTurn(first));
    match.available()[0].broken = true;
    match.player(second).turn.need = 2;
    const legal = match.available().map(c => c.id);
    match.timeoutTurn(second);
    const taken = match.player(second).turn.takes;
    assert.equal(taken.length, Math.min(2, legal.length));
    assert.equal(new Set(taken).size, taken.length);
    assert.ok(taken.every(id => legal.includes(id)));
    assert.equal(match.cups[1].owner, first);
    if (size === 2) assert.equal(match.phase, 'result');
    assert.ok(match.log.some(line => line.includes('ran out of time')));
  }
});

function selectAll(match) {
  while (match.phase === 'act') {
    const player = match.player(match.active);
    while (player.overflow) match.act(player.id, { type: 'discard', card: player.hand.at(-1).uid });
    match.act(match.active, { type: 'select', cup: match.available()[0].id });
  }
}

test('party combo thresholds use the original seats and normal rounds only', () => {
  for (const speed of ['normal', 'fast']) for (const seats of [2, 3, 4]) {
    const game = fixture({speed}, seats);
    firstRound(game);
    for (const [round, percent] of [[1,0],[5,0],[6,20],[10,20],[11,30],[15,30],[16,40],[20,40],[21,50],[26,50],[1000,50]]) {
      game.round = round;
      let combos = 0;
      for (let hit = 0; hit < 100; hit++) {
        game.rng = n => n === 100 ? hit : n - 1;
        const drawn = game.chooseRules();
        assert.equal(new Set(drawn).size, drawn.length);
        assert.equal(drawn.length, seats >= 3 && hit < percent ? 2 : 1);
        if (drawn.length === 2) {
          combos++;
          assert.ok(!config.partyRuleCombo.incompatible.some(pair => pair.every(k => drawn.includes(k))));
        }
      }
      assert.equal(combos, seats === 2 ? 0 : percent);
    }
    game.round = 5;
    game.rng = () => 0;
    game.beginRound([game.order[0]], 'penalty');
    assert.deepEqual(game.rules, []);
    assert.equal(game.round, 5);
    game.beginRound();
    assert.equal(game.round, 6);
    assert.equal(game.rules.length, seats > 2 ? 2 : 1);
    for (const player of game.players) assert.deepEqual(game.view(player.id).rules.map(r => r.key), game.rules);
  }
});

test('party combos stay enabled after an elimination or departure and omit favor with two survivors', () => {
  const m = fixture({}, 4);
  firstRound(m);
  m.player('3').departed = true;
  m.player('2').lives = 0;
  m.round = 5;
  m.rng = n => n === 100 ? 19 : n - 1;
  m.beginRound(['0','1']);
  assert.deepEqual(m.rules, ['double','triple']);
  assert.equal(m.alcoholMultiplier(), 6);
  assert.equal(m.living().length, 2);
  for (let i = 0; i < 16; i++) {
    m.rng = n => n === 100 ? 0 : Math.min(i,n - 1);
    assert.ok(!m.chooseRules().includes('favor'));
  }
});

test('double and triple combine to x6 for deal, inspection, conversion and settlement', () => {
  for (const pair of [['double','triple'],['triple','double']]) {
    const m = fixture({}, 3);
    firstRound(m);
    m.round = 5;
    m.chooseRules = () => pair;
    m.rng = () => 0;
    m.beginRound();
    const p = m.player(m.active);
    p.known = [1,2,3];
    p.intox = 3;
    p.hand = [m.card('heaven'),m.card('heaven')];
    assert.ok(m.view(p.id).offer.every(c => c.abv === 6));
    assert.match(m.view(p.id).rules.find(r => r.key === 'triple').description,/six times/);
    m.act(p.id,{type:'play',card:p.hand[0].uid,cup:2});
    m.rng = n => n-1;
    m.act(p.id,{type:'play',card:p.hand[0].uid,cup:3});
    assert.deepEqual(m.view(p.id).cups.slice(0,3).map(c=>c.visible.abv),[6,-18,54]);
    selectAll(m);
    const entry = m.last.entries.find(e => e.id === p.id);
    assert.equal(entry.delta, 6);
    assert.equal(entry.value, 9);
  }
});

test('two guaranteed drinks occupy different cups and targeted rules share one seat', () => {
  const m = fixture({}, 3);
  m.chooseRules = () => ['water','spirit'];
  firstRound(m);
  for (const key of ['water','spirit']) assert.ok(m.cups.some(c => c.key === key));
  m.chooseRules = () => ['decree','last'];
  m.beginRound();
  for (const {id} of m.players) assert.equal(m.view(id).ruleTarget, m.anchor);
});

test('favor uses the raw cup gap capped at 13 before elimination; only spectators lose their hands', () => {
  for (const [abv, loss] of [[3,13], [12,6], [18,0], [21,0], [-3,13], [null,0]]) {
    const m = fixture({ mode: 'party', speed: 'fast' });
    firstRound(m);
    const [ref, other, idle, survivor] = m.players;
    m.rules = ['favor', 'decree'];
    m.anchor = ref.id;
    other.intox = 18;
    other.baseCap = 34;
    other.hand = Array.from({length: 7}, () => m.card('check'));
    other.turn.half = 0;
    m.cups = [9,9,abv].filter(n => n !== null).map((n,i) => ({
      owner: i < 2 ? ref.id : other.id, key: n < 0 ? 'water' : 'spirit', abv: n
    }));
    m.settle();
    assert.deepEqual(m.players.map(p => p.capLoss), [0,loss,0,0]);
    if (abv === 3) {
      assert.equal(other.lives, 0);
      assert.deepEqual(m.view(other.id).local.cards, []);
      assert.equal(m.view(other.id).local.overflow, false);
      assert.equal(m.view(other.id).local.discardNeed, 0);
      assert.ok(idle.hand.length && survivor.hand.length);
    }
  }
});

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
  assert.match(first.local.limitedCard.details, /20%/);
  assert.equal(second.local.limitedCard.id, 'check');
  assert.equal(second.local.limitedCard.level, -1);
  assert.equal(second.local.limitedCard.required, 1);
  match.beginRound(['0'], 'penalty');
  assert.equal(match.view('0').local.limitedCard, undefined);
});

test('opening soul picks are private, stack once per drink, and boost the shared pool throughout the match', () => {
  const match = fixture({}, 4);
  for (const { id } of match.players) assert.equal(match.view(id).local.soulOptions, undefined);
  for (const choice of [0, 1]) assert.throws(() => match.act('0', { type: 'choose-soul', choice }), /soul options/);
  const random = match.rng;
  const points = [5, 5, 2, 1, 0, 3];
  match.rng = () => points.shift();
  for (const { id } of match.players) match.act(id, { type: 'roll' });
  assert.equal(match.phase, 'dice');
  assert.deepEqual(match.dice.candidates, ['0', '1']);
  assert.equal(match.view('0').local.soulOptions, undefined);
  assert.throws(() => match.act('0', { type: 'choose-soul', choice: 0 }), /soul options/);
  rolls(match);
  match.rng = random;
  assert.equal(match.phase, 'souls');
  assert.equal(match.dice.leader, '1');
  // Force a shared sin option so the weight test is independent of the expanded draw pool.
  for (const p of match.players.slice(0, 2)) {
    p.soulOptions = ['lucifabsinthe', ...p.soulOptions.filter(key => key !== 'lucifabsinthe').slice(0, 2)];
  }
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
  assert.throws(() => match.act(first.id, { type: 'roll' }), /It isn.t your turn yet/);
  assert.throws(() => match.act(first.id, { type: 'choose-soul', choice: 4 }), /soul options/);
  match.act(first.id, { type: 'choose-soul', choice: first.choice });
  assert.equal(match.act(first.id, { type: 'choose-soul', choice: first.choice }), false);
  assert.throws(() => match.act(first.id, { type: 'choose-soul', choice: first.choice % 3 + 1 }), /already chosen/);
  match.act(second.id, { type: 'choose-soul', choice: second.choice });
  assert.deepEqual(match.view(second.id).activeSouls, [first.soul]);
  const choicesSeen = match.view(second.id).players;
  assert.equal(choicesSeen.find(player => player.id === first.id).soulKey, first.soul.key);
  assert.equal(choicesSeen.find(player => player.id === second.id).soulKey, first.soul.key);
  assert.equal(match.view(first.id).local.soulOptions, undefined);
  assert.equal(match.phase, 'souls');
  assert.equal(match.round, 0);
  assert.throws(() => match.act(match.dice.leader, { type: 'direction', direction: 1 }), /It isn.t your turn yet/);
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
  assert.throws(() => match.act(first.id, { type: 'choose-soul', choice: first.choice % 3 + 1 }), /soul options/);

  const duel = fixture({ mode: 'duel' }, 2);
  assert.equal(duel.view('0').local.soulOptions, undefined);
  assert.deepEqual(duel.view('0').activeSouls, []);
});

test('party offers 19 opening souls in normal and excludes cursed II and III in fast', () => {
  const all = [...Object.keys(config.sinSouls), ...Object.keys(config.personalSouls)].sort();
  assert.equal(all.length, 19);
  for (const speed of ['normal', 'fast']) {
    let seed = 8242;
    const seen = new Set();
    for (let n = 0; n < 120; n++) {
      const match = new Match({ speed }, max => {
        seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
        return Math.floor((seed / 2 ** 32) * max);
      });
      for (let i = 0; i < 2 + n % 3; i++) match.addPlayer(String(i), 'seat ' + i);
      match.act('0', { type: 'start' });
      rolls(match);
      for (const { id } of match.players) {
        const options = match.view(id).local.soulOptions;
        assert.equal(options.length, 3);
        assert.equal(new Set(options.map(o => o.key)).size, 3);
        for (const group of config.soulDraw.groups) {
          assert.ok(options.filter(o => group.keys.includes(o.key)).length <= 1);
        }
        for (const o of options) {
          assert.ok(o.name && (o.drink ? o.multiplier === 2 : o.effect && o.detail));
          seen.add(o.key);
        }
      }
    }
    const expected = speed === 'fast' ? all.filter(k => !['cursed2','cursed3'].includes(k)) : all;
    assert.deepEqual([...seen].sort(), expected);
  }
});

test('weighted opening souls remove the whole family and draw each member uniformly', () => {
  const match = new Match({});
  const singles = [...Object.keys(config.sinSouls), 'drunkard'];
  const virtues = ['charity', 'hope', 'faith', 'prudence', 'justice', 'courage', 'order'];
  const cursed = ['cursed1', 'cursed2', 'cursed3'];
  const family = key => virtues.includes(key) ? 'virtue' : cursed.includes(key) ? 'cursed' : key;
  for (let position = 0; position < 3; position++) {
    const counts = new Map();
    // Fill earlier slots with ordinary singletons, then visit every ticket of this slot.
    const bound = 1225 - position * 100;
    for (let ticket = 0; ticket < bound; ticket++) {
      let index = 0;
      match.rng = max => {
        if (max === 3 || max === 7) return ticket % max;
        if (index++ === position) {
          assert.equal(max, bound);
          return ticket;
        }
        return index <= position ? 0 : max - 1;
      };
      const options = match.drawSoulOptions().map(family);
      assert.equal(new Set(options).size, 3);
      const key = options[position];
      counts.set(key, (counts.get(key) ?? 0) + 1);
    }
    for (const key of singles.slice(position)) assert.equal(counts.get(key), 100);
    assert.equal(counts.get('virtue'), 100);
    assert.equal(counts.get('cursed'), 25);
    assert.equal(counts.get('blessed'), 300);
  }
  for (const [start, members, weight] of [[800, virtues, 100], [900, cursed, 25], [925, ['blessed'], 300]]) {
    members.forEach((key, rank) => {
      const bounds = [];
      match.rng = max => {
        if (max === 3 || max === 7) { assert.equal(max, members.length); return rank; }
        bounds.push(max);
        return bounds.length === 1 ? start : 0;
      };
      const options = match.drawSoulOptions();
      assert.equal(options[0], key);
      assert.equal(new Set(options.map(family)).size, 3);
      assert.deepEqual(bounds, [1225, 1225 - weight, 1125 - weight]);
    });
  }
});

test('fast mode keeps all 25 cursed tickets but awards only rank I in every slot', () => {
  const match = new Match({speed:'fast'});
  for (let position = 0; position < 3; position++) {
    for (let ticket = 899; ticket <= 925; ticket++) {
      let step = 0;
      match.rng = max => {
        if (max === 7) return 0;
        assert.notEqual(max, 3);
        return step++ === position ? ticket - position * 100 : 0;
      };
      const keys = match.drawSoulOptions();
      assert.equal(keys[position], ticket === 899 ? 'charity' : ticket === 925 ? 'blessed' : 'cursed1');
    }
  }
});

function selectedSouls(keys, settings = {}) {
  const match = fixture(settings, keys.length);
  rolls(match);
  match.chooseRules = () => [];
  for (const [seat, key] of keys.entries()) {
    const player = match.players[seat];
    if (key) player.soulOptions[0] = key;
    const action = { type: 'choose-soul', choice: key ? 1 : 0 };
    match.act(player.id, action);
    assert.equal(match.act(player.id, action), false);
  }
  match.act(match.active, { type: 'direction', direction: 1 });
  return match;
}

test('personal cap souls affect only their owner, once, across normal and penalty rounds', () => {
  const bonuses = { drunkard: 6, charity: 5, hope: 5, faith: 5, prudence: 5, justice: 5, courage: 5,
    order: 5, cursed1: 5, cursed2: 8, cursed3: 12 };
  for (const [key, bonus] of Object.entries(bonuses)) {
    const match = selectedSouls([key, null, key], { cap: 94 });
    const view = match.view('1');
    assert.deepEqual(view.players.map(p => p.cap), [94 + bonus, 94, 94 + bonus]);
    assert.deepEqual(view.activeSouls.map(s => s.key), [key]);
    assert.equal(view.activeSouls[0].effect, 'Max intoxication +' + bonus);
    assert.ok(view.players.every(p => p.cards === 2));
    match.player('0').capLoss += 2;
    match.player('0').capBonus += 3;
    for (const kind of ['penalty', 'normal']) {
      match.beginRound(['0', '1', '2'], kind);
      assert.deepEqual(match.view('0').players.map(p => p.cap), [95 + bonus, 94, 94 + bonus]);
      assert.equal(!!match.view('0').local.canSwap, key.startsWith('cursed'));
      assert.equal(match.view('2').local.canSwap, undefined);
      const total = Object.values(config.drinks).reduce((sum, drink) => sum + drink.weight, 0);
      const limits = [];
      match.rng = max => { limits.push(max); return 0; };
      match.makeCups();
      assert.equal(limits[0], total);
    }
  }
});

test('blessing adds one opening basic draw and discounts each rank, including fog and relative gates', () => {
  for (const speed of ['normal', 'fast']) {
    const match = selectedSouls(['blessed', null, 'blessed'], { speed });
    const [owner, other] = match.players;
    assert.deepEqual(match.players.map(p => p.hand.length), [3, 2, 3]);
    assert.ok(['check', 'double', 'cool'].includes(owner.hand[2].id));
    assert.equal(match.kissUnlocked, speed === 'fast');
    const ids = owner.hand.map(c => c.uid);
    for (const kind of ['normal', 'penalty', 'normal']) {
      match.beginRound(['0', '1', '2'], kind);
      assert.deepEqual(owner.hand.map(c => c.uid), ids);
      assert.equal(match.cardLevel(owner, 'check').gate, 0);
      assert.equal(match.cardLevel(other, 'check').gate, 1);
      for (const fog of [0, 20]) {
        match.rules = fog ? ['fog'] : [];
        for (const id of Object.keys(config.cardUnlocks)) {
          for (const [level, gate] of config.cards[id].gate.entries()) {
            const required = Math.max(0, (id === 'kiss' ? match.cap(owner) : 0) + gate + fog - 3);
            owner.intox = required;
            const card = match.describeCard(owner, id);
            assert.equal(card.level, level);
            assert.equal(card.required, required);
            if (required > 0) {
              owner.intox--;
              assert.equal(match.cardLevel(owner, id).level, level - 1);
            }
          }
        }
      }
    }
  }
});

test('cursed exchange is private, once per turn, consumes the original slot and respects the draw pool', () => {
  for (const key of ['cursed1', 'cursed2', 'cursed3']) {
    const match = selectedSouls([key, null, key, null]);
    const [p, other] = match.players;
    match.beginRound(['0', '1', '2', '3']);
    const swap = (card, id = '0') => match.act(id, { type: 'swap-card', card });
    assert.throws(() => swap(other.hand[0].uid, '1'), /isn't your turn/);
    assert.throws(() => swap(other.hand[0].uid), /your own hand/);
    p.hand = [{ ...match.card('badDrunk'), level: 0, turns: 2 }, match.card('cool')];
    const keep = p.hand[1];
    match.rules = ['tax', 'ban'];
    match.bannedCard = 'check';
    match.rng = () => 0;
    const before = match.view('1');
    const original = p.hand[0].uid;
    swap(original);
    assert.equal(p.hand[0].id, 'check');
    assert.notEqual(p.hand[0].uid, original);
    assert.equal(p.hand[1], keep);
    assert.equal(match.effects(p).length, 0);
    assert.equal(p.intox, 0);
    assert.equal(match.totals.get('0').tricks, 0);
    assert.match(match.view('0').local.cards[0].disabled, /banned for everyone/);
    assert.equal(match.view('0').local.canSwap, undefined);
    assert.deepEqual(match.view('1').local.cards, before.local.cards);
    assert.equal(match.view('0').shuffleId, before.shuffleId);
    assert.throws(() => swap(keep.uid), /can't use a free swap/);
    match.beginRound(['1', '0']);
    assert.throws(() => swap(other.hand[0].uid, '1'), /can't use a free swap/);
    for (let index = 0; index < 9; index++) {
      match.beginRound(['0'], 'penalty');
      p.hand = [match.card('check')];
      p.turn.selectOnly = true;
      assert.throws(() => swap(p.hand[0].uid), /can't use a free swap/);
      p.turn.selectOnly = false;
      p.overflow = true;
      assert.throws(() => swap(p.hand[0].uid), /Discard down to the hand limit/);
      p.overflow = false;
      match.rng = max => index % max;
      swap(p.hand[0].uid);
      assert.notEqual(p.hand[0].id, 'check');
      assert.notEqual(p.hand[0].id, 'kiss');
    }
    match.beginRound(['0', '1', '2', '3']);
    assert.equal(match.view('0').local.canSwap, true);
  }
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
    assert.ok(view.local.cards[0].details.includes('intoxication +' + extra + ' when played.'));
    assert.equal(view.local.cards[0].disabled, '');
    assert.throws(() => match.act(id, { type: 'play', card: card.uid, cup: 99 }), /Choose a glass/);
    assert.equal(player.intox, intox);
    match.act(id, { type: 'play', card: card.uid, cup: 1 });
    assert.equal(match.view(other).players.find(seat => seat.id === id).intox, intox + extra);
  }
  assert.equal(match.coins, 0);

  const coolOff = match.card('cool');
  player.hand = [coolOff];
  player.intox = 2;
  match.act(id, { type: 'play', card: coolOff.uid });
  assert.equal(player.intox, 4, 'Cool Off resolves before adding the tax');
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
  assert.equal(result.status, 'Knocked Out');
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
  assert.throws(() => match.act(player.id, { type: 'play', card: card.uid, cup: 1 }), /Not enough coins/);
  match.coins = 100;
  match.act(player.id, { type: 'play', card: card.uid, cup: 1 });
  assert.equal(match.coins, 0);
  assert.equal(player.intox, 1);
  assert.match(match.view(player.id).rules[0].description, /100 coins/);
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

test('bell levels show and roll the same per-opponent thresholds', () => {
  for (const [level, chance] of [30, 40, 55, 70].entries()) {
    const match = fixture({ cap: 94 });
    const [id, a, b, c] = firstRound(match);
    match.rules = [];
    match.limitedCard = null;
    const p = match.player(id);
    p.intox = [10, 22, 34, 46][level];
    p.hand = [match.card('bell')];
    assert.equal(match.view(id).local.cards[0].details, chance + '% chance to hit.');
    const rolls = [chance - 1, chance, 99];
    match.rng = max => { assert.equal(max, 100); return rolls.shift(); };
    match.act(id, { type: 'play', card: p.hand[0].uid });
    assert.deepEqual([a, b, c].map(seat => match.player(seat).turn.need), [2, 1, 1]);
    assert.equal(rolls.length, 0);
  }
});

test('doping draws locked-rank passive cards per cup, stacks for two settlements and expires', () => {
  for (const [level, value] of [1, 2, 3, 4].entries()) {
    const match = fixture({ cap: 94 }, 2);
    const [id, other] = firstRound(match);
    const p = match.player(id);
    match.rules = [];
    match.limitedCard = null;
    match.chooseRules = () => [];
    p.intox = [1, 13, 25, 37][level];
    p.hand = [match.card('doping')];
    match.act(id, { type: 'play', card: p.hand[0].uid });
    const serve = () => {
      for (const cup of match.cups) { cup.abv = 9; cup.key = 'water'; }
      selectAll(match);
      return match.last.entries.find(e => e.id === id).delta;
    };
    p.turn.need = 2;
    assert.equal(serve(), 18);
    const receipt = match.view(id).local.rewards.cards.filter(c => c.id === 'liver');
    assert.deepEqual(receipt.map(c => c.level), [level, level]);
    assert.equal(match.view(other).local.cards.some(c => c.id === 'liver'), false);
    assert.equal(match.canDraw('liver'), false);
    assert.equal(p.status.length, 0);
    for (const turns of [2, 1]) {
      match.continue();
      const cards = match.view(id).local.cards.filter(c => c.id === 'liver');
      assert.equal(cards.length, 2);
      assert.ok(cards.every(c => c.turns === turns && c.level === level && c.disabled));
      assert.throws(() => match.play(p, { card: cards[0].uid }), /Passive card/);
      assert.equal(serve(), 9 - 2 * value);
    }
    assert.equal(p.hand.some(c => c.id === 'liver'), false);
    assert.equal(match.effects(p).length, 0);
  }
});

test('liver reduces only positive gains per cup and preserves water even in mixed drinks', () => {
  for (const [keys, livers, hangover, delta] of [
    [['water', 'water'], 0, false, -6],
    [['water', 'water'], 1, false, -6],
    [['hellmouth', 'hellmouth'], 1, false, 0],
    [['hellmouth', 'spirit'], 1, false, 5],
    [['water', 'spirit'], 1, false, 2],
    [['water', 'hellmouth'], 1, false, -3],
    [['water', 'hellmouth'], 1, true, -2],
    [['hellquila', 'spirit'], 2, false, 1]
  ]) {
    const match = fixture({ cap: 94 }, 2);
    match.chooseRules = () => [];
    const [id] = firstRound(match);
    const p = match.player(id);
    p.intox = 20;
    p.hand = Array.from({length: livers}, () => ({ ...match.card('liver'), level: 3, turns: 2 }));
    if (hangover) p.hand.push({ ...match.card('badDrunk'), level: 0, turns: 2 });
    p.turn.need = keys.length;
    keys.forEach((key, i) => Object.assign(match.cups[i], { key, abv: config.drinks[key].abv }));
    selectAll(match);
    const entry = match.last.entries.find(item => item.id === id);
    assert.deepEqual([entry.delta, entry.value], [delta, 20 + delta], keys.join('+'));
  }
});

test('hangover replaces one random card per nonempty hand with a fixed rank passive', () => {
  for (const size of [2, 3, 4]) {
    const match = fixture({ speed: size === 3 ? 'fast' : 'normal', cap: 94 }, size);
    match.chooseRules = () => ['hangover'];
    const before = match.players.map((p, i) => {
      p.intox = 80;
      p.hand = i === 0 ? [] : Array.from({length: i + 1}, () => match.card('cool'));
      return p.hand.map(c => c.uid);
    });
    firstRound(match);
    for (const [index, p] of match.players.entries()) {
      const {cards} = match.view(p.id).local;
      assert.equal(cards.length, before[index].length);
      assert.equal(cards.filter((c, i) => c.uid !== before[index][i]).length, index ? 1 : 0);
      const bad = cards.filter(c => c.id === 'badDrunk');
      assert.equal(bad.length, index ? 1 : 0);
      assert.equal(match.effects(p).length, bad.length);
      if (!index) continue;
      const [card] = bad;
      assert.equal(card.name, 'Bad Buzz');
      assert.ok(card.disabled && card.level === 0 && card.turns === 2 && card.target === 'passive');
      assert.match(card.details, /[+]1 per glass\. Rounds left: 2/);
      assert.throws(() => match.play(p, {card: card.uid}), /Passive card/);
    }
    assert.equal(match.canDraw('badDrunk'), false);
  }
});

test('hangover applies from the first drink per cup, survives chaos, expires after two settlements', () => {
  const match = fixture({cap: 94}, 2);
  match.chooseRules = () => ['hangover'];
  const [id] = firstRound(match);
  const p = match.player(id);
  const uid = p.hand.find(c => c.id === 'badDrunk').uid;
  const drink = () => {
    for (const cup of match.cups) { cup.key = 'hellmouth'; cup.abv = 1; }
    selectAll(match);
    return match.last.entries.find(e => e.id === id).delta;
  };
  p.turn.need = 2;
  assert.equal(drink(), 4);
  match.chooseRules = () => ['chaos'];
  match.continue();
  const retained = match.view(id).local.cards.find(c => c.uid === uid);
  assert.equal(retained.turns, 1);
  assert.match(retained.details, /left: 1/);
  assert.equal(drink(), 2);
  assert.equal(match.effects(p).length, 0);
  assert.ok(!p.hand.some(c => c.id === 'badDrunk'));
  match.chooseRules = () => [];
  match.continue();
  assert.equal(drink(), 1);
});

test('hangover preserves overflow, stacks by hand slot, ends on discard and survives reset', () => {
  const match = fixture({cap: 94}, 2);
  const [id] = firstRound(match);
  match.rules = ['hangover'];
  match.rng = max => max - 1;
  const p = match.player(id);
  p.hand = Array.from({length: 7}, () => match.card('cool'));
  p.hand[0] = { ...match.card('badDrunk'), level: 0, turns: 1 };
  p.hand[1] = match.card('reset');
  match.draw(p, [{ ...match.card('liver'), level: 3, turns: 2 }]);
  match.beginActions();
  const bad = p.hand[7];
  assert.equal(bad.id, 'badDrunk');
  assert.equal(match.view(id).local.discardNeed, 1);
  assert.deepEqual(match.effects(p).map(e => e.amount), [1, 1]);
  match.act(id, {type: 'discard', card: bad.uid});
  assert.deepEqual(match.effects(p).map(e => e.amount), [1]);
  p.intox = 14;
  match.act(id, {type: 'play', card: p.hand[1].uid});
  assert.deepEqual(match.effects(p).map(e => e.amount), [1]);
});

test('liver counts toward the hand limit and discarding it removes its effect immediately', () => {
  const match = fixture({ cap: 94 }, 2);
  const [id] = firstRound(match);
  const p = match.player(id);
  p.hand = Array.from({ length: 7 }, () => match.card('cool'));
  const liver = { ...match.card('liver'), level: 3, turns: 2 };
  match.draw(p, [liver]);
  assert.equal(match.view(id).local.discardNeed, 1);
  assert.equal(match.effects(p).at(-1).amount, -4);
  match.act(id, { type: 'discard', card: liver.uid });
  assert.equal(match.effects(p).some(e => e.name === "Demon's Liver"), false);
});

test('bell hits accumulate without blocking play, and the last available cup ends actions', () => {
  const match = fixture({ cap: 94 });
  const [first, second, third] = firstRound(match);
  const p = match.player(first);
  match.rules = [];
  match.limitedCard = null;
  p.intox = 50;
  p.hand = Array.from({ length: 6 }, () => match.card('bell'));
  match.rng = () => 0; // Force consecutive hits even at the new 70% cap.
  while (p.hand.length) match.act(first, { type: 'play', card: p.hand[0].uid });
  match.act(first, { type: 'select', cup: 1 });
  assert.equal(match.player(second).turn.need, 7);
  assert.equal(match.player(second).turn.forbidden, false);
  match.player(second).intox = 2;
  match.player(second).hand = [match.card('check')];
  match.act(second, { type: 'play', card: match.player(second).hand[0].uid, cup: 2 });
  assert.equal(match.player(second).turn.need, 7);
  match.cups.forEach(cup => { cup.abv = 1; });
  selectAll(match);
  assert.equal(match.phase, 'result');
  const summary = match.last.entries.find(entry => entry.id === second);
  assert.equal(summary.cups.length, 6);
  assert.equal(summary.animationCups, 2);
  assert.equal(summary.delta, 6);
  assert.equal(match.last.entries.find(entry => entry.id === third).cups.length, 0);
});

test('each hammer replaces one cup, other cards lock and zero hands off exactly once', () => {
  for (const finish of ['hammer', 'select', 'timeout']) {
    const match = fixture({cap: 94});
    const [first, second, third] = firstRound(match);
    match.rules = [];
    match.rng = () => 0;
    const p = match.player(first), q = match.player(second);
    p.intox = 50;
    p.hand = [match.card('bell'), match.card('bell')];
    while (p.hand.length) match.act(first, {type: 'play', card: p.hand[0].uid});
    match.act(first, {type: 'select', cup: 1});
    q.intox = 26;
    q.hand = ['hammer','hammer','hammer','check'].map(k => match.card(k));
    const smash = cup => match.act(second, {type: 'play', card: q.hand[0].uid, cup});
    assert.equal(q.turn.need, 3);
    smash(2);
    assert.equal(match.active, second);
    assert.equal(q.turn.need, 2);
    assert.equal(match.view(second).local.cards[0].disabled, '');
    assert.throws(() => match.act(second, {type: 'play', card: q.hand.at(-1).uid, cup: 3}), /Breakthrough/);
    assert.throws(() => smash(2), /hasn't been taken/);
    assert.equal(q.turn.need, 2);
    smash(3);
    assert.equal(q.turn.need, 1);
    if (finish === 'hammer') smash(4);
    else if (finish === 'timeout') match.timeoutTurn(second);
    else match.act(second, {type: 'confirm-cups', cups: [4]});
    assert.equal(q.turn.need, finish === 'hammer' ? 0 : 1);
    assert.equal(q.turn.takes.length, q.turn.need);
    assert.equal(match.active, third);
    assert.equal(match.player(third).turn.forbidden, true);
    assert.equal(q.turn.rewards, finish === 'hammer' ? 3 : 2);
  }
});

test('hammer settles immediately when no cup remains despite a larger requirement', () => {
  const match = fixture({cap: 94}, 2);
  const [id] = firstRound(match);
  match.rules = [];
  const p = match.player(id);
  p.turn.need = 3;
  p.hand = [match.card('hammer')];
  p.intox = 4;
  match.cups.slice(1).forEach(cup => { cup.broken = true; });
  match.act(id, {type:'play', card:p.hand[0].uid, cup:1});
  assert.equal(match.phase,'result');
  assert.equal(match.last.entries.find(e => e.id === id).cups.length,0);
});

test('cup confirmation validates the full selection before locking any cup', () => {
  const match = fixture({ cap: 94 });
  const [first, second] = firstRound(match);
  const player = match.player(first);
  player.turn.need = 2;
  match.cups[1].broken = true;
  assert.throws(() => match.act(first, { type: 'confirm-cups', cups: [1] }), /number of glasses required/);
  assert.throws(() => match.act(first, { type: 'confirm-cups', cups: [1, 1] }), /number of glasses required/);
  assert.throws(() => match.act(first, { type: 'confirm-cups', cups: [1, 2] }), /can no longer be taken/);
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
  assert.equal(match.last.entries[0].status, 'Eliminated');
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

test('kiss checks all four current-cap thresholds and replaces the entire post-draw hand', () => {
  for (const [level, offset] of [6, 4, 2, 1].entries()) {
    const match = fixture({cap: 54}, 2);
    match.chooseRules = () => [];
    const [id, other] = firstRound(match);
    const player = match.player(id);
    player.capLoss = 3;
    player.capBonus = 1;
    const cap = match.cap(player);
    player.hand = [match.card('kiss'), match.card('check'), match.card('cool')];
    player.intox = cap - offset - 1;
    assert.equal(match.cardLevel(player, 'kiss').level, level - 1);
    player.intox++;
    assert.equal(match.cardLevel(player, 'kiss').level, level);
    assert.equal(match.view(id).local.cards[0].required, cap - offset);
    match.rules = ['fog'];
    assert.equal(match.cardLevel(player, 'kiss').level, -1);
    match.rules = [];
    match.act(id, { type: 'play', card: player.hand[0].uid, target: other });
    for (const c of match.cups) Object.assign(c, {key: 'hellmouth', abv: 1});
    selectAll(match);
    assert.equal(player.intox, cap - offset);
    assert.deepEqual(player.hand.map(c => c.id), Array(level + 2).fill('check'));
    assert.equal(match.view(id).local.rewards.cards.length, level + 2);
  }
});

test('reset replaces only its own slot and grants the exact number of checks', () => {
  for (const [rank, gate] of [2, 14, 26, 38].entries()) {
    const match = fixture({cap: 94}, 3);
    match.chooseRules = () => [];
    const [id] = firstRound(match);
    const p = match.player(id);
    p.intox = gate;
    const liver = { ...match.card('liver'), level: 1, turns: 1 };
    const other = match.card('bless');
    const reset = match.card('reset');
    p.hand = [other, reset, liver];
    match.rng = () => 2;
    match.act(id, {type: 'play', card: reset.uid});
    assert.deepEqual(p.hand.map(c => c.id), ['bless', 'cool', 'liver', ...Array(rank).fill('check')]);
    assert.equal(p.hand[0], other);
    assert.equal(p.hand[2], liver);
    assert.equal(liver.turns, 1);
    assert.equal(new Set(p.hand.map(c => c.uid)).size, p.hand.length);
    assert.ok(p.hand.every(c => c.uid !== reset.uid));
  }
});

test('one ban applies across seats, all copies and newly granted cards, then clears', () => {
  assert.ok(config.partyRulePool.includes('ban'));
  for (const size of [2, 3, 4]) {
    const match = fixture({cap:94}, size);
    match.chooseRules = () => ['ban'];
    match.randomCard = () => match.card('check');
    const [first] = firstRound(match);
    for (const p of match.players) {
      p.intox = p.id === first ? 26 : 2;
      p.hand = [match.card('check'), match.card('check'), match.card('reset')];
      const state = match.view(p.id);
      assert.equal(state.local.bannedCard.id, 'check');
      assert.equal(state.local.bannedCard.level, p.id === first ? 2 : 0);
      assert.equal(state.local.limitedCard, undefined);
      assert.equal(state.roundBanCard, 'Check');
      assert.match(state.rules[0].description, /Check/);
      assert.equal(match.cardProblem(p, 'reset'), '');
      for (const card of p.hand.slice(0, 2)) assert.throws(() => match.play(p, {card: card.uid, cup:1}), /banned for everyone/);
    }
    const p = match.player(first);
    match.act(first, {type:'play',card:p.hand[2].uid});
    assert.equal(p.hand.length, 5);
    assert.ok(match.view(first).local.cards.every(c => c.id === 'check' && c.disabled.includes('banned for everyone')));
    match.beginRound([first], 'penalty');
    assert.equal(match.view(first).local.bannedCard, undefined);
    assert.equal(match.cardProblem(p, 'check'), '');
  }
});

test('reset overflow allows manual discard or keeps original slots at timeout', () => {
  for (const manual of [true,false]) {
    const match = fixture({cap:94},2);
    match.chooseRules = () => [];
    const [first, second] = firstRound(match);
    const p = match.player(first);
    p.intox = 38;
    p.hand = Array.from({length:7}, () => match.card('cool'));
    p.hand[3] = match.card('reset');
    match.randomCard = () => match.card('hammer');
    match.act(first,{type:'play',card:p.hand[3].uid});
    const kept = p.hand.slice(0,7);
    assert.equal(match.view(first).local.discardNeed,3);
    if (manual) match.act(first,{type:'discard-cards',cards: p.hand.slice(0,3).map(c=>c.uid)});
    match.timeoutTurn(first);
    assert.equal(match.active,second);
    assert.equal(p.hand.length,7);
    assert.equal(p.overflow,false);
    if (!manual) assert.deepEqual(p.hand,kept);
    else assert.ok(p.hand.slice(-3).every(c=>c.id==='check'));
  }
});

test('kiss forwards the running balance once in play order; bottles and draws stay with each drinker', () => {
  for (const [degrees, targets, expected] of [
    [[9,5], [1,null], [0,14]],
    [[9,5], [1,0], [14,0]],
    [[9,5,-3], [1,2,null], [0,0,11]],
    [[9,5,1], [1,2,0], [15,0,0]],
    [[9,5,1,5], [2,2,3,0], [20,0,0,0]],
    [[9,5,1,5], [1,0,3,2], [14,0,6,0]],
    [[-3,1,5], [1,2,null], [0,0,3]]
  ]) {
    const m = fixture({cap: 54}, degrees.length);
    m.chooseRules = () => [];
    const ids = firstRound(m);
    m.kissUnlocked = true;
    for (const [i, id] of ids.entries()) {
      const p = m.player(id);
      p.hand = [];
      if (targets[i] !== null) {
        p.intox = m.cap(p) - 6;
        p.hand.push(m.card('kiss'));
        m.act(id, {type:'play', card:p.hand[0].uid, target:ids[targets[i]]});
      }
      Object.assign(m.cups[i], {key:degrees[i] < 0 ? 'water' : i ? 'hellmouth' : 'spirit', abv:degrees[i]});
      m.act(id, {type:'select', cup:i+1});
    }
    assert.deepEqual(m.last.entries.map(e => e.delta), expected);
    for (const [i,id] of ids.entries()) {
      const rewards = m.view(id).local.rewards;
      assert.deepEqual(rewards.bottles, [m.cups[i].key]);
      assert.equal(m.totals.get(id).degrees, Math.max(0, degrees[i]));
      assert.equal(rewards.cards.length, targets[i] === null ? 1 : 2);
    }
  }
});

test('double grants a single check and independently rolls one Lv.1 liver at settlement', () => {
  for (const [rank, gate] of [2,14,26,38].entries()) {
    for (const roll of [0,9,10,19,20,29,30,99]) {
      const m = fixture({cap:94},2);
      m.chooseRules = () => [];
      const [id,other] = firstRound(m);
      const p = m.player(id);
      p.intox = gate;
      p.hand = [m.card('double')];
      m.cups.forEach(c => Object.assign(c,{key:'hellmouth',abv:5}));
      m.act(id,{type:'play',card:p.hand[0].uid});
      assert.equal(p.hand.length,0);
      assert.equal(p.turn.need,2);
      m.act(id,{type:'confirm-cups',cups:[1,2]});
      assert.equal(p.hand.length,0);
      m.rng = max => Math.min(roll,max-1);
      m.act(other,{type:'select',cup:3});
      const won = roll < rank*10;
      assert.equal(m.last.entries[0].delta,roll < [0,10,25,50][rank] ? 5 : 10);
      const extra = m.view(id).local.rewards.cards.filter(c=>!c.drink);
      assert.deepEqual(extra.map(c=>c.id), won ? ['check','liver'] : ['check']);
      assert.equal(p.hand.length, 3+Number(won));
      if (won) assert.deepEqual([p.hand.at(-1).level,p.hand.at(-1).turns],[0,2]);
    }
  }
});

test('additional private inspection uses 0/20/40/60 percent, including boundary rolls', () => {
  for (const [rank, gate] of [1,13,25,37].entries()) {
    for (const roll of [0,19,20,39,40,59,60]) {
      const m = fixture({cap:54},2);
      m.chooseRules = () => [];
      const [id,other] = firstRound(m);
      const p = m.player(id);
      p.intox = gate;
      p.hand = [m.card('check')];
      m.rng = max => Math.min(roll,max-1);
      m.act(id,{type:'play',card:p.hand[0].uid,cup:1});
      assert.equal(p.known.length,roll < 20*rank ? 2 : 1);
      assert.equal(m.view(other).cups.filter(c=>c.visible).length,0);
    }
  }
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
  assert.throws(() => match.act(a, { type: 'play', card: p.hand[0].uid, cup: 1 }), /can't be played in a penalty round/);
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
  assert.deepEqual(match.last.entries.map(entry => entry.status), ['Double Knockout', 'Double Knockout']);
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
  assert.equal(loser.status, 'Eliminated');
  assert.equal(loser.overkill, false);

  const duel = fixture({ mode: 'duel', stage: 2, bout: 2 }, 2);
  assert.equal(duel.view('1').players[1].cap, 42);
  assert.equal(duel.phase, 'deal');
  duel.act('0', { type: 'lock-in' });
  duel.act('0', { type: 'select', cup: 1 });
  assert.equal(duel.active, '1');
  assert.throws(() => duel.act('0', { type: 'select', cup: 2 }), /isn't your turn/);
  duel.act('1', { type: 'select', cup: 2 });
  assert.equal(duel.last.entries[1].cups.length, 1);
});

test('targeted awards count each active rule once, including ties but not previews', () => {
  const m = fixture({}, 3);
  m.chooseRules = () => ['double'];
  firstRound(m);
  for (const [i,rules] of [[0,['asta','decree']], [1,['last','favor']], [2,['limit','ban']]]) {
    m.anchor = m.players[i].id;
    m.rules = rules;
    m.view('0');
    m.beginActions();
    m.view('0');
    m.view('1');
  }
  m.end('0');
  const award = m.summary.leaders.ruleTarget;
  assert.equal(award.count,2);
  assert.deepEqual(award.players.map(p=>p.id),['0','1']);
});

test('match summary ranks actual cups and successful plays across rounds, including departed players', () => {
  const match = fixture({ cap: 94 }, 3);
  match.chooseRules = () => ['double'];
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
      assert.throws(() => match.act(id, { type: 'play', card: check.uid, cup: 99 }), /Choose a glass/);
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
      water: { count: 1, players: playerIds },
      ruleTarget: { count: 0, players: [] }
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
  assert.throws(() => match.act(id, { type: 'discard-cards', cards: [first.uid, first.uid] }), /cards to discard/);
  assert.throws(() => match.act(id, { type: 'discard-cards', cards: [first.uid, -1] }), /cards to discard/);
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
  const [, host] = await call('', { name: 'Host', settings: { cap: 34 } });
  const path = '/' + host.code;
  const seats = [host];
  for (let i = 1; i < 4; i++) {
    const [status, seat] = await call(path + '/join', { name: 'Player ' + (i + 1) });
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

test('human duel: private 5 choose 3, role checks and guest-first round after refreshing', () => {
  const m = fixture({mode:'duel', humanDuel:true}, 2);
  const [guest, fam] = m.players;
  assert.equal(m.view(fam.id).players[1].cap,168);
  assert.equal(m.coins,0);
  assert.equal(m.phase,'souls');
  assert.equal(m.view(fam.id).local.soulOptions,undefined);
  assert.equal(new Set(guest.soulOptions).size,5);
  assert.throws(()=>m.act(fam.id,{type:'duel-souls',choice:7}));
  for(const choice of [0,1,3,15,32,63]) assert.throws(()=>m.act(guest.id,{type:'duel-souls',choice}));
  guest.soulOptions=['charity','blessed','cursed1','drunkard','asmoretto'];
  m.act(guest.id,{type:'duel-souls',choice:7});
  assert.equal(guest.baseCap,44);
  assert.equal(guest.hand.length,3);
  m.coins=150;
  for(let round=1;round<=3;round++) {
    const menus=m.view(fam.id).local.duelMenus;
    assert.equal(m.view(guest.id).local.duelMenus,undefined);
    assert.notDeepEqual(menus[0],menus[1]);
    assert.deepEqual(m.view(guest.id).cups,[]);
    assert.throws(()=>m.act(guest.id,{type:'choose-menu',choice:1}));
    m.act(fam.id,{type:'choose-menu',choice:1});
    const balance=m.coins, famBalance=m.coinsFor(fam), credit=m.deckBonus(menus[1]);
    m.act(guest.id,{type:'reroll'});
    assert.equal(m.phase,'choose-menu');
    assert.equal(m.active,fam.id);
    assert.equal(m.coins,balance-50);
    assert.equal(m.coinsFor(fam),famBalance);
    assert.deepEqual(m.menus[1].offer,menus[1]);
    assert.notDeepEqual(m.menus[0].offer,menus[0]);
    assert.equal(m.view(guest.id).local.duelMenus,undefined);
    m.act(fam.id,{type:'choose-menu',choice:2});
    m.act(guest.id,{type:'lock-in'});
    assert.equal(m.coins,balance-50+credit);
    assert.equal(m.coinsFor(fam),famBalance+credit);
    assert.deepEqual(m.roundOffer,menus[1]);
    assert.equal(m.active,guest.id);
    assert.equal(m.canSwap(guest),true);
    assert.throws(()=>m.act(guest.id,{type:'reroll'}));
    m.act(guest.id,{type:'confirm-cups',cups:[1]});
    m.act(fam.id,{type:'confirm-cups',cups:[2]});
    assert.equal(m.coins,balance-50+credit+Math.max(0,m.cups[0].abv));
    assert.equal(m.coinsFor(fam),famBalance+credit+Math.max(0,m.cups[1].abv));
    m.continue();
  }
  assert.equal(m.phase,'souls');
  assert.equal(m.view(fam.id).local.soulOptions,undefined);
  assert.equal(m.view(guest.id).local.soulOptions.length,3);
  assert.throws(()=>m.act(fam.id,{type:'duel-souls',choice:1}));
  for (const choice of [0,3,7,8]) assert.throws(()=>m.act(guest.id,{type:'duel-souls',choice}));
  m.act(guest.id,{type:'duel-souls',choice:1});
  assert.equal(m.chosenSouls.size,4);
  assert.equal(m.phase,'choose-rule');
  assert.equal(m.view(guest.id).local.duelRules,undefined);
  assert.equal(new Set(m.rulePool).size,3);
  m.rulePool=['ban','double','triple'];
  m.act(fam.id,{type:'choose-rule',choice:1});
  assert.equal(m.view(guest.id).rerollCost,100);
  m.coins=99;
  assert.throws(()=>m.act(guest.id,{type:'change-rule'}),/Not enough coins/);
  assert.equal(m.coins,99);
  assert.deepEqual(m.rules,['ban']);
  m.coins=100;
  m.act(guest.id,{type:'change-rule'});
  assert.equal(m.coins,0);
  assert.equal(m.phase,'choose-rule');
  assert.notEqual(m.rulePool[0],'ban');
  assert.deepEqual(m.rulePool.slice(1),['double','triple']);
  m.rulePool=['decree','double','triple'];
  m.act(fam.id,{type:'choose-rule',choice:1});
  m.coins=199;
  assert.throws(()=>m.act(guest.id,{type:'change-rule'}));
  assert.equal(m.coins,199);
  m.coins=200;
  m.act(guest.id,{type:'change-rule'});
  assert.equal(m.coins,0);
  assert.equal(m.phase,'choose-rule');
  assert.deepEqual(m.rulePool.slice(1),['double','triple']);
  assert.ok(!['decree','double','triple'].includes(m.rulePool[0]));
  assert.deepEqual(m.view(guest.id).rules,[]);
  assert.equal(m.view(guest.id).local.duelRules,undefined);
  assert.throws(()=>m.act(guest.id,{type:'lock-in'}));
  for(const choice of [2,3,1,2]){
    const before=[...m.rulePool];
    m.act(fam.id,{type:'choose-rule',choice});
    const price=m.view(guest.id).rerollCost;
    if(before[choice-1]==='double') assert.equal(price,200);
    if(before[choice-1]==='triple') assert.equal(price,300);
    m.coins=price;
    m.act(guest.id,{type:'change-rule'});
    assert.equal(m.coins,0);
    assert.equal(m.active,fam.id);
    assert.equal(m.phase,'choose-rule');
    assert.ok(!before.includes(m.rulePool[choice-1]));
    before.forEach((key,i)=>{ if(i!==choice-1)assert.equal(m.rulePool[i],key); });
  }
  m.act(fam.id,{type:'choose-rule',choice:1});
  m.act(guest.id,{type:'lock-in'});
  assert.equal(m.phase,'choose-menu');
});

test('human duel: every three drinks, no duplicate ranks, exhaust all 18 names',()=>{
  const m=fixture({mode:'duel',humanDuel:true},2);
  const [guest,fam]=m.players;
  assert.deepEqual(m.players.map(p=>p.lives),[1,1]);
  guest.soulOptions=['charity','cursed2','drunkard','miser','blessed'];
  m.act(guest.id,{type:'duel-souls',choice:7});
  const total=m.totals.get(guest.id);
  total.drinks=2;
  m.act(fam.id,{type:'choose-menu',choice:1});
  m.act(guest.id,{type:'lock-in'});
  m.rules=['double'];
  m.cups[0].key='water';m.cups[0].abv=0;
  m.act(guest.id,{type:'confirm-cups',cups:[1]});
  m.act(fam.id,{type:'confirm-cups',cups:[2]});
  m.continue();
  assert.equal(total.drinks,2);
  assert.equal(m.phase,'choose-menu');
  total.drinks=48;
  m.beginRound();
  const round=m.round;
  for(let remaining=15;remaining>0;remaining--){
    assert.equal(m.phase,'souls');
    assert.equal(m.round,round);
    const options=m.view(guest.id).local.soulOptions;
    assert.equal(options.length,Math.min(3,remaining));
    assert.equal(new Set(options.map(s=>s.key)).size,options.length);
    assert.ok(options.every(s=>!m.chosenSouls.has(s.key)&&!s.key.startsWith('cursed')));
    const before=guest.hand.length;
    m.act(guest.id,{type:'duel-souls',choice:1});
    if(options[0].key==='blessed') assert.equal(guest.hand.length,before+1);
  }
  assert.equal(m.chosenSouls.size,18);
  assert.ok(m.chosenSouls.has('hope')&&m.chosenSouls.has('charity'));
  assert.equal(m.phase,'choose-menu');
  m.beginRound();
  assert.equal(m.phase,'choose-menu');
});

test('human duel: first knockout ends the game, simultaneous knockouts restore one life',()=>{
  for(const out of [[true,false],[false,true],[true,true]]){
    const m=fixture({mode:'duel',humanDuel:true},2);
    m.act('0',{type:'duel-souls',choice:7});
    m.act('1',{type:'choose-menu',choice:1});
    m.act('0',{type:'lock-in'});
    for(let i=0;i<2;i++)m.cups[i].abv=out[i]?200:0;
    m.act('0',{type:'confirm-cups',cups:[1]});
    m.act('1',{type:'confirm-cups',cups:[2]});
    if(out.every(Boolean)){
      assert.equal(m.phase,'result');
      assert.deepEqual(m.players.map(p=>p.lives),[1,1]);
    }else{
      assert.equal(m.phase,'ended');
      assert.equal(m.winner,out[0]?'1':'0');
    }
  }
});

test('duel designation reveals the guest hand only after lock-in, targets every copy and follows swaps',()=>{
  for (const rule of ['limit','ban']) {
    const m=fixture({mode:'duel',humanDuel:true},2);
    const [guest,fam]=m.players;
    guest.soulOptions=['cursed1','charity','drunkard','hope','faith'];
    m.demonGlassProgress=3;
    m.act('0',{type:'duel-souls',choice:7});
    guest.intox=20;
    guest.hand=[m.card('check'),m.card('cool'),m.card('check'),{...m.card('liver'),turns:2,level:0}];
    m.rulePool=[rule,'water','spirit'];
    const see=()=>m.view(fam.id).local;
    assert.equal(m.view(fam.id).players[0].cards,4);
    assert.equal(see().candidates,undefined);
    m.act('1',{type:'choose-rule',choice:1});
    assert.equal(see().candidates,undefined);
    m.act('0',{type:'lock-in'});
    assert.deepEqual(see().candidates.map(c=>c.id),['check','cool','check','liver']);
    assert.deepEqual(see().cards,[]);
    assert.deepEqual(m.view('0').local.candidates,[]);
    assert.equal(see().duelMenus,undefined);
    assert.throws(()=>m.act('0',{type:'designate-card',choice:1}));
    for(const choice of [0,-1,4,5,1.5]) assert.throws(()=>m.act('1',{type:'designate-card',choice}));
    for(const type of ['lock-in','refresh-options','choose-menu']) assert.throws(()=>m.act('1',{type,choice:1}));
    m.act('1',{type:'designate-card',choice:3});
    assert.throws(()=>m.act('1',{type:'designate-card',choice:2}));
    assert.equal(see().duelMenus.length,2);
    m.act('1',{type:'choose-menu',choice:1});
    m.coins=500;
    m.act('0',{type:'reroll'});
    m.act('1',{type:'choose-menu',choice:2});
    m.act('0',{type:'lock-in'});
    assert.equal(see()[rule==='limit'?'limitedCard':'bannedCard'].id,'check');
    const disabled=()=>m.view('0').local.cards.map(c=>!!c.disabled);
    assert.deepEqual(disabled(),rule==='limit'?[false,true,false,true]:[true,false,true,true]);
    m.randomCard=()=>m.card('check');
    m.act('0',{type:'swap-card',card:guest.hand[1].uid});
    assert.equal(see().candidates[1].id,'check');
    assert.equal(disabled()[1],rule==='ban');
    m.beginRound();
    assert.equal(see().candidates,undefined);
    assert.equal(m.limitedCard,null);
    assert.equal(m.bannedCard,null);
  }
});

test('duel designation allows continuing if the guest has no active card',()=>{
  for (const passive of [false,true]){
    const m=fixture({mode:'duel',humanDuel:true},2);
    m.demonGlassProgress=3;
    m.act('0',{type:'duel-souls',choice:7});
    m.rulePool=['limit','water','spirit'];
    m.players[0].hand=passive?[{...m.card('badDrunk'),level:0,turns:2}]:[];
    m.act('1',{type:'choose-rule',choice:1});
    m.act('0',{type:'lock-in'});
    assert.equal(m.view('1').local.candidates.length,Number(passive));
    m.act('1',{type:'designate-card',choice:0});
    assert.equal(m.view('1').local.duelMenus.length,2);
    assert.equal(m.limitedCard,null);
  }
});

test('duel menu replenishment preserves the unselected deal and pays once after acceptance',()=>{
  for(const rule of ['armageddon','sudden','water','spirit','asta','decree']){
    const m=fixture({mode:'duel',humanDuel:true},2);
    m.demonGlassProgress=3;
    m.act('0',{type:'duel-souls',choice:7});
    m.rng=()=>0;
    m.rulePool=[rule,'double','triple'];
    m.act('1',{type:'choose-rule',choice:1});
    m.act('0',{type:'lock-in'});
    m.coins=500;
    for(const index of [0,1,1,0,0,1]){
      const before=[...m.menus], balance=m.coins;
      m.act('1',{type:'choose-menu',choice:index+1});
      m.act('0',{type:'reroll'});
      assert.equal(m.coins,balance-50);
      assert.equal(m.duelCoins.femme,0);
      assert.equal(m.menus[1-index],before[1-index]);
      for(const old of before) assert.notDeepEqual(m.menus[index].offer,old.offer);
      const offer=m.menus[index].offer;
      if(rule==='armageddon') assert.ok(offer.every(d=>['water','spirit'].includes(d.key)));
      if(rule==='sudden') assert.ok(offer.every(d=>d.abv>=5));
      if(['water','spirit','asta'].includes(rule)) assert.ok(offer.some(d=>d.key===rule));
      assert.equal(m.active,'1');
      assert.deepEqual(m.view('0').offer,[]);
      assert.equal(m.view('0').menuReward,undefined);
      assert.throws(()=>m.act('0',{type:'reroll'}));
    }
    const final=m.menus[0];
    m.act('1',{type:'choose-menu',choice:1});
    m.act('0',{type:'lock-in'});
    assert.equal(m.cups,final.cups);
    assert.equal(m.coins,200+final.reward);
    assert.equal(m.duelCoins.femme,final.reward);
  }
});

test('duel spending: repeated private refresh, guest price and cursed swap',()=>{
  for(const [key,factor] of [['water',1],['double',2],['triple',3]]) {
    const m=fixture({mode:'duel',humanDuel:true},2);
    const [guest,fam]=m.players;
    guest.soulOptions=['charity','cursed1','hope','faith','order'];
    m.demonGlassProgress=3;
    m.act('0',{type:'duel-souls',choice:7});
    m.duelCoins={guest:0,femme:450};
    assert.throws(()=>m.act('0',{type:'refresh-options'}));
    for(let i=0;i<3;i++){
      assert.equal(m.view('1').rerollCost,100);
      m.act('1',{type:'refresh-options'});
      assert.equal(new Set(m.rulePool).size,3);
      assert.equal(m.view('0').local.duelRules,undefined);
    }
    assert.equal(m.coinsFor(fam),150);
    m.rulePool=[key,'ban','decree'];
    m.act('1',{type:'choose-rule',choice:1});
    m.act('0',{type:'lock-in'});
    for(let i=0;i<3;i++){
      assert.equal(m.view('1').rerollCost,50);
      m.act('1',{type:'refresh-options'});
      assert.equal(m.menus.length,2);
    }
    const menus=m.menus;
    assert.throws(()=>m.act('1',{type:'refresh-options'}));
    assert.equal(m.menus,menus);
    assert.equal(m.coinsFor(fam),0);
    m.act('1',{type:'choose-menu',choice:1});
    assert.equal(m.view('0').rerollCost,50*factor);
    assert.throws(()=>m.act('0',{type:'reroll'}));
    assert.equal(m.menuIndex,0);
    m.coins=50*factor;
    m.act('0',{type:'reroll'});
    assert.equal(m.phase,'choose-menu');
    assert.equal(m.coins,0);
    assert.equal(m.coinsFor(fam),0);
    m.act('1',{type:'choose-menu',choice:2});
    m.act('0',{type:'lock-in'});
    assert.equal(m.coins,menus[1].reward);
    assert.equal(m.coinsFor(fam),menus[1].reward);
    assert.throws(()=>m.act('0',{type:'reroll'}));
    assert.equal(m.view('0').local.cost,100*factor);
    const card=guest.hand[0].uid;
    m.coins=100*factor-1;
    assert.throws(()=>m.act('0',{type:'swap-card',card}));
    assert.equal(guest.hand[0].uid,card);
    m.coins++;
    assert.throws(()=>m.act('0',{type:'swap-card',card:-1}));
    assert.equal(m.coins,100*factor);
    m.act('0',{type:'swap-card',card});
    assert.equal(m.coins,0);
    assert.equal(m.coinsFor(fam),menus[1].reward);
    assert.equal(m.canSwap(guest),false);
  }
});

test('duel menu with a 1.5 multiplier stays integer-only on the wire',()=>{
  const m=fixture({mode:'duel',humanDuel:true},2);
  const ids=Object.keys(config.drinks);
  const drinks=[2,2,5].map(i=>({key:ids[i-1],abv:config.drinks[ids[i-1]].abv}));
  assert.deepEqual(m.deckBreakdown(drinks),{base:11,special:5,sameCount:2,reward:24});
});

test('Build 27430232 CalcDrinkDeckBonus, discard payout and wallet cap',()=>{
  const m=fixture({mode:'duel',humanDuel:true},2);
  const ids=Object.keys(config.drinks);
  for(const [a,b,c,bonus] of [[1,2,3,3],[1,1,1,6],[5,6,7,36],[1,1,2,10],[1,2,2,16],[2,8,10,50],[3,3,3,0],[3,3,4,4],[5,5,2,25],[8,9,10,60]]) {
    for(const [rules,mult] of [[[],1],[['double'],2],[['triple'],3]]) {
      m.rules=rules;
      const drinks=[a,b,c].map(i=>({key:ids[i-1],abv:config.drinks[ids[i-1]].abv*mult}));
      assert.equal(m.deckBonus(drinks),bonus*mult);
    }
  }
  m.rules=[];
  m.act('0',{type:'duel-souls',choice:7});
  m.act('1',{type:'choose-menu',choice:1});
  m.act('0',{type:'lock-in'});
  const guest=m.players[0];
  m.draw(guest,Array.from({length:8-guest.hand.length},()=>m.card('check')));
  const before=m.coins;
  m.act(guest.id,{type:'discard-cards',cards:[guest.hand[0].uid]});
  assert.equal(m.coins,before+20);
  m.credit(999);
  assert.equal(m.coins,999);
});

test('human duel: miser doubles income only, including the menu preview',()=>{
  const m=fixture({mode:'duel',humanDuel:true},2);
  m.rng=n=>n-1;
  m.players[0].soulOptions=m.drawSoulOptions(5);
  assert.equal(m.view('0').local.soulOptions[0].key,'miser');
  m.demonGlassProgress=3;
  m.act('0',{type:'duel-souls',choice:7});
  m.rulePool=['decree','double','triple'];
  m.act('1',{type:'choose-rule',choice:1});
  m.coins=200;
  m.act('0',{type:'change-rule'});
  assert.equal(m.coins,0);
  m.act('1',{type:'choose-rule',choice:3});
  m.act('0',{type:'lock-in'});
  assert.equal(m.view('0').discardReward,120);
  assert.equal(m.deckBonus(Array(3).fill({key:Object.keys(config.drinks)[0],abv:3})),36);
  const reward=m.view('1').local.duelRewards[0];
  m.act('1',{type:'choose-menu',choice:1});
  assert.equal(m.view('0').menuReward,reward);
  m.act('0',{type:'lock-in'});
  assert.equal(m.coins,reward);
});

test('human duel: full menu payouts and per-drinker ABV before status effects',()=>{
  for (const [rule, mult, miser] of [['decree',1,false],['double',2,false],['triple',3,true]]) {
    const m=fixture({mode:'duel',humanDuel:true},2);
    const [guest,fam]=m.players;
    guest.soulOptions=['charity','hope',miser?'miser':'faith','justice','order'];
    m.act('0',{type:'duel-souls',choice:7});
    m.rules=[rule];
    m.prepareMenus();
    m.act('1',{type:'choose-menu',choice:1});
    const reward=m.view('0').menuReward;
    m.act('0',{type:'lock-in'});
    assert.deepEqual(m.duelCoins,{guest:reward,femme:reward});
    m.fillCups(['hellquila','water','hellmouth']);
    guest.turn.need=2;
    const id=key=>m.cups.find(c=>c.key===key).id;
    m.act('0',{type:'confirm-cups',cups:[id('water'),id('hellquila')]});
    assert.deepEqual(m.duelCoins,{guest:reward,femme:reward});
    m.act('1',{type:'confirm-cups',cups:[id('hellmouth')]});
    const factor=mult*(miser?2:1);
    assert.deepEqual(m.duelCoins,{guest:reward+5*factor,femme:reward+factor});
    if(rule==='decree') assert.equal(fam.intox,0);
  }
});

test('human duel: water pays zero, balances capped separately',()=>{
  const m=fixture({mode:'duel',humanDuel:true},2);
  m.act('0',{type:'duel-souls',choice:7});
  m.act('1',{type:'choose-menu',choice:1});
  m.act('0',{type:'lock-in'});
  m.duelCoins={guest:7,femme:997};
  m.fillCups(['water','spirit','hellquila']);
  const id=key=>m.cups.find(c=>c.key===key).id;
  m.act('0',{type:'confirm-cups',cups:[id('water')]});
  m.act('1',{type:'confirm-cups',cups:[id('spirit')]});
  assert.deepEqual(m.duelCoins,{guest:7,femme:999});
});

test('human duel: original victory reward and ten-point overkill boundary',()=>{
  for(const [overflow,expected] of [[0,336],[9,354],[10,406],[11,413]]) {
    const m=fixture({mode:'duel',humanDuel:true},2);
    m.act('0',{type:'duel-souls',choice:7});
    m.act('1',{type:'choose-menu',choice:1});
    m.act('0',{type:'lock-in'});
    m.players[1].intox=167;
    m.cups[0].abv=0;
    m.cups[1].abv=1+overflow;
    m.act('0',{type:'confirm-cups',cups:[1]});
    m.act('1',{type:'confirm-cups',cups:[2]});
    assert.equal(m.winner,'0');
    assert.equal(m.victoryIncome,expected);
  }
});
