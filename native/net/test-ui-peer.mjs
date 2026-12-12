import { readFileSync } from 'node:fs';
import { connect } from 'node:net';
import { join } from 'node:path';

const [profile, portText, leaveAfterText, portrait = 'a02'] = process.argv.slice(2);
if (!profile || !portText) throw new Error('Usage: node test-ui-peer.mjs PROFILE ACTUAL_HOST_PORT [LEAVE_AFTER_MS]');
const port = Number(portText);
const leaveAfter = leaveAfterText ? Number(leaveAfterText) : 0;
const key = /^key=([0-9a-f]+)$/im.exec(readFileSync(join(profile, 'Room.ini'), 'utf8'))?.[1];
if (!key || !Number.isInteger(port) || port < 1024 || port > 65535) throw new Error('Invalid test profile or port');

const socket = connect({ host: '127.0.0.1', port });
let pending = Buffer.alloc(0);
let lastRevision;
let passed = false;
let leaveTimer;

function send(text) {
  const body = Buffer.from(text);
  const header = Buffer.alloc(2);
  header.writeUInt16BE(body.length);
  socket.write(Buffer.concat([header, body]));
}
function act(view, action, value = 0) {
  send(`ACT ${view.version} ${action} ${value} 0`);
}
function receive(frame) {
  if (frame.startsWith('READY ')) {
    process.stdout.write(frame + '\n');
    return;
  }
  if (frame.startsWith('RULE_ERROR ')) {
    process.stdout.write(frame + '\n');
    return;
  }
  if (frame.startsWith('MATCH ')) {
    const view = JSON.parse(frame.slice(6));
    if (leaveAfter > 0 && !leaveTimer) {
      leaveTimer = setTimeout(() => {
        passed = true;
        socket.end();
      }, leaveAfter);
    }
    if (lastRevision === view.version) return;
    lastRevision = view.version;
    process.stdout.write(`revision ${view.version} ${view.phase} round ${view.round}\n`);
    if (view.performanceVersion && !view.resultRevealed) {
      act(view, 'performance-ready', view.performanceVersion);
    } else if (view.phase === 'ended') {
      passed = true;
      process.stdout.write(`winner seat ${view.winner}\n`);
    } else if (view.phase === 'result') {
      act(view, 'result-ready', view.resultVersion);
    } else if (view.local.soulOptions?.length) {
      act(view, 'choose-soul', 1);
    } else if (view.phase === 'dice' && view.dice.candidates.includes(view.selfId) &&
               !Object.hasOwn(view.dice.results, view.selfId)) {
      act(view, 'roll');
    } else if (view.active === view.selfId) {
      if (view.phase === 'direction') act(view, 'direction', 1);
      if (view.phase === 'act') {
        if (view.local.overflow) act(view, 'discard', view.local.cards[0].uid);
        else {
          const choices = view.cups.filter(cup => !cup.selectedBy && !cup.broken)
            .slice(0, view.local.need - view.local.selected);
          act(view, 'confirm-cups', choices.reduce((mask, cup) => mask | (1 << (cup.id - 1)), 0));
        }
      }
    }
    return;
  }
  if (frame === 'FINISH' || frame === 'ABORT' || frame === 'FULL' || frame === 'REJECT') socket.end();
}

socket.on('connect', () => send('HELLO 13 ' + key.toUpperCase() + ' ' + portrait + ' -'));
socket.on('data', chunk => {
  pending = Buffer.concat([pending, chunk]);
  while (pending.length >= 2) {
    const length = pending.readUInt16BE();
    if (pending.length < length + 2) break;
    const frame = pending.toString('utf8', 2, length + 2);
    pending = pending.subarray(length + 2);
    receive(frame);
  }
});
socket.setTimeout(120000, () => socket.end());
socket.on('close', () => {
  if (leaveTimer) clearTimeout(leaveTimer);
  if (!passed) process.exitCode = 1;
});
