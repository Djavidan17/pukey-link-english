import { randomInt } from 'node:crypto';
import { readFileSync } from 'node:fs';

export const config = JSON.parse(readFileSync(new URL('./rules.json', import.meta.url), 'utf8'));
const rand = (max) => randomInt(max);
const basic = ['check', 'double', 'cool'];
const isPassive = id => config.cards[id].target === 'passive';
const passiveAmount = card => card.id === 'liver'
  ? -config.cards.doping.values[card.level] : config.cards[card.id].values[card.level];
const fail = (message) => { throw new Error(message); };
const pick = (items, rng) => items[rng(items.length)];
const chance = (percent, rng) => rng(100) < percent;
// Draw without replacement by family. Keep RNG bounds integral for both runtimes.
const openingSouls = (() => {
  const { defaultWeight, groups } = config.soulDraw;
  const singles = new Set([...Object.keys(config.sinSouls), ...Object.keys(config.personalSouls)]);
  for (const { keys } of groups) {
    for (const key of keys) if (!singles.delete(key)) fail('The soul settings contain a duplicate or unknown soul.');
  }
  return [...Array.from(singles, key => ({ keys: [key], weight: defaultWeight })), ...groups]
    .map(({ keys, fastKeys = keys, weight }) => {
      const tickets = Math.round(weight * 100);
      if (!keys.length || !Number.isSafeInteger(tickets) || tickets < 1) fail('The soul settings contain an invalid group or weight.');
      if (!fastKeys.length || fastKeys.some(key => !keys.includes(key))) fail('The Fast Mode soul settings are invalid.');
      return { keys, fastKeys, tickets };
    });
})();
// Variants share a name, but the seven virtues share only a draw weight.
const soulName = key => (config.personalSouls[key]?.name ?? config.sinSouls[key] ?? key).replace(/ (?:I{1,3}|IV|V)$/, '');
const describeSoul = (key, duel = false) => {
  if (key === 'miser') return { key, name: "Miser's Soul", effect: 'Coin income ×2', detail: 'Lasts all match, costs unchanged' };
  const personal = config.personalSouls[key];
  if (!personal) return { key, name: config.sinSouls[key], drink: config.drinks[key].name,
    multiplier: config.sinSoulWeightMultiplier };
  return {
    key, name: personal.name,
    effect: personal.startingCards ? (duel ? 'Cards gained now +' : 'Starting cards +') + personal.startingCards : 'Max intoxication +' + personal.cap,
    detail: personal.gateDiscount ? 'All match: card requirements −' + personal.gateDiscount :
      personal.swap ? (duel ? 'Swap one card per round, base cost 100 coins' : 'Swap one card per round for free') : 'All match, only affects you'
  };
};
// Build 27430232: DA_MainGameRule and DA_GameLevel_04, round 3.
const duelMoney = { initial: 0, max: 999, discard: 20, victory: 2, overkill: 5, special: 5, tax: 100 };
const duelFees = { rulePool: 100, menu: 50, swap: 100 };
const duelDescriptions = {
  decree: "Drinks sober Femme up. Her intoxication drops by each drink's ABV.",
  last: 'Only an Overkill can knock out Femme. Otherwise she drops back to 6 below her max.',
  favor: "The Guest's max drops by 10 unless they drink something stronger than Femme.",
  asta: 'Femme\'s intoxication is halved, and a drink with that halved value as its ABV joins the menu.',
  double: 'Doubles ABV, coin income, Guest costs and Femme\'s Deception progress. Femme\'s costs stay the same.',
  triple: 'Triples ABV, coin income and Guest costs. Femme\'s costs stay the same. Triggers a Deception next round.',
  limit: 'Femme sees the Guest\'s hand and picks the only card type that can be played this round. Passive cards still work.',
  ban: 'Femme sees the Guest\'s hand and picks one card type that can\'t be played this round.',
  fog: 'The Guest needs 20 more intoxication to play any card.',
  tax: 'The Guest pays 100 coins for every card played.',
  hangover: 'One random card in the Guest\'s hand becomes Bad Buzz: +1 intoxication per glass for two rounds.'
};
const partyTrickTax = config.femmeRules.tax.partyIntoxByRank;
const seatTargetedRules = new Set(['asta', 'decree', 'last', 'favor']);
const partyTrickTaxDescription = 'Playing a card this round raises your intoxication by its actual level.\n' +
  partyTrickTax.map((amount, rank) => `Lv.${rank === 3 ? 'MAX' : rank + 1} +${amount}`).join('  ') + '.';
const shuffled = (items, rng) => {
  const output = [...items];
  for (let i = output.length - 1; i > 0; i--) {
    const j = rng(i + 1);
    [output[i], output[j]] = [output[j], output[i]];
  }
  return output;
};

export function normalizeSettings(input = {}) {
  const mode = input.mode === 'duel' ? 'duel' : input.mode === 'drunk' ? 'drunk' : 'party';
  const cap = Number(input.cap ?? config.partyCap.default);
  const stage = Number(input.stage ?? 1);
  const bout = Number(input.bout ?? 1);
  if (!Number.isInteger(cap) || cap < config.partyCap.min || cap > config.partyCap.max) {
    fail('The max intoxication is outside the range allowed by the room rules.');
  }
  if (!Object.hasOwn(config.duelStages, stage) || !Number.isInteger(bout) || !config.duelStages[stage][bout - 1]) {
    fail('Choose a valid story stage and bout.');
  }
  return {
    mode, cap, stage, bout,
    speed: mode !== 'duel' && input.speed === 'fast' ? 'fast' : 'normal',
    strong: input.strong === true,
    femmeCap: Math.round(config.duelStages[stage][bout - 1] * (input.strong === true ? 1.5 : 1))
  };
}

export class Match {
  constructor(settings, rng = rand) {
    this.settings = normalizeSettings(settings);
    this.humanDuel = this.settings.mode === 'duel' && settings.humanDuel === true;
    if (this.humanDuel) this.settings.femmeCap = config.duelStages[4][2];
    this.manualDeal = settings?.manualDeal !== false;
    this.rng = rng;
    this.players = [];
    this.hostId = null;
    this.phase = 'lobby';
    this.round = 0;
    this.serial = 0;
    this.order = [];
    this.direction = 1;
    this.active = null;
    this.kind = 'normal';
    this.cups = [];
    this.rules = [];
    this.log = [];
    this.last = null;
    this.winner = null;
    this.dice = null;
    this.chosenSouls = new Set();
    this.kissUnlocked = false;
    const initialCoins = Number.isInteger(settings.coins) && settings.coins >= 0 &&
      settings.coins <= duelMoney.max ? settings.coins : duelMoney.initial;
    const validCoins = value => Number.isInteger(value) && value >= 0 && value <= duelMoney.max ? value : initialCoins;
    this.legacyCoins = 0;
    this.duelCoins = this.humanDuel ? {
      guest: validCoins(settings.guestCoins),
      femme: validCoins(settings.femmeCoins)
    } : null;
    this.demonGlassProgress = 0;
    this.guestSoulPicks = 0;
  }

  addPlayer(id, name) {
    if (this.phase !== 'lobby') fail('The match has started. Reconnect from your original browser.');
    if (this.players.length >= (this.settings.mode === 'duel' ? 2 : 4)) fail('The room is full.');
    const seat = this.players.length;
    this.players.push({ id, name, seat, role: this.settings.mode === 'duel' && seat === 1 ? 'femme' : 'guest' });
    this.hostId ??= id;
  }

  leaveLobby(id) {
    if (this.phase !== 'lobby') fail('The match has started. Reconnect from your original browser.');
    this.players = this.players.filter((p) => p.id !== id);
    this.players.forEach((p, seat) => {
      p.seat = seat;
      p.role = this.isDuel && seat === 1 ? 'femme' : 'guest';
    });
    this.hostId = this.players[0]?.id ?? null;
  }

  get isDrunk() { return this.settings.mode === 'drunk'; }
  get isDuel() { return this.settings.mode === 'duel'; }
  connected() { return this.players.filter((p) => !p.departed); }
  living() { return this.connected().filter((p) => p.lives > 0); }
  player(id) { return this.players.find((p) => p.id === id); }
  coinOwner(player = null) {
    if (!this.humanDuel) return null;
    const current = player || this.player(this.active);
    return current?.role || this.players.find(p => p.role === 'femme')?.role || 'femme';
  }
  coinsFor(player = null) {
    return this.humanDuel ? this.duelCoins[this.coinOwner(player)] : this.legacyCoins;
  }
  // Legacy internal/test access points refer to the active drinker wallet.
  // The network view uses coinsFor(viewer) and keeps the two wallets separate.
  get coins() { return this.humanDuel ? this.duelCoins.guest : this.legacyCoins; }
  set coins(value) {
    const next = Math.max(0, Math.min(duelMoney.max, Number(value) || 0));
    if (this.humanDuel) this.duelCoins.guest = next;
    else this.legacyCoins = next;
  }
  cap(player, extraLoss = 0) {
    return Math.max(config.capFloor, player.baseCap + player.capBonus - player.capLoss - player.overkill - extraLoss);
  }
  available() { return this.cups.filter((cup) => !cup.owner && !cup.broken); }
  has(rule) { return this.rules.includes(rule); }
  alcoholMultiplier() { return (this.has('double') ? 2 : 1) * (this.has('triple') ? 3 : 1); }
  guestPrice(base) { return this.humanDuel ? base * this.alcoholMultiplier() : base; }
  spend(player, price) {
    if (this.coinsFor(player) < price) fail('Not enough coins.');
    this.duelCoins[player.role] -= price;
  }
  refreshPrice() {
    switch (this.phase) {
      case 'choose-rule': return duelFees.rulePool;
      case 'choose-menu': return this.pickingCard ? 0 : duelFees.menu;
      case 'review-rule': return this.guestPrice(config.femmeRules[this.rules[0]].cost);
      case 'review-menu': return this.guestPrice(duelFees.menu);
      default: return 0;
    }
  }
  soulIncomeMultiplier() { return this.humanDuel && this.chosenSouls.has('miser') ? 2 : 1; }
  incomeMultiplier() {
    return this.alcoholMultiplier() * this.soulIncomeMultiplier();
  }
  // Original CalcDrinkDeckBonus truncates before applying coin multipliers.
  deckBonus(offer) {
    const factor = this.alcoholMultiplier();
    const counts = new Map();
    let total = 0;
    for (const drink of offer) {
      const degree = drink.abv / factor;
      total += degree + (config.drinks[drink.key].card || drink.key === 'asta' ? duelMoney.special : 0);
      counts.set(degree, (counts.get(degree) || 0) + 1);
    }
    const same = Math.max(1, ...counts.values());
    return Math.max(0, Math.floor(total * (same + 1) / 2)) * this.incomeMultiplier();
  }

  deckBreakdown(offer) {
    const factor = this.alcoholMultiplier();
    const counts = new Map();
    let base = 0;
    let special = 0;
    for (const drink of offer) {
      const degree = drink.abv / factor;
      base += degree;
      if (config.drinks[drink.key].card || drink.key === 'asta') special += duelMoney.special;
      counts.set(degree, (counts.get(degree) || 0) + 1);
    }
    const same = Math.max(1, ...counts.values());
    // The native room decoder accepts integer JSON numbers only.
    return { base, special, sameCount: same, reward: this.deckBonus(offer) };
  }

  credit(amount, player = null) {
    const before = this.coinsFor(player);
    if (this.humanDuel) this.duelCoins[this.coinOwner(player)] = Math.min(duelMoney.max, before + amount);
    else this.legacyCoins = Math.min(duelMoney.max, before + amount);
    return this.coinsFor(player) - before;
  }

  partyTaxForRank(rank) { return !this.isDuel && this.has('tax') ? (partyTrickTax[rank] ?? 0) : 0; }
  say(message) {
    this.log.push(message);
    if (this.log.length > 24) this.log.shift();
  }
  card(id) {
    return { uid: ++this.serial, id };
  }
  basicDraw() {
    const roll = this.rng(100);
    return this.card(basic[roll < 70 ? 0 : roll < 90 ? 1 : 2]);
  }
  canDraw(id) {
    return config.cardUnlocks[id] > 0 && (id !== 'kiss' || this.kissUnlocked);
  }
  randomCard(exclude) {
    const options = Object.keys(config.cardUnlocks).filter(id => id !== exclude && this.canDraw(id));
    return this.card(pick(options, this.rng));
  }
  canSwap(player) {
    return this.phase === 'act' && this.active === player.id && (this.humanDuel ? player.role === 'guest' && [...this.chosenSouls].some(key => config.personalSouls[key]?.swap) : !!config.personalSouls[player.soulChoice]?.swap) &&
      !player.turn.swapped && !player.turn.selectOnly && !player.turn.hammerOnly && !player.overflow && player.hand.length > 0;
  }
  swapCard(player, uid) {
    if (!this.canSwap(player)) fail(this.humanDuel ? 'You can\'t swap a card right now.' : 'You can\'t use a free swap right now.');
    const index = player.hand.findIndex(card => card.uid === uid);
    if (index < 0) fail('Choose a card from your own hand.');
    if (this.humanDuel) this.spend(player, this.guestPrice(duelFees.swap));
    // A soul exchange is not a played trick. The replacement still observes all play restrictions.
    player.hand[index] = this.randomCard(player.hand[index].id);
    player.turn.swapped = true;
  }
  draw(player, cards) {
    player.hand.push(...cards);
    player.overflow = player.hand.length > config.handLimit;
  }

  effects(player) {
    // The hand slot owns the passive. Losing the card ends its effect.
    return [...player.status, ...player.hand.filter(card => isPassive(card.id)).map(card => ({
      name: config.cards[card.id].name, amount: passiveAmount(card), turns: card.turns
    }))];
  }

  act(id, action) {
    const player = this.player(id);
    if (!player || player.departed || !action || typeof action.type !== 'string') fail('Invalid action.');
    if (action.type === 'start') return this.start(id);
    if (this.humanDuel && ['souls','choose-rule','choose-menu','review-rule','review-menu'].includes(this.phase))
      return this.duelChoice(player, action);
    if (action.type === 'choose-soul') return this.chooseSoul(player, action.choice);
    if (this.phase === 'dice' && action.type === 'roll') return this.roll(player);
    if (this.phase === 'direction' && action.type === 'direction') return this.chooseDirection(player, action.direction);
    if (this.phase === 'deal') {
      if (player.seat !== 0) fail('The original player decides the drinks this round.');
      if (action.type === 'reroll' || action.type === 'change-rule') return this.reroll(action.type);
      if (action.type === 'lock-in') return this.beginActions();
    }
    if (this.phase === 'result' && action.type === 'continue') {
      if (id !== this.hostId) fail('Only the host can continue.');
      return this.continue();
    }
    if (this.phase !== 'act' || this.active !== id) fail('It isn\'t your turn yet.');
    if (action.type === 'discard' || action.type === 'discard-cards') {
      const cards = action.type === 'discard' ? [action.card] : action.cards;
      const needed = player.hand.length - config.handLimit;
      if (!player.overflow || !Array.isArray(cards) ||
          cards.length !== (action.type === 'discard' ? 1 : needed) ||
          new Set(cards).size !== cards.length ||
          cards.some((uid) => !player.hand.some((item) => item.uid === uid))) {
        fail('Choose the correct number of cards to discard.');
      }
      player.hand = player.hand.filter((item) => !cards.includes(item.uid));
      if (this.humanDuel) this.credit(cards.length * duelMoney.discard * this.incomeMultiplier(), player);
      player.overflow = player.hand.length > config.handLimit;
      return;
    }
    if (player.overflow) fail('Discard down to the hand limit first.');
    if (action.type === 'swap-card') return this.swapCard(player, action.card);
    if (action.type === 'play') return this.play(player, action);
    if (action.type === 'select') return this.select(player, action.cup);
    if (action.type === 'confirm-cups') return this.confirmCups(player, action.cups);
    fail('You can\'t do that in this phase.');
  }

  start(id) {
    if (this.phase !== 'lobby' || this.hostId !== id) fail('Only the host can start the match.');
    if (this.players.length < 2) fail('At least two players are needed.');
    this.startingSeats = this.players.length;
    this.kissUnlocked = this.isDuel || this.settings.speed === 'fast' || this.players.length === 2;
    for (const player of this.players) {
      Object.assign(player, {
        baseCap: player.role === 'femme' ? this.settings.femmeCap : this.settings.cap,
        capLoss: 0, capBonus: 0, overkill: 0, intox: 0,
        lives: this.humanDuel || this.settings.speed === 'fast' || player.role === 'femme' ? 1 : config.lives,
        hand: this.isDrunk || player.role === 'femme' ? [] : Array.from({ length: config.startingHand }, () => this.basicDraw()),
        status: [], overflow: false
      });
    }
    this.totals = new Map(this.players.map(({ id, name }) => [id, {
      player: { id, name }, drinks: 0, tricks: 0, degrees: 0, water: 0, ruleTarget: 0
    }]));
    if (this.isDuel) {
      this.order = this.players.map((p) => p.id);
      if (this.humanDuel) {
        this.players[0].soulOptions = this.drawSoulOptions(5);
        this.phase = 'souls';
        this.active = this.players[0].id;
        return;
      }
      return this.beginRound();
    }
    if (this.isDrunk) {
      const seats = this.living().map(p => p.id);
      this.order = this.ring(pick(seats, this.rng), seats);
      return this.beginRound();
    }
    for (const player of this.players) player.soulOptions = this.drawSoulOptions();
    this.startDice('normal', this.living().map((p) => p.id));
  }

  drawSoulOptions(count = 3) {
    const pool = [...openingSouls];
    if (this.humanDuel) pool.push({ keys: ['miser'], fastKeys: ['miser'], tickets: Math.round(config.soulDraw.defaultWeight * 100) });
    if (this.humanDuel && this.chosenSouls.size) {
      const taken = new Set([...this.chosenSouls].map(soulName));
      for (let i = pool.length - 1; i >= 0; i--) {
        const keys = pool[i].keys.filter(key => !taken.has(soulName(key)));
        if (keys.length) pool[i] = { ...pool[i], keys };
        else pool.splice(i, 1);
      }
      // Near exhaustion several remaining names may belong to the same virtue group.
      if (pool.length < count) {
        const remaining = new Map();
        for (const key of shuffled(pool.flatMap(group => group.keys), this.rng)) {
          remaining.set(soulName(key), key);
        }
        return [...remaining.values()].slice(0, count);
      }
    }
    let total = pool.reduce((sum, group) => sum + group.tickets, 0);
    return Array.from({ length: count }, () => {
      let ticket = this.rng(total);
      const index = pool.findIndex(group => (ticket -= group.tickets) < 0);
      const [group] = pool.splice(index, 1);
      total -= group.tickets;
      const keys = this.settings.speed === 'fast' ? group.fastKeys : group.keys;
      return keys.length === 1 ? keys[0] : pick(keys, this.rng);
    });
  }

  duelChoice(player, { type, choice }) {
    if (this.active !== player.id) fail('Wait for the other player to choose.');
    const [guest] = this.players;
    if (this.phase === 'souls') {
      const opening = this.round === 0;
      const error = opening ? 'Choose three souls.' : 'Choose one soul.';
      if (type !== 'duel-souls' || !Number.isInteger(choice) || choice < 1 || choice >= 2 ** guest.soulOptions.length) fail(error);
      const selected = guest.soulOptions.filter((_, i) => choice & (1 << i));
      if (selected.length !== (opening ? 3 : 1)) fail(error);
      if (opening) guest.soulChoice = selected[0];
      else this.guestSoulPicks++;
      for (const key of selected) {
        this.chosenSouls.add(key);
        const soul = config.personalSouls[key];
        if (soul?.cap) guest.baseCap += soul.cap;
        if (soul?.startingCards) this.draw(guest, Array.from({ length: soul.startingCards }, () => this.basicDraw()));
      }
      guest.soulOptions = undefined;
      return opening ? this.beginRound() : this.prepareDuelRound();
    }
    if (this.pickingCard) {
      if (type !== 'designate-card' || !Number.isInteger(choice)) fail('Pick a card type first.');
      const card = guest.hand[choice - 1];
      if (choice === 0 && !guest.hand.some(item => !isPassive(item.id))) {
        this.say('The Guest has no active cards, so there is nothing to pick this round.');
      } else {
        if (!card || isPassive(card.id)) fail('Choose an active card from the Guest\'s hand.');
        if (this.has('limit')) this.limitedCard = card.id;
        else this.bannedCard = card.id;
        this.say((this.has('limit') ? 'Only this card can be played this round: ' : 'This card is banned this round: ') + config.cards[card.id].name + '.');
      }
      this.pickingCard = false;
      return this.prepareMenus();
    }
    if (this.phase === 'choose-rule' || this.phase === 'choose-menu') {
      const rule = this.phase === 'choose-rule';
      if (type === 'refresh-options') {
        this.spend(player, this.refreshPrice());
        return rule ? this.prepareRules() : this.prepareMenus();
      }
      if (type !== this.phase || !Number.isInteger(choice) || choice < 1 || choice > (rule ? 3 : 2)) fail('Invalid choice.');
      this.active = guest.id;
      if (rule) {
        this.rules = [this.rulePool[choice - 1]];
        this.ruleIndex = choice - 1;
        this.phase = 'review-rule';
      } else {
        this.menuIndex = choice - 1;
        this.roundOffer = this.menus[this.menuIndex].offer;
        this.phase = 'review-menu';
      }
      return;
    }
    if (this.phase === 'review-rule') {
      if (type === 'change-rule') {
        this.spend(player, this.refreshPrice());
        this.rulePool[this.ruleIndex] = pick(this.eligibleRules().filter(key => !this.rulePool.includes(key)), this.rng);
        this.rules = [];
        this.active = this.players[1].id;
        this.phase = 'choose-rule';
        return;
      } else if (type !== 'lock-in') fail("Confirm Femme's Deception.");
      // First step of the protocol-20 menu phase. Do not deal until the type is fixed.
      if (this.has('limit') || this.has('ban')) {
        this.pickingCard = true;
        this.active = this.players[1].id;
        this.phase = 'choose-menu';
        return;
      }
      return this.prepareMenus();
    }
    if (type === 'reroll') {
      this.spend(player, this.refreshPrice());
      return this.prepareMenus(this.menuIndex);
    } else if (type !== 'lock-in') fail('Confirm the drink menu.');
    const menu = this.menus[this.menuIndex];
    this.cups = menu.cups;
    this.roundOffer = menu.offer;
    for (const recipient of this.players) this.credit(menu.reward, recipient);
    this.menus = null;
    this.beginActions();
  }

  eligibleRules() {
    return Object.keys(config.femmeRules).filter(key =>
      key !== 'asta' || this.players[1].intox * 2 >= this.cap(this.players[1]));
  }

  prepareRules() {
    this.rulePool = shuffled(this.eligibleRules(), this.rng).slice(0, 3);
    this.active = this.anchor;
    this.phase = 'choose-rule';
  }

  drawMenu(excluded) {
    // Compare the sorted offers, never the hidden cup order.
    const duplicate = () => excluded.some(menu =>
      this.roundOffer.every((drink, j) => drink.key === menu.offer[j].key));
    this.makeCups();
    if (duplicate() && this.has('armageddon')) {
      // Both mixed water/spirit offers can already be on the table.
      const counts = [1, 2, 0, 3].filter(n => !excluded.some(menu =>
        menu.offer.filter(d => d.key === 'water').length === n));
      const water = counts.includes(1) || counts.includes(2) ? counts[0] : pick(counts, this.rng);
      this.fillCups([0, 1, 2].map(i => i < water ? 'water' : 'spirit'));
    } else if (duplicate()) {
      // Bound retries even with a constant RNG. Preserve any mandatory drink.
      const keys = this.roundOffer.map(d => d.key);
      const slot = keys.findIndex(k => !['asta', 'water', 'spirit'].includes(k));
      for (const key of shuffled(this.drinkPool(), this.rng)) {
        keys[slot] = key;
        this.fillCups(keys);
        if (!duplicate()) break;
      }
    }
    return { offer: this.roundOffer, cups: this.cups, reward: this.deckBonus(this.roundOffer) };
  }

  prepareMenus(replace) {
    if (replace === undefined) {
      this.menus = [];
      for (let i = 0; i < 2; i++) this.menus.push(this.drawMenu(this.menus));
    } else {
      this.menus[replace] = this.drawMenu(this.menus);
    }
    this.menuIndex = undefined;
    this.active = this.players[1].id;
    this.phase = 'choose-menu';
    this.cups = [];
    this.roundOffer = [];
  }

  chooseSoul(player, choice) {
    const soul = choice === 0 ? null : Number.isInteger(choice) ? player.soulOptions?.[choice - 1] : undefined;
    if (player.soulOptions && soul !== undefined && player.soulChoice === soul) return false;
    if (soul === undefined || this.phase !== 'souls') fail('Choose one of your soul options for this match.');
    if (player.soulChoice !== undefined) fail('You have already chosen your soul for this match.');
    player.soulChoice = soul;
    if (soul) {
      this.chosenSouls.add(soul);
      const personal = config.personalSouls[soul];
      if (personal?.cap) player.baseCap += personal.cap;
      if (personal?.startingCards) this.draw(player, Array.from({ length: personal.startingCards }, () => this.basicDraw()));
    }
    this.finishSoulChoices();
  }

  finishSoulChoices() {
    if (this.living().some(player => player.soulChoice === undefined)) return;
    this.phase = 'direction';
    this.active = this.dice.leader;
  }

  startDice(kind, ids) {
    this.phase = 'dice';
    this.active = null;
    this.dice = { kind, candidates: ids, results: {}, history: [], leader: null };
  }

  roll(player) {
    const dice = this.dice;
    if (!dice.candidates.includes(player.id) || Object.hasOwn(dice.results, player.id)) fail('It isn\'t your turn to roll.');
    const value = 1 + this.rng(config.diceSides);
    dice.results[player.id] = value;
    this.say(player.name + ' rolled ' + value + '.');
    this.finishDice();
  }

  finishDice() {
    const dice = this.dice;
    if (Object.keys(dice.results).length < dice.candidates.length) return;
    dice.history.push(dice.results);
    const max = Math.max(...Object.values(dice.results));
    const highest = dice.candidates.filter((id) => dice.results[id] === max);
    if (highest.length > 1) {
      dice.candidates = highest;
      dice.results = {};
      this.say('Tied for highest. Those players roll again.');
      return;
    }
    dice.leader = highest[0];
    if (dice.kind === 'win') return this.end(highest[0]);
    if (dice.kind === 'penalty') return this.beginRound(this.ring(highest[0], this.penalty), 'penalty');
    if (this.round === 0) {
      this.phase = 'souls';
      return this.finishSoulChoices();
    }
    this.phase = 'direction';
    this.active = highest[0];
  }

  disconnect(id) {
    const player = this.player(id);
    if (!player || player.departed || id === this.hostId) return;
    player.departed = true;
    this.say(player.name + ' left the match.');
    if (this.humanDuel && this.phase !== 'ended' && this.finishForfeit()) return;
    this.penalty = (this.penalty ?? []).filter((seat) => seat !== id);
    if (this.phase === 'act') {
      if (this.active === id) this.nextAction();
    } else if (this.phase === 'souls') {
      if (this.finishForfeit()) return;
      if (this.dice.leader === id) this.startDice('normal', this.living().map(p => p.id));
      else this.finishSoulChoices();
    } else if (this.phase === 'direction') {
      if (!this.finishForfeit() && this.active === id) this.startDice('normal', this.living().map((p) => p.id));
    } else if (this.phase === 'dice') {
      const dice = this.dice;
      if (dice.kind !== 'win' && this.finishForfeit()) return;
      dice.candidates = dice.candidates.filter((seat) => seat !== id);
      delete dice.results[id];
      if (dice.kind === 'win' && !dice.candidates.length) {
        return this.decideWinner(this.last.entries.filter((entry) =>
          entry.status === 'Eliminated' && !this.player(entry.id).departed)
          .map((entry) => ({ id: entry.id, excess: entry.value - entry.cap, cap: entry.cap })));
      }
      if (dice.kind === 'win' && dice.candidates.length === 1) return this.end(dice.candidates[0]);
      if (dice.kind === 'penalty' && this.penalty.length < 2) return this.continue();
      if (!dice.candidates.length) {
        this.startDice(dice.kind, dice.kind === 'penalty' ? this.penalty : this.living().map((p) => p.id));
      } else this.finishDice();
    }
  }

  finishForfeit() {
    if (!this.players.some((p) => p.departed)) return false;
    const survivors = this.living();
    const remaining = this.connected();
    const winner = survivors.length === 1 ? survivors[0] : remaining.length === 1 ? remaining[0] : null;
    if (!winner) return false;
    this.end(winner.id);
    return true;
  }

  removeDeparted() {
    if (!this.players.some((p) => p.departed)) return;
    this.players = this.connected();
    this.players.forEach((p, seat) => { p.seat = seat; });
    this.order = this.order.filter((id) => this.player(id));
  }

  chooseDirection(player, direction) {
    if (this.dice.leader !== player.id || ![1, -1].includes(direction)) fail('Only the first player can choose the direction.');
    this.direction = direction;
    this.order = this.ring(player.id, this.living().map((p) => p.id));
    this.beginRound();
  }

  ring(first, ids) {
    const start = this.player(first).seat;
    const n = this.players.length;
    return Array.from({ length: n }, (_, k) => this.players[(start + n + k * this.direction) % n].id)
      .filter((id) => ids.includes(id));
  }

  partyComboPercent() {
    const c = config.partyRuleCombo;
    if (this.isDuel || this.startingSeats < 3 || this.round < c.firstRound) return 0;
    const steps = Math.floor((this.round - c.firstRound) / c.interval);
    return Math.min(c.maxPercent, c.initialPercent + steps * c.stepPercent);
  }

  chooseRules(omit = []) {
    const legal = this.isDuel
      ? Object.keys(config.femmeRules).filter((id) => config.femmeRules[id].stages.includes(this.settings.stage))
        .filter((id) => id !== 'asta' || this.players[1].intox * 2 >= this.cap(this.players[1]))
      : this.living().length === 2 ? config.partyRulePool.filter((id) => id !== 'favor') : config.partyRulePool;
    const pool = legal.filter((id) => !omit.includes(id));
    if (this.isDuel) {
      const count = this.settings.stage >= 2 &&
        chance(this.settings.stage === 2 ? 40 : this.settings.stage === 3 ? 70 : 100, this.rng) ? 2 : 1;
      return shuffled(pool.length >= count ? pool : legal, this.rng).slice(0, count);
    }
    const percent = this.partyComboPercent();
    const combo = percent > 0 && chance(percent, this.rng);
    const [first, ...rest] = shuffled(pool.length ? pool : legal, this.rng);
    if (!combo) return [first];
    const second = rest.find(key => !config.partyRuleCombo.incompatible.some(pair =>
      pair.includes(first) && pair.includes(key)));
    return second ? [first, second] : [first];
  }

  prepareDuelRound() {
    const guest = this.players[0];
    if (this.totals.get(guest.id).drinks >= 3 * (this.guestSoulPicks + 1)) {
      const options = this.drawSoulOptions();
      if (options.length) {
        guest.soulOptions = options;
        this.phase = 'souls';
        this.active = guest.id;
        return;
      }
    }
    if (this.demonGlassProgress < 3) return this.prepareMenus();
    this.demonGlassProgress -= 3;
    return this.prepareRules();
  }

  beginRound(order = this.order, kind = 'normal') {
    this.removeDeparted();
    this.kind = kind;
    this.active = null;
    this.dice = null;
    this.rerolls = 0;
    // Role order is independent of the host seat and of who took the last cup.
    if (this.humanDuel) order = [this.players[0].id, this.players[1].id];
    this.roundOrder = order.filter((id) => this.player(id));
    for (const p of this.players) {
      p.turn = { need: 1, bells: 0, takes: [], forbidden: false, hammerOnly: false, selectOnly: false, half: 0, doping: [], kiss: null, rewards: 0 };
      p.known = [];
    }
    if (kind === 'normal') {
      this.round++;
      if (this.humanDuel) {
        this.rules = [];
        this.anchor = this.players[1].id;
        this.cups = [];
        this.roundOffer = [];
        this.limitedCard = this.bannedCard = null;
        return this.prepareDuelRound();
      }
      this.rules = !this.isDrunk && (!this.isDuel || this.demonGlassProgress >= 3) ? this.chooseRules() : [];
      if (this.isDuel && this.demonGlassProgress >= 3) this.demonGlassProgress %= 3;
    } else this.rules = [];
    this.anchor = this.isDuel ? this.players[1].id : pick(this.roundOrder, this.rng);
    this.makeCups();
    if (this.manualDeal && this.isDuel && kind === 'normal') {
      this.phase = 'deal';
      this.active = this.players[0].id;
    } else this.beginActions();
  }

  drinkPool() {
    let entries = Object.entries(config.drinks).filter(([, drink]) =>
      drink.weight > 0 && (!drink.card || config.cardUnlocks[drink.card] > 0));
    if (this.has('sudden')) entries = entries.filter(([, drink]) => drink.abv >= 5);
    return entries.flatMap(([key, drink]) => {
      const multiplier = config.sinSouls[key] && this.chosenSouls.has(key) ? config.sinSoulWeightMultiplier : 1;
      return Array.from({ length: drink.weight * multiplier }, () => key);
    });
  }

  makeCups() {
    const count = this.isDuel ? 3 : config.glasses[this.living().length];
    const weighted = this.drinkPool();
    let keys = Array.from({ length: count }, () => pick(weighted, this.rng));
    if (this.has('armageddon')) {
      keys = keys.map((_, i) => i < 2 ? ['water', 'spirit'][i] : pick(['water', 'spirit'], this.rng));
    } else {
      const fixed = ['water', 'spirit', 'asta'].filter((id) => this.has(id) &&
        (!this.has('sudden') || id !== 'water'));
      fixed.forEach((key, i) => { keys[i] = key; });
    }
    if (this.isDrunk && this.kind === 'normal' && this.round % 3 === 0) {
      keys.push(pick(['spirit', 'water'], this.rng));
    }
    this.fillCups(keys);
  }

  fillCups(keys) {
    const factor = this.alcoholMultiplier();
    this.cups = shuffled(keys, this.rng).map((key, i) => {
      const base = key === 'asta' ? Math.floor(this.player(this.anchor).intox / 2) : config.drinks[key].abv;
      return { id: i + 1, slot: i + 1, key, abv: base * factor, owner: null, broken: false, boosted: false };
    });
    // The public offer is the pre-selection combination, never the shuffled cup order.
    this.roundOffer = this.cups.map(({ key, abv }) => ({ key, abv, name: config.drinks[key].name }))
      .sort((a, b) => (a.key > b.key) - (a.key < b.key) || a.abv - b.abv);
  }

  reroll(type) {
    if (type === 'change-rule') {
      if (!this.rules.length) fail('There is no Deception this round.');
      const cost = this.rules.reduce((total, rule) => total + config.femmeRules[rule].cost, 0);
      if (this.coins < cost) fail('Not enough coins.');
      this.coins -= cost;
      this.rules = this.chooseRules(this.rules);
    } else {
      const cost = this.rerolls === 0 ? 0 : this.settings.stage * 10;
      if (this.coins < cost) fail('Not enough coins.');
      this.coins -= cost;
      this.rerolls++;
    }
    this.makeCups();
  }

  beginActions() {
    this.phase = 'act';
    this.active = this.roundOrder[0];
    const anchor = this.player(this.anchor);
    if (this.kind === 'normal') {
      this.totals.get(anchor.id).ruleTarget += this.rules.filter(key => seatTargetedRules.has(key)).length;
    }
    if (this.has('asta')) anchor.intox = Math.floor(anchor.intox / 2);
    // Both restrictions apply to a single type across the whole table, including new draws.
    if (!this.humanDuel) {
      this.limitedCard = this.has('limit') ? this.randomCard().id : null;
      this.bannedCard = this.has('ban') ? this.randomCard().id : null;
    }
    const affected = this.isDuel ? [this.players[0]] : this.living();
    if (this.has('chaos')) for (const p of affected) {
      p.hand = p.hand.map(card => card.id === 'badDrunk' ? card : this.randomCard());
    }
    if (this.has('hangover')) for (const p of affected) {
      if (!p.hand.length) continue;
      // GA_FamSkillEffect_Hangover references DA_SkillItemV2_0201 (Lv.1).
      const slot = this.rng(p.hand.length);
      p.hand[slot] = { ...this.card('badDrunk'), level: 0, turns: 2 };
    }
    this.say((this.kind === 'penalty' ? 'Penalty round' : 'Round ' + this.round) + ' begins.');
  }

  cardLevel(player, id) {
    const card = config.cards[id];
    const adjustment = (this.has('fog') ? 20 : 0) - (this.humanDuel && this.chosenSouls.has('blessed') ? config.personalSouls.blessed.gateDiscount : (config.personalSouls[player.soulChoice]?.gateDiscount ?? 0));
    const gates = card.gate.map(gate => Math.max(0, (id === 'kiss' ? this.cap(player) + gate : gate) + adjustment));
    const max = config.cardUnlocks[id];
    let level = -1;
    for (let i = 0; i < max; i++) if (player.intox >= gates[i]) level = i;
    return { level, gate: gates[0], required: gates[Math.max(0, level)] };
  }

  cardDetails(id, rank) {
    const value = config.cards[id].values[Math.max(0, rank)];
    switch (id) {
      case 'check': return value ? `${value}% chance to check another glass.` : '';
      case 'double': return `${value}% chance to halve the intoxication gained. ${config.cards.double.liverChance[Math.max(0, rank)]}% chance of a Demon's Liver Lv.1 at settlement.`;
      case 'cool': return `Intoxication −${value[0]}, max −${value[1]}.`;
      case 'bless': return `Chosen glass: ABV ×${value}.`;
      case 'bell': return `${value}% chance to hit.`;
      case 'hammer': return rank === 1 ? `${value}% chance to gain 1 Check.` :
        value ? `Gain ${value} extra Check${value > 1 ? 's' : ''} when drawing.` : '';
      case 'doping': return `Each Demon's Liver blocks up to ${value} intoxication per glass for 2 settlements.`;
      case 'kiss': return `After settlement you keep only ${value} Checks.`;
      case 'reset': return value ? `Also gain ${value} Check${value > 1 ? 's' : ''}.` : 'No extra Check at this level.';
      default: return '';
    }
  }

  describeCard(player, id, item) {
    if (isPassive(id)) {
      const amount = passiveAmount(item);
      return {
        id, name: config.cards[id].name, symbol: config.cards[id].symbol, target: 'passive',
        description: config.cards[id].description, level: item.level, gate: 0, required: 0,
        details: id === 'liver'
          ? `Blocks up to ${-amount} intoxication per glass. Settlements left: ${item.turns}.`
          : `Intoxication +${amount} per glass. Rounds left: ${item.turns}.`
      };
    }
    const rank = this.cardLevel(player, id);
    const { name, target, description, symbol } = config.cards[id];
    const tax = this.partyTaxForRank(rank.level);
    const taxDetail = this.humanDuel && this.has('tax') ? `Costs ${this.guestPrice(duelMoney.tax)} coins to play.` : tax ? `Trick Tax: intoxication +${tax} when played.` : '';
    const details = [this.cardDetails(id, rank.level), taxDetail].filter(Boolean).join(' ');
    return { id, name, target, description, symbol, ...rank, details };
  }

  cardProblem(player, id) {
    if (isPassive(id)) return 'Passive card, no need to play it.';
    if (player.role === 'femme' || player.turn.forbidden) return 'You can\'t play cards this round.';
    if (player.turn.selectOnly || player.turn.takes.length) return 'You are already choosing glasses.';
    if (player.turn.hammerOnly && id !== 'hammer') return 'After Breakthrough you can only play another one or choose glasses.';
    if (id === 'hammer' && player.turn.need === 0) return 'You have no glasses left to choose.';
    if (this.kind === 'penalty' && id === 'hammer') return "Breakthrough can't be played in a penalty round.";
    if (this.has('ban') && this.bannedCard === id) return 'This card is banned for everyone this round.';
    if (this.has('limit') && this.limitedCard && this.limitedCard !== id) return 'Other cards are restricted this round.';
    if (id === 'double' && this.available().length < 2) return 'At least two glasses must remain.';
    if (id === 'kiss' && player.turn.kiss) return 'You already used Pukey Kiss this round.';
    if (this.isDuel && this.has('tax') && this.coins < this.guestPrice(duelMoney.tax)) return this.humanDuel ? 'Not enough coins.' : 'Not enough coins.';
    if (this.cardLevel(player, id).level < 0) return 'Not intoxicated enough.';
    return '';
  }

  play(player, action) {
    const index = player.hand.findIndex((card) => card.uid === action.card);
    if (index < 0) fail("You don't have that card.");
    const id = player.hand[index].id;
    const problem = this.cardProblem(player, id);
    if (problem) fail(problem);
    const info = config.cards[id];
    const level = this.cardLevel(player, id).level;
    const value = info.values[level];
    const cup = this.available().find((item) => item.id === action.cup);
    if (info.target === 'glass' && !cup) fail('Choose a glass that hasn\'t been taken.');
    const target = this.isDuel ? this.players[1] : this.player(action.target);
    if (id === 'kiss' && (!target || target.departed || target.id === player.id || !this.roundOrder.includes(target.id))) {
      fail('Choose another player in this round.');
    }
    player.hand.splice(index, 1);
    this.totals.get(player.id).tricks++;
    if (this.isDuel && this.has('tax')) this.coins -= this.guestPrice(duelMoney.tax);
    this.say(player.name + ' played ' + info.name + ' Lv.' + (level === 3 ? 'MAX' : level + 1) + '.');
    switch (id) {
      case 'check': {
        player.known.push(cup.id);
        const others = this.available().filter((item) => !player.known.includes(item.id));
        if (others.length && chance(value, this.rng)) player.known.push(pick(others, this.rng).id);
        break;
      }
      case 'double':
        player.turn.need++;
        player.turn.half = value;
        player.turn.rewards++;
        player.turn.liverChance = info.liverChance[level];
        player.turn.selectOnly = true;
        break;
      case 'cool':
        player.intox = Math.max(0, player.intox - value[0]);
        player.capLoss += value[1];
        break;
      case 'bless':
        cup.abv *= value;
        cup.boosted = true;
        break;
      case 'bell': {
        const targets = this.roundOrder.slice(this.roundOrder.indexOf(player.id) + 1);
        for (const next of targets) {
          const p = this.player(next);
          if (!p.departed && chance(value, this.rng)) {
            p.turn.need++;
            p.turn.bells++;
            this.say('The bell hit ' + p.name + '.');
          }
        }
        break;
      }
      case 'hammer': {
        cup.broken = true;
        player.turn.hammerOnly = true;
        player.turn.need--;
        if (player.turn.bells > 0) player.turn.bells--;
        player.turn.rewards += level === 1 ? Number(chance(value, this.rng)) : value;
        const next = this.nextActor(player.id);
        if (next && !this.isDuel) this.player(next).turn.forbidden = true;
        break;
      }
      case 'doping':
        player.turn.doping.push(level);
        break;
      case 'heaven':
        cup.key = chance(50, this.rng) ? 'water' : 'spirit';
        cup.abv = config.drinks[cup.key].abv * (this.isDuel ? 1 : this.alcoholMultiplier());
        cup.boosted = false;
        break;
      case 'kiss':
        player.turn.kiss = { target: target.id, checks: value };
        player.turn.selectOnly = true;
        break;
      case 'reset':
        // The played card has already been removed. Restore just that slot.
        player.hand.splice(index, 0, this.randomCard());
        this.draw(player, Array.from({ length: value }, () => this.card('check')));
        break;
    }
    const tax = this.partyTaxForRank(level);
    if (tax) {
      player.intox += tax;
      if (player.intox >= config.kissUnlockIntox) this.kissUnlocked = true;
      this.say(player.name + ' paid the Trick Tax: intoxication +' + tax + '.');
    }
    if (id === 'hammer' && (!player.turn.need || !this.available().length)) return this.nextAction();
  }

  select(player, cupId) {
    const cup = this.available().find((item) => item.id === cupId);
    if (!cup) fail('That glass can no longer be chosen.');
    this.takeCups(player, [cup]);
  }

  // Invoked only by the room authority, never through a client action.
  timeoutTurn(id) {
    if ((this.isDuel && !this.humanDuel) || this.phase !== 'act' || this.active !== id) fail('That turn has already ended.');
    const player = this.player(id);
    if (player.overflow) {
      // Initial discard precedes the clock. Only newly appended reset bonuses
      // can overflow an already timed turn. Keep the original seven slots.
      const excess = player.hand.slice(config.handLimit);
      if (!excess.length) fail('Discard down to the hand limit first.');
      this.act(id, { type: 'discard-cards', cards: excess.map(c => c.uid) });
      this.say(player.name + ' ran out of time and discarded ' + excess.length + ' Check card(s) over the hand limit.');
    }
    const pool = this.available();
    const count = Math.min(player.turn.need - player.turn.takes.length, pool.length);
    const cups = shuffled(pool, this.rng).slice(0, count);
    this.say(player.name + ' ran out of time. Glasses chosen at random: ' + count + '.');
    this.confirmCups(player, cups.map(cup => cup.id));
  }

  confirmCups(player, cupIds) {
    const available = this.available();
    const count = Math.min(player.turn.need - player.turn.takes.length, available.length);
    if (!Array.isArray(cupIds) || count <= 0 || cupIds.length !== count || new Set(cupIds).size !== count) {
      fail('Choose the number of glasses required this turn.');
    }
    const cups = cupIds.map((id) => available.find((cup) => cup.id === id));
    if (cups.some((cup) => !cup)) fail('A chosen glass can no longer be taken.');
    this.takeCups(player, cups);
  }

  takeCups(player, cups) {
    for (const cup of cups) {
      cup.owner = player.id;
      player.turn.takes.push(cup.id);
    }
    player.turn.selectOnly = true;
    if (player.turn.takes.length >= player.turn.need || this.available().length === 0) this.nextAction();
  }

  nextActor(after) {
    return this.roundOrder.slice(this.roundOrder.indexOf(after) + 1)
      .find((id) => !this.player(id).departed);
  }

  nextAction() {
    const next = this.nextActor(this.active);
    const available = this.available();
    if (!next || !available.length) return this.settle();
    // Only positions change. Card targets, private knowledge, and pending effects use immutable IDs.
    if ((!this.isDuel || this.humanDuel) && available.length > 1) {
      const positions = available.map(cup => cup.slot ?? cup.id);
      const order = shuffled(positions, this.rng);
      if (order.every((slot, i) => slot === positions[i])) order.push(order.shift());
      available.forEach((cup, i) => { cup.slot = order[i]; });
    }
    this.active = next;
  }

  settle() {
    const eligible = this.living();
    const contestants = this.roundOrder.map((id) => this.player(id)).filter((p) => !p.departed);
    const drinks = new Map(contestants.map((p) => [p.id, this.cups.filter((cup) => cup.owner === p.id)]));
    const final = new Map();
    const raw = new Map();
    for (const p of contestants) {
      const cups = drinks.get(p.id);
      const total = cups.reduce((sum, cup) => sum + cup.abv, 0);
      const totals = this.totals.get(p.id);
      // Cup ABV includes drink multipliers. Intoxication effects do not change the payout.
      if (this.humanDuel) {
        const degrees = cups.reduce((sum, cup) => sum + (cup.key === 'water' ? 0 : Math.max(0, cup.abv)), 0);
        this.credit(degrees * this.soulIncomeMultiplier(), p);
      }
      for (const cup of cups) {
        if (cup.key === 'water') totals.water++;
        else {
          totals.drinks++;
          totals.degrees += cup.abv;
        }
      }
      let bonus = p.status.reduce((sum, effect) => sum + effect.amount, 0);
      let liver = 0;
      for (const card of p.hand) {
        if (card.id === 'liver') liver -= passiveAmount(card);
        else if (isPassive(card.id)) bonus += passiveAmount(card);
      }
      // Only positive changes can be reduced. Keep each cup's sobering effect.
      let gain = cups.reduce((sum, cup) => {
        const change = cup.abv + bonus;
        return sum + (change > 0 ? Math.max(0, change - liver) : change);
      }, 0);
      if (p.turn.half && chance(p.turn.half, this.rng)) gain = Math.trunc(gain / 2);
      if (p.id === this.anchor && this.has('decree')) gain = -gain;
      raw.set(p.id, total);
      final.set(p.id, gain);
      p.status = p.status.filter((effect) => --effect.turns > 0);
      p.hand = p.hand.filter(card => !isPassive(card.id) || --card.turns > 0);
    }
    // Each seat plays at most one kiss. Forward the running balance once in turn order.
    for (const p of contestants) {
      if (!p.turn.kiss || !final.has(p.turn.kiss.target)) continue;
      const target = p.turn.kiss.target;
      final.set(target, final.get(target) + final.get(p.id));
      final.set(p.id, 0);
    }
    const deaths = [];
    const pending = [];
    const result = [];
    const resultRewards = new Map();
    const anchorTotal = raw.get(this.anchor) ?? 0;
    const outcomes = contestants.map(p => {
      const cups = drinks.get(p.id);
      const capLoss = p.id !== this.anchor && cups.length && this.has('favor')
        ? (this.humanDuel ? (anchorTotal >= raw.get(p.id) ? 10 : 0) : Math.min(13, Math.max(0, anchorTotal - raw.get(p.id)))) : 0;
      const before = p.intox;
      const cap = this.cap(p, capLoss);
      let value = Math.max(0, before + final.get(p.id));
      if (p.id === this.anchor && this.has('last') && value >= cap && value - cap < config.overkillMargin) {
        value = Math.max(0, cap - 6);
      }
      return { p, cups, capLoss, before, cap, value };
    });
    if (outcomes.some(({ value }) => value >= config.kissUnlockIntox)) this.kissUnlocked = true;
    for (const { p, cups, capLoss, before, cap, value } of outcomes) {
      if (!this.isDrunk && p.role !== 'femme') {
        const rewards = [];
        const sources = new Map();
        for (const cup of cups) {
          // The original drinks carry a weighted basic draw, with a separate bonus for the seven sin drinks.
          const basic = this.basicDraw();
          rewards.push(basic);
          sources.set(basic.uid, cup.key);
          const id = config.drinks[cup.key].card;
          if (this.canDraw(id)) {
            const special = this.card(id);
            rewards.push(special);
            sources.set(special.uid, cup.key);
          }
        }
        rewards.push(...Array.from({ length: p.turn.rewards }, () => this.card('check')));
        if (p.turn.liverChance && chance(p.turn.liverChance, this.rng)) {
          rewards.push({ ...this.card('liver'), level: 0, turns: 2 });
        }
        for (const level of p.turn.doping) {
          for (const cup of cups) {
            const liver = { ...this.card('liver'), level, turns: 2 };
            rewards.push(liver);
            sources.set(liver.uid, cup.key);
          }
        }
        this.draw(p, rewards);
        if (p.turn.kiss) {
          p.hand = Array.from({ length: p.turn.kiss.checks }, () => this.card('check'));
          p.overflow = false;
        }
        resultRewards.set(p.id, {
          bottles: cups.map(cup => cup.key),
          cards: (p.turn.kiss ? p.hand : rewards).map(card => ({
            id: card.id, level: card.level ?? this.cardLevel(p, card.id).level, drink: sources.get(card.uid)
          }))
        });
      } else {
        resultRewards.set(p.id, { bottles: cups.map(cup => cup.key), cards: [] });
      }
      p.capLoss += capLoss;
      const excess = value - cap;
      let status = '';
      const overkill = excess >= config.overkillMargin;
      p.intox = value;
      if (excess >= 0) {
        p.lives--;
        if (p.lives <= 0) {
          if (!this.isDuel) {
            p.hand = [];
            p.overflow = false;
          }
          deaths.push({ id: p.id, excess, cap });
          status = 'Eliminated';
        } else {
          status = overkill ? 'Overkill' : 'Knocked Out';
          p.intox = 0;
          if (this.kind === 'normal' && !this.isDuel) pending.push(p.id);
        }
        this.say(p.name + ': ' + status + '. Lives left: ' + p.lives + '.');
      }
      result.push({
        id: p.id, cups: cups.map((cup) => ({ key: cup.key, name: config.drinks[cup.key].name, abv: cup.abv })),
        animationCups: Math.min(2, cups.length), delta: final.get(p.id), before, value, cap, status, overkill
      });
    }
    if (this.isDuel) {
      const drawn = drinks.get(this.players[1].id)?.length ?? 0;
      this.demonGlassProgress += this.has('triple') ? 3 : drawn * (this.has('double') ? 2 : 1);
      if (!this.humanDuel) this.coins += this.cups.reduce((sum, cup) => sum + Math.abs(cup.abv) * 2, 0);
    }
    this.last = { kind: this.kind, round: this.round, entries: result };
    this.resultRewards = resultRewards;
    this.active = null;
    const duelDraw = this.isDuel && result.length === 2 && result.every((entry) => entry.status);
    if (this.humanDuel && !duelDraw) {
      const fam = result.find(entry => entry.id === this.players[1].id);
      if (fam?.status && !this.players[1].departed) {
        const excess = fam.overkill ? fam.value - fam.cap : 0;
        const base = result.reduce((sum, entry) => sum + entry.value, 0) * duelMoney.victory;
        this.victoryIncome = this.credit((base + excess * duelMoney.overkill) * this.incomeMultiplier(), this.players[1]);
      }
    }
    if (!duelDraw) this.applyLifeCapChanges(eligible, result);
    if (this.finishForfeit()) return;
    if (duelDraw) {
      for (const p of contestants) {
        p.lives++;
        p.intox = 0;
      }
      for (const entry of result) entry.status = 'Double Knockout';
      this.say('Both went down in the same round. Lives are restored and the match restarts.');
      this.penalty = [];
      this.reseat = false;
      this.phase = 'result';
      return;
    }
    const survivors = this.living();
    if (survivors.length === 1) return this.end(survivors[0].id);
    if (!survivors.length) return this.decideWinner(deaths);
    if (this.kind === 'normal') this.reseat = false;
    if (deaths.length) this.reseat = true;
    this.penalty = pending;
    this.phase = 'result';
  }

  applyLifeCapChanges(players, entries) {
    const penalties = new Map();
    let totalPenalty = 0;
    const { first, step } = config.overkillCapPenalty;
    for (const entry of entries) {
      if (!entry.status) continue;
      const excess = entry.value - entry.cap;
      const penalty = entry.overkill ? Math.min(entry.cap - config.capFloor,
        first + Math.floor((excess - config.overkillMargin) / step)) : 0;
      this.player(entry.id).overkill += penalty;
      penalties.set(entry.id, penalty);
      totalPenalty += penalty;
    }
    for (const player of players) {
      const otherLifeLosses = penalties.size - Number(penalties.has(player.id));
      const otherOverkillPenalty = totalPenalty - (penalties.get(player.id) ?? 0);
      player.capBonus += otherLifeLosses * config.lifeCapBonus + otherOverkillPenalty;
    }
  }

  decideWinner(deaths) {
    deaths.sort((a, b) => a.excess - b.excess || b.cap - a.cap);
    const top = deaths[0];
    if (!top) return this.end(this.hostId);
    const tied = deaths.filter((item) => item.excess === top.excess && item.cap === top.cap);
    if (tied.length === 1) return this.end(top.id);
    if (this.isDrunk) return this.end(pick(tied, this.rng).id);
    this.startDice('win', tied.map((item) => item.id));
  }

  continue() {
    if (this.finishForfeit()) return;
    if (this.isDrunk) {
      // A penalty uses the current seating order without consuming another rotation.
      const pending = this.order.filter(id => this.penalty.includes(id));
      if (this.kind === 'normal') this.order.push(this.order.shift());
      const live = this.living().map(p => p.id);
      this.order = this.order.filter(id => live.includes(id));
      return pending.length ? this.beginRound(pending, 'penalty') : this.beginRound();
    }
    this.removeDeparted();
    if (this.humanDuel) return this.beginRound();
    if (this.penalty.length === 1) return this.beginRound(this.penalty, 'penalty');
    if (this.penalty.length > 1) return this.startDice('penalty', this.penalty);
    if (this.reseat && !this.humanDuel) return this.startDice('normal', this.living().map((p) => p.id));
    if (!this.isDuel) this.order.unshift(this.order.pop());
    this.beginRound();
  }

  end(winner) {
    this.winner = winner;
    this.phase = 'ended';
    this.active = null;
    const totals = [...this.totals.values()];
    const leaders = Object.fromEntries(['drinks', 'tricks', 'degrees', 'water', 'ruleTarget'].map((stat) => {
      const count = Math.max(...totals.map((entry) => entry[stat]));
      const players = count > 0 ? totals.filter((entry) => entry[stat] === count).map((entry) => entry.player) : [];
      return [stat, { count, players }];
    }));
    this.summary = { winner: this.totals.get(winner).player, leaders };
    this.say(this.player(winner).name + ' wins the match.');
  }

  view(id) {
    const local = this.player(id);
    if (!local) fail('Join a room first.');
    const spent = this.phase !== 'lobby';
    const isYourTurn = this.phase === 'act' && this.active === id;
    const inspectHand = this.humanDuel && local.role === 'femme' &&
      ['choose-menu', 'review-menu', 'act'].includes(this.phase) && (this.has('limit') || this.has('ban'));
    const guest = this.players[0];
    const targetedPlayer = this.phase === 'act' && this.kind === 'normal' &&
      this.rules.some(key => seatTargetedRules.has(key)) ? this.player(this.anchor) : undefined;
    const opponents = this.players.map((p) => ({
      id: p.id, name: p.name, seat: p.seat, role: p.role, intox: p.intox ?? 0, cap: spent ? this.cap(p) : null,
      lives: p.lives ?? null, cards: p.hand?.length ?? 0, selected: p.turn?.takes.length ?? 0,
      departed: p.departed === true, forbidden: p.turn?.forbidden ?? false,
      soulKey: p.soulChoice ?? undefined,
      status: p.status ? this.effects(p).map((item) => item.name) : []
    }));
    return {
      settings: this.settings, phase: this.phase, hostId: this.hostId, selfId: id, active: this.active,
      round: this.round, kind: this.kind, order: (this.roundOrder || this.order).filter((id) => {
        const player = this.player(id);
        return player && !player.departed;
      }), direction: this.direction,
      players: opponents, winner: this.winner, summary: this.summary, dice: this.dice, log: this.log,
      activeSouls: [...this.chosenSouls].map(key => describeSoul(key, this.humanDuel)),
      rules: this.rules.map((key) => {
        const { name, description, stages, cost } = config.femmeRules[key];
        return { key, name, stages, cost,
          description: this.humanDuel && duelDescriptions[key] ? duelDescriptions[key] : key === 'triple' && !this.isDuel && this.has('double') ? 'Stacks with Double: all drinks have six times the ABV this round.' :
            key === 'tax' && !this.isDuel ? partyTrickTaxDescription :
            key === 'ban' && this.bannedCard ? `${config.cards[this.bannedCard].name} can't be played by anyone this round. Every copy is affected.` : description };
      }),
      ruleTarget: targetedPlayer && !targetedPlayer.departed ? targetedPlayer.id : undefined,
      roundLimitCard: this.limitedCard && this.has('limit') ? config.cards[this.limitedCard].name : null,
      roundBanCard: this.bannedCard && this.has('ban') ? config.cards[this.bannedCard].name : null,
      coins: this.isDuel ? this.coinsFor(this.player(id)) : null,
      coinBalances: this.humanDuel ? { guest: this.duelCoins.guest, femme: this.duelCoins.femme } : undefined,
      victoryIncome: this.victoryIncome,
      menuReward: this.phase === 'review-menu' ? this.menus[this.menuIndex].reward : undefined,
      menuBreakdown: this.phase === 'review-menu' ? this.deckBreakdown(this.roundOffer) : undefined,
      discardReward: this.humanDuel ? duelMoney.discard * this.incomeMultiplier() : undefined,
      rerollCost: this.humanDuel ? this.refreshPrice() : this.rerolls ? this.settings.stage * 10 : 0,
      offer: ['review-menu', 'deal', 'act', 'result'].includes(this.phase) ? this.roundOffer.map(drink => {
        const id = config.drinks[drink.key].card;
        return { ...drink, reward: !this.isDrunk && this.canDraw(id) ? config.cards[id].name : null };
      }) : [],
      shuffleId: (!this.isDuel || this.humanDuel) && this.phase === 'act' ? [this.round, this.kind, this.active].join(':') : undefined,
      cups: this.cups.map((cup) => ({
        id: cup.id, slot: cup.slot ?? cup.id, selectedBy: cup.owner, broken: cup.broken, boosted: cup.boosted,
        visible: local.known?.includes(cup.id) ? { name: config.drinks[cup.key].name, abv: cup.abv } : null
      })),
      local: {
        duelRules: this.phase === 'choose-rule' && id === this.active ?
          this.rulePool.map(key => ({ key, name: config.femmeRules[key].name, description: duelDescriptions[key] ?? config.femmeRules[key].description })) : undefined,
        candidates: inspectHand ? guest.hand.map(item => this.describeCard(guest, item.id, item)) :
          this.pickingCard && this.phase === 'choose-menu' ? [] : undefined,
        duelRewards: this.phase === 'choose-menu' && !this.pickingCard && id === this.active ? this.menus.map(m => m.reward) : undefined,
        duelMenus: this.phase === 'choose-menu' && !this.pickingCard && id === this.active ? this.menus.map(m => m.offer) : undefined,
        limitedCard: this.limitedCard && this.has('limit') ? this.describeCard(this.humanDuel ? guest : local, this.limitedCard) : undefined,
        bannedCard: this.bannedCard && this.has('ban') ?
          { ...this.describeCard(this.humanDuel ? guest : local, this.bannedCard), disabled: 'This card is banned for everyone this round.' } : undefined,
        canSwap: this.canSwap(local) || undefined,
        cost: this.humanDuel && this.canSwap(local) ? this.guestPrice(duelFees.swap) : undefined,
        soulOptions: this.phase === 'souls' && (this.humanDuel ? id === this.active : local.soulChoice === undefined)
          ? local.soulOptions?.map(key => describeSoul(key, this.humanDuel))
          : undefined,
        need: local.turn?.need ?? 1, selected: local.turn?.takes.length ?? 0, overflow: local.overflow ?? false,
        discardNeed: Math.max(0, (local.hand?.length ?? 0) - config.handLimit),
        rewards: ['result', 'ended'].includes(this.phase) && this.last?.round === this.round &&
          this.last.kind === this.kind ? this.resultRewards?.get(id) : undefined,
        cards: (local.hand ?? []).map((item) => ({
          ...item, ...this.describeCard(local, item.id, item),
          disabled: isYourTurn ? this.cardProblem(local, item.id) : 'Waiting for your turn'
        }))
      },
      last: this.last
    };
  }
}
