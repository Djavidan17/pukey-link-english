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
const guide = read('../联机玩法规则.md');
const comparison = read('../联机梵诡与酒诡效果对照.md');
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
      add('result', result.status === '同倒平局' ? '平局' : result.status, result.status, '本轮结算后的状态');
    }
  }
  if (player.lives <= 0) return badges;
  if (actingRound && player.id === match.anchor && match.has('last')) {
    add('protect', '护杯', '终杯宣告', '本轮只有超醉才会醉倒。');
  }
  if (actingRound && player.id === match.anchor && match.has('decree')) {
    add('decree', '反转', '恶魔谕令', '本轮饮酒带来的醉酒值变化反向结算。');
  }
  if (actingRound && player.turn.forbidden) {
    add('blocked', '禁牌', '酒诡禁用', '本轮不能使用酒诡牌。');
  }
  if (actingRound && player.turn.bells) {
    add('bell', '多杯', '错乱之钟', '本轮需要选择 ' + player.turn.need + ' 杯。');
    badges[badges.length - 1].count = player.turn.bells;
  } else if (actingRound && player.turn.need > 1) {
    add('cups', '多杯', '多杯饮用', '本轮需要选择 ' + player.turn.need + ' 杯。');
  }
  for (const [key, short, name] of [['liver', '护肝', '恶魔之肝'], ['hangover', '烂醉', '烂醉']]) {
    const effects = match.effects(player).filter(effect => effect.name === name);
    if (!effects.length) continue;
    const amount = effects.reduce((sum, effect) => sum + effect.amount, 0);
    const nextExpiry = Math.min(...effects.map(effect => effect.turns));
    const effect = key === 'liver' ? '每杯最多减免 ' + (-amount) + ' 点醉意，最低减到 0' : '每杯醉酒值 +' + amount;
    add(key, short, name, effects.length + ' 层。' + effect +
      '。最早一层在 ' + nextExpiry + ' 次饮酒结算后消失。');
  }
  if (player.overkill > 0) {
    add('overkill', '降限', '超醉处罚', '本局超醉累计扣减 ' + player.overkill + ' 点醉酒度上限。');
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
      match.addPlayer(id, name || (mode === 'duel' && id === actionOrder[1].id ? '梵·醺儿' : '酒客 ' + id));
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
    if (revision !== version) throw new Error('该行动已结束。');
    const previousResult = nativeMatch.last;
    nativeMatch.timeoutTurn(seat);
    updateResult(previousResult);
    return ++version;
  },
  act(seat, revision, type, subject, target) {
    const player = nativeMatch.player(seat);
    if (!player || player.departed) throw new Error('该玩家已离开对局。');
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
      if (!cue) throw new Error('该演出已结束。');
      if (player.lives <= 0 || cue.skipped || cue.votes.includes(seat)) return version;
      cue.votes.push(seat);
      updateSkip(cue);
      return ++version;
    }
    // The three options are fixed for this seat, so simultaneous picks remain valid.
    if (revision !== version && (type !== 'choose-soul' || revision > version)) {
      throw new Error('对局状态已更新，请再试一次。');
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
        throw new Error('请选择有效的酒杯。');
      }
      cups = Array.from({ length: maxGlasses }, (_, index) => index + 1)
        .filter((id) => subject & (1 << (id - 1)));
    }
    if (type === 'discard-cards') {
      if (!player?.hand || !Number.isSafeInteger(subject) || subject <= 0 || subject >= 2 ** player.hand.length) {
        throw new Error('请选择有效的手牌。');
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
if (Object.keys(rules.cards).sort().join() !== [...entries].sort().join()) throw new Error('图鉴与酒诡清单不一致');
const quote = JSON.stringify;
const catalog = entries.map(id => {
  const card = rules.cards[id];
  const ranks = Array.from({ length: 4 }, (_, rank) => {
    const gate = card.gate?.[rank];
    const required = card.target === 'passive' ? '持有时自动生效' :
      id === 'kiss' ? '所需醉酒值　上限 − ' + Math.abs(gate) : '所需醉酒值　' + gate;
    let effect = card.target === 'passive' ? '' : Match.prototype.cardDetails.call(null, id, rank);
    if (id === 'liver') effect = '每杯最多减免 ' + rules.cards.doping.values[rank] + ' 点醉意。';
    if (id === 'badDrunk') effect = '每杯醉酒值 +' + card.values[rank] + '。';
    if (id === 'heaven') effect = '水和地狱生命之水各有 50% 概率。';
    if (!effect && id === 'check') effect = '本级只查验指定的一杯。';
    if (!effect && id === 'hammer') effect = '本级不额外获得查验。';
    return '        {gate=' + quote(required) + ',effect=' + quote(effect) + '}';
  });
  return '    {id=' + quote(id) + ',name=' + quote(card.name) + ',description=' + quote(card.description) +
    ',ranks={\n' + ranks.join(',\n') + '\n    }}';
});
const scripts = '../Mods/PhantomToastNative/Scripts/';
const files = new Map([
  [scripts + 'match-rules.js', '// Generated by native/net/make-match.mjs\n' + engine + adapter],
  [scripts + 'trick_catalog.lua', '-- Generated by native/net/make-match.mjs\nreturn {\n' + catalog.join(',\n') + '\n}\n'],
  ['../联机梵诡与酒诡效果对照.html', html]
]);

// A human reviews prose and settlement order. Regeneration alone cannot sign off.
// Public builds check the client rules only.
const prose = [guide, comparison].map(s => s.replace(/\bv?\d+\.\d+\.\d+\b/g, 'VERSION').replace(/\d{4}-\d\d-\d\d/g, 'DATE'));
const review = createHash('sha256').update(JSON.stringify([source, rules, adapter, catalog, prose])).digest('hex') + '\n';
if (mode === '--check') {
  for (const [path, content] of files) {
    if (read(path) !== content.replace(/\r\n/g, '\n')) throw new Error('未同步生成文件 ' + path + '，请运行 net/make-match.mjs');
  }
  if (read('rules-review.sha256') !== review) {
    throw new Error('请核对两端规则、联机玩法规则和效果对照，核对完成后运行 net/make-match.mjs --reviewed');
  }
  console.log('联机规则、图鉴、效果对照和核对记录检查通过');
} else {
  for (const [path, content] of files) writeFileSync(new URL(path, import.meta.url), content);
  if (mode === '--reviewed') writeFileSync(new URL('rules-review.sha256', import.meta.url), review);
}
