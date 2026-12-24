import { readFileSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { renderEffects } from './effects.mjs';

const mode = process.argv[2];
if (process.argv.length > 3 || ![undefined, '--check', '--reviewed'].includes(mode)) {
  throw new Error('Usage: node make-match.mjs [--check | --reviewed]');
}
const read = path => readFileSync(new URL(path, import.meta.url), 'utf8').replace(/\r\n/g, '\n');
const source = read('../../engine.mjs');
const rules = JSON.parse(read('../../rules.json'));
const guide = read('../MULTIPLAYER-RULES.md');
const comparison = read('../EFFECTS-COMPARISON.md');
const html = renderEffects(comparison, rules);
const engine = source
  .replace(/^import .*;[\r\n]+/gm, '')
  .replace(/export const config = .*;/, 'const config = ' + JSON.stringify(rules) + ';')
  .replace('const rand = (max) => randomInt(max);', 'const rand = (max) => Math.floor(Math.random() * max);')
  .replace(/^export /gm, '');
if (/^(import|export) |\brandomInt\(/m.test(engine)) throw new Error('Unexpected runtime dependency');

const adapter = `
let nativeMatch;
let version = 0;
let lastRolls;
let portraits;
let trickQueue;
let playedCards;
let playedRound;
let delayedKisses;
let nextTrick;
let resultVersion;
let resultReady;
let performanceVersion;
let performanceReady;
let resultRevealed;
function showTrick(cue) {
  trickQueue.push({ ...cue, sequence: ++nextTrick, votes: [], skipped: false });
  if (trickQueue.length > 12) trickQueue.shift();
  const round = cue.round + ':' + cue.roundKind;
  if (playedRound !== round) {
    playedRound = round;
    playedCards = {};
  }
  const card = config.cards[cue.kind];
  if (card) (playedCards[cue.player] ??= []).push({
    kind: cue.kind, level: cue.level, name: card.name, description: card.description,
    details: nativeMatch.cardDetails(cue.kind, cue.level)
  });
}
function winnerDice() {
  return nativeMatch.phase === 'dice' && nativeMatch.dice?.kind === 'win';
}
function updateResult(previousResult) {
  const showPerformance = ['result', 'ended'].includes(nativeMatch.phase) || winnerDice();
  if (nativeMatch.last !== previousResult) {
    for (const cue of delayedKisses) showTrick(cue);
    delayedKisses = [];
    for (const cue of trickQueue) updateSkip(cue);
    if (nativeMatch.last && showPerformance) {
      performanceVersion = version + 1;
      performanceReady = new Set();
      resultRevealed = false;
    }
  }
  if (!showPerformance) performanceVersion = null;
  if (nativeMatch.phase !== 'result') resultVersion = null;
  else if (!resultVersion || nativeMatch.last !== previousResult) {
    resultVersion = version + 1;
    resultReady = new Set();
  }
}

function meterStatuses(match, player, view) {
  if (player.departed) return [];
  const badges = [];
  const add = (key, short, name, detail) => badges.push({ key, short, name, detail });
  const actingRound = view.phase === 'act' && view.order.includes(player.id);
  if (view.phase === 'result' || view.phase === 'ended') {
    const result = view.last?.round === view.round && view.last?.kind === view.kind &&
      view.last.entries.find(entry => entry.id === player.id);
    if (result?.status) {
      add('result', result.status === 'Double Knockout' ? 'Draw' : result.status, result.status, 'Status after this round settled');
    }
  }
  if (player.lives <= 0) return badges;
  if (actingRound && player.id === match.anchor && match.has('last')) {
    add('protect', 'Safe', 'Last Call', 'Only an Overkill can knock this player out this round.');
  }
  if (actingRound && player.id === match.anchor && match.has('decree')) {
    add('decree', 'Reversed', "Demon's Decree", 'Intoxication from drinking is reversed this round.');
  }
  if (actingRound && player.turn.forbidden) {
    add('blocked', 'No cards', 'Cards blocked', "Can't play cards this round.");
  }
  if (actingRound && player.turn.bells) {
    add('bell', 'Multi', 'Bell of Confusion', 'Must choose ' + player.turn.need + ' glasses this round.');
    badges[badges.length - 1].count = player.turn.bells;
  } else if (actingRound && player.turn.need > 1) {
    add('cups', 'Multi', 'Multiple glasses', 'Must choose ' + player.turn.need + ' glasses this round.');
  }
  for (const [key, short, name] of [['liver', 'Liver', "Demon's Liver"], ['hangover', 'Bad Buzz', 'Bad Buzz']]) {
    const effects = match.effects(player).filter(effect => effect.name === name);
    if (!effects.length) continue;
    const amount = effects.reduce((sum, effect) => sum + effect.amount, 0);
    const nextExpiry = Math.min(...effects.map(effect => effect.turns));
    const effect = key === 'liver' ? 'Blocks up to ' + (-amount) + ' intoxication per glass, down to 0' : 'Intoxication +' + amount + ' per glass';
    add(key, short, name, 'Stacks: ' + effects.length + '. ' + effect +
      '. Settlements until the next stack expires: ' + nextExpiry + '.');
  }
  if (player.overkill > 0) {
    add('overkill', 'Max down', 'Overkill penalty', 'Max intoxication lost to Overkills this match: ' + player.overkill + '.');
  }
  return badges;
}
function continueWhenReady() {
  if (nativeMatch.phase !== 'result' || (performanceVersion && !resultRevealed) ||
    !nativeMatch.connected().every((player) => resultReady.has(player.id))) return false;
  nativeMatch.continue();
  return true;
}
function revealWhenReady() {
  if (!performanceVersion || resultRevealed ||
    !nativeMatch.connected().every((player) => performanceReady.has(player.id))) return false;
  resultRevealed = true;
  return true;
}
function updateSkip(cue) {
  if (cue.skipped) return;
  const living = nativeMatch.living();
  cue.votes = cue.votes.filter(id => living.some(player => player.id === id));
  cue.skipped = cue.votes.length >= Math.max(1, living.length - 1);
}
globalThis.phantomMatch = {
  start(mode, roster, cap, stage, bout) {
    const players = JSON.parse(roster);
    const speed = mode === 'fast' || mode === 'drunkfast' ? 'fast' : 'normal';
    const guestEntry = players.find(player => player.guest === true) || players[1];
    const femmeEntry = players.find(player => player.guest !== true) || players[0];
    const match = new Match({ mode: mode === 'drunkfast' ? 'drunk' : mode, speed, cap, stage, bout,
      humanDuel: mode === 'duel', coins: players[0]?.coins,
      guestCoins: guestEntry?.coins, femmeCoins: femmeEntry?.coins, manualDeal: false });
    const actionOrder = mode === 'duel' && !players[0].guest ? [...players].reverse() : players;
    for (const { id, name } of actionOrder) {
      match.addPlayer(id, name || (mode === 'duel' && id === actionOrder[1].id ? 'Femme' : 'Guest ' + id));
    }
    match.hostId = 1;
    match.act(1, { type: 'start' });
    nativeMatch = match;
    portraits = Object.fromEntries(players.map((player) => [player.id, player.portrait]));
    lastRolls = {};
    trickQueue = [];
    playedCards = {};
    playedRound = null;
    delayedKisses = [];
    nextTrick = 0;
    resultVersion = null;
    performanceVersion = null;
    resultRevealed = true;
    return ++version;
  },
  disconnect(seat) {
    const previousResult = nativeMatch.last;
    nativeMatch.disconnect(seat);
    for (const cue of trickQueue) updateSkip(cue);
    updateResult(previousResult);
    revealWhenReady();
    if (continueWhenReady()) updateResult(nativeMatch.last);
    return ++version;
  },
  timeout(seat, revision) {
    if (revision !== version) throw new Error('That turn has already ended.');
    const previousResult = nativeMatch.last;
    nativeMatch.timeoutTurn(seat);
    updateResult(previousResult);
    return ++version;
  },
  act(seat, revision, type, subject, target) {
    const player = nativeMatch.player(seat);
    if (!player || player.departed) throw new Error('That player has left the match.');
    if (type === 'performance-ready') {
      if (!performanceVersion || subject !== performanceVersion || resultRevealed) return version;
      performanceReady.add(seat);
      return revealWhenReady() ? ++version : version;
    }
    if (type === 'result-ready') {
      if (!resultVersion || subject !== resultVersion || (performanceVersion && !resultRevealed)) return version;
      resultReady.add(seat);
      if (!continueWhenReady()) return version;
      updateResult(nativeMatch.last);
      return ++version;
    }
    if (type === 'skip-trick') {
      const cue = trickQueue.find((item) => item.sequence === subject);
      if (!cue) throw new Error('That animation has already ended.');
      if (player.lives <= 0 || cue.skipped || cue.votes.includes(seat)) return version;
      cue.votes.push(seat);
      updateSkip(cue);
      return ++version;
    }
    // The three options are fixed for this seat, so simultaneous picks remain valid.
    if (revision !== version && (type !== 'choose-soul' || revision > version)) {
      throw new Error('The match has moved on. Please try again.');
    }
    const dice = type === 'roll' && nativeMatch.dice;
    const skill = type === 'play' && player?.hand.find((card) => card.uid === subject);
    const cue = skill && { kind: skill.id, player: seat, uid: skill.uid, level: skill.level ?? nativeMatch.cardLevel(player, skill.id).level,
      round: nativeMatch.round, roundKind: nativeMatch.kind };
    const knownBefore = skill?.id === 'check' && new Set(player.known);
    const previousResult = nativeMatch.last;
    let cups, cards;
    if (type === 'confirm-cups') {
      const maxGlasses = nativeMatch.cups.length;
      if (!Number.isInteger(subject) || subject <= 0 || subject >= 2 ** maxGlasses) {
        throw new Error('Choose valid glasses.');
      }
      cups = Array.from({ length: maxGlasses }, (_, index) => index + 1)
        .filter((id) => subject & (1 << (id - 1)));
    }
    if (type === 'discard-cards') {
      if (!player?.hand || !Number.isSafeInteger(subject) || subject <= 0 || subject >= 2 ** player.hand.length) {
        throw new Error('Choose valid cards.');
      }
      cards = player.hand.filter((_, index) => Math.floor(subject / 2 ** index) % 2 === 1).map(card => card.uid);
    }
    const changed = nativeMatch.act(seat, { type, choice: subject, direction: subject, card: subject,
      cup: target, target, cups, cards });
    if (changed === false) return version;
    if (dice) {
      const point = dice.results[seat] ?? dice.history[dice.history.length - 1]?.[seat];
      lastRolls[seat] = { point, revision: version + 1 };
    }
    if (cue) {
      if (knownBefore) cue.cups = [target, ...player.known.filter((id) => id !== target && !knownBefore.has(id))];
      else if (config.cards[cue.kind].target === 'glass') cue.cups = [target];
      if (skill.id === 'kiss') delayedKisses.push(cue);
      else showTrick(cue);
    }
    updateResult(previousResult);
    return ++version;
  },
  view(seat) {
    const view = nativeMatch.view(seat);
    if (winnerDice() && !resultRevealed) view.phase = 'result';
    if (view.shuffleId && nativeMatch.player(view.active).overflow) view.awaitingDiscard = true;
    const currentRound = view.round + ':' + view.kind;
    for (const player of view.players) {
      player.portrait = nativeMatch.humanDuel ? (player.role === 'femme' ? 'fam' : 'lust') : portraits[player.id];
      if (player.id !== seat && playedRound === currentRound) player.played = playedCards[player.id];
      const effects = meterStatuses(nativeMatch, nativeMatch.player(player.id), view);
      if (effects.length) player.meterStatuses = effects;
    }
    const cues = trickQueue.map((cue) => cue.kind === 'check' && cue.player !== seat ? { ...cue, cups: undefined } : cue);
    return JSON.stringify({ version, ...view, resultVersion, performanceVersion,
      resultRevealed: !performanceVersion || resultRevealed,
      lastRolls, trickQueue: cues, diceSides: config.diceSides, log: nativeMatch.log.slice(-8) });
  }
};
`;
// Offline Esc guide. Use the multiplayer rules for all ranks without ever
// granting cards, changing progress or evaluating a player's unlock state.
const { Match } = await import('../../engine.mjs');
const entries = ['check','double','cool','heaven','bell','kiss','hammer','bless','reset','doping','liver','badDrunk'];
if (Object.keys(rules.cards).sort().join() !== [...entries].sort().join()) throw new Error('The card guide does not match the card list');
const quote = JSON.stringify;
const catalog = entries.map(id => {
  const card = rules.cards[id];
  const ranks = Array.from({ length: 4 }, (_, rank) => {
    const gate = card.gate?.[rank];
    const required = card.target === 'passive' ? 'Active while held' :
      id === 'kiss' ? 'Required intoxication: max − ' + Math.abs(gate) : 'Required intoxication: ' + gate;
    let effect = card.target === 'passive' ? '' : Match.prototype.cardDetails.call(null, id, rank);
    if (id === 'liver') effect = 'Blocks up to ' + rules.cards.doping.values[rank] + ' intoxication per glass.';
    if (id === 'badDrunk') effect = 'Intoxication +' + card.values[rank] + ' per glass.';
    if (id === 'heaven') effect = '50% chance each of Water or Hellspirytus.';
    if (!effect && id === 'check') effect = 'Checks only the chosen glass at this level.';
    if (!effect && id === 'hammer') effect = 'No extra Check at this level.';
    return '        {gate=' + quote(required) + ',effect=' + quote(effect) + '}';
  });
  return '    {id=' + quote(id) + ',name=' + quote(card.name) + ',description=' + quote(card.description) +
    ',ranks={\n' + ranks.join(',\n') + '\n    }}';
});
const scripts = '../Mods/PhantomToastNative/Scripts/';
const files = new Map([
  [scripts + 'match-rules.js', '// Generated by native/net/make-match.mjs\n' + engine + adapter],
  [scripts + 'trick_catalog.lua', '-- Generated by native/net/make-match.mjs\nreturn {\n' + catalog.join(',\n') + '\n}\n'],
  ['../EFFECTS-COMPARISON.html', html]
]);

// A human reviews prose and settlement order. Regeneration alone cannot sign off.
// Public builds check the client rules only.
const prose = [guide, comparison].map(s => s.replace(/\bv?\d+\.\d+\.\d+\b/g, 'VERSION').replace(/\d{4}-\d\d-\d\d/g, 'DATE'));
const review = createHash('sha256').update(JSON.stringify([source, rules, adapter, catalog, prose])).digest('hex') + '\n';
if (mode === '--check') {
  for (const [path, content] of files) {
    if (read(path) !== content.replace(/\r\n/g, '\n')) throw new Error('Generated file out of date: ' + path + '. Run net/make-match.mjs');
  }
  if (read('rules-review.sha256') !== review) {
    throw new Error('Review the rules on both sides, the multiplayer rules and the effects comparison, then run net/make-match.mjs --reviewed');
  }
  console.log('Multiplayer rules, card guide, effects comparison and review record all passed');
} else {
  for (const [path, content] of files) writeFileSync(new URL(path, import.meta.url), content);
  if (mode === '--reviewed') writeFileSync(new URL('rules-review.sha256', import.meta.url), review);
}
