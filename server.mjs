import { createServer } from 'node:http';
import { randomBytes } from 'node:crypto';
import { networkInterfaces } from 'node:os';
import { readFile } from 'node:fs/promises';
import { resolve, extname, sep } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { Match, config } from './engine.mjs';

const root = fileURLToPath(new URL('./output/地狱酒局-0.1.0/后续工作稿/public/', import.meta.url));
const version = '0.1.0';
const mime = {
  '.html': 'text/html; charset=utf-8', '.mjs': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8',
  '.webp': 'image/webp', '.png': 'image/png', '.jpg': 'image/jpeg', '.svg': 'image/svg+xml', '.woff2': 'font/woff2'
};

const randomCode = () => randomBytes(4).toString('hex').toUpperCase();
const token = () => randomBytes(24).toString('hex');
const noCache = { 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' };

function json(response, status, payload) {
  response.writeHead(status, { ...noCache, 'Content-Type': 'application/json; charset=utf-8' });
  response.end(JSON.stringify(payload));
}
async function readInput(request) {
  if (!request.headers['content-type']?.startsWith('application/json')) throw new Error('Invalid request format.');
  let data = '';
  for await (const chunk of request) {
    data += chunk.toString('utf8');
    if (data.length > 4096) throw new Error('The request is too long.');
  }
  try { return JSON.parse(data); }
  catch { throw new Error('Invalid request content.'); }
}

export function createLinkServer({ rng } = {}) {
  const rooms = new Map();
  const app = createServer(async (request, response) => {
    try {
      const url = new URL(request.url, 'http://link.invalid');
      const path = url.pathname;
      if (!['GET', 'POST'].includes(request.method)) return json(response, 405, { error: 'Operation not supported.' });
      if (request.method === 'POST' && request.headers.origin) {
        let origin;
        try { origin = new URL(request.headers.origin); } catch { /* invalid origin */ }
        if (!origin || origin.host !== request.headers.host) return json(response, 403, { error: 'Origin mismatch.' });
      }
      if (path === '/api/info' && request.method === 'GET') {
        return json(response, 200, {
          app: 'phantom-toast-link', version, caps: config.partyCap, stages: config.duelStages,
          hosts: Object.values(networkInterfaces()).flat().filter((ip) => ip.family === 'IPv4' && !ip.internal)
            .map((ip) => ip.address),
          port: app.address().port
        });
      }
      if (path === '/api/rooms' && request.method === 'POST') {
        const body = await readInput(request);
        const name = validName(body?.name);
        if (rooms.size >= 48) throw new Error('The room limit has been reached.');
        const match = new Match(body.settings, rng);
        let code = randomCode();
        while (rooms.has(code)) code = randomCode();
        const room = { match, updated: Date.now(), seats: new Map(), revision: 1, heartbeat: new Map() };
        const session = openSeat(room, name);
        rooms.set(code, room);
        return json(response, 201, { code, session });
      }
      const route = /^\/api\/rooms\/([A-F0-9]{8})\/(join|state|action)$/i.exec(path);
      if (route) {
        const room = rooms.get(route[1].toUpperCase());
        if (!room) return json(response, 404, { error: 'Room not found.' });
        if (route[2] === 'join' && request.method === 'POST') {
          const body = await readInput(request);
          const session = openSeat(room, validName(body?.name));
          room.revision++;
          return json(response, 201, { code: route[1].toUpperCase(), session });
        }
        const auth = request.headers.authorization;
        const id = typeof auth === 'string' && room.seats.get(auth.slice(7));
        if (!auth?.startsWith('Bearer ') || !id) return json(response, 401, { error: 'Your seat has expired. Please join again.' });
        room.updated = Date.now();
        room.heartbeat.set(id, room.updated);
        if (route[2] === 'action' && request.method === 'POST') {
          const body = await readInput(request);
          const concurrentSoulPick = body?.action?.type === 'choose-soul' &&
            Number.isSafeInteger(body.revision) && body.revision > 0 && body.revision < room.revision;
          if (body?.revision !== room.revision && !concurrentSoulPick) {
            return json(response, 409, { error: 'The table has changed. Please try again.' });
          }
          if (body.action?.type === 'leave') {
            room.match.leaveLobby(id);
            room.seats.delete(auth.slice(7));
            room.heartbeat.delete(id);
            room.revision++;
            if (!room.seats.size) rooms.delete(route[1].toUpperCase());
            return json(response, 200, { left: true });
          }
          if (room.match.act(id, body.action) !== false) room.revision++;
          return json(response, 200, state(room, id));
        }
        if (route[2] === 'state' && request.method === 'GET') return json(response, 200, state(room, id));
        return json(response, 405, { error: 'Operation not supported.' });
      }
      if (path.startsWith('/api/')) return json(response, 404, { error: 'Endpoint not found.' });
      if (request.method !== 'GET') return json(response, 405, { error: 'Operation not supported.' });
      const local = resolve(root, '.' + (path === '/' ? '/index.html' : decodeURIComponent(path)));
      if (!local.startsWith(root.endsWith(sep) ? root : root + sep) || !Object.hasOwn(mime, extname(local))) {
        return json(response, 404, { error: 'Page not found.' });
      }
      let content;
      try { content = await readFile(local); }
      catch { return json(response, 404, { error: 'Page not found.' }); }
      response.writeHead(200, {
        ...noCache, 'Content-Type': mime[extname(local)],
        'Content-Security-Policy': "default-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'"
      });
      response.end(content);
    } catch (error) {
      if (!response.headersSent) json(response, 400, { error: error.message || 'Request failed.' });
      else response.end();
    }
  });
  const timer = setInterval(() => {
    for (const [code, room] of rooms) {
      if (Date.now() - room.updated > 3 * 60 * 60 * 1000) rooms.delete(code);
    }
  }, 60000);
  timer.unref();
  app.once('close', () => clearInterval(timer));
  return app;
}

function validName(name) {
  if (typeof name !== 'string') throw new Error('Enter a nickname.');
  const clean = name.replace(/[\u0000-\u001f\u007f]/gu, '').trim();
  if (!clean || Array.from(clean).length > 16) throw new Error('Nicknames must be 1 to 16 characters.');
  return clean;
}
function openSeat(room, name) {
  const id = randomBytes(6).toString('hex');
  const session = token();
  room.match.addPlayer(id, name);
  room.seats.set(session, id);
  room.heartbeat.set(id, Date.now());
  room.updated = Date.now();
  return session;
}
function state(room, id) {
  const view = room.match.view(id);
  const now = Date.now();
  return {
    revision: room.revision, ...view,
    players: view.players.map((p) => ({ ...p, online: now - (room.heartbeat.get(p.id) ?? 0) < 8000 }))
  };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const port = Number(process.env.PUKEY_LINK_PORT ?? 41737);
  const host = process.env.PUKEY_LINK_HOST ?? '0.0.0.0';
  const server = createLinkServer();
  server.on('error', (error) => {
    console.error('Could not start the multiplayer server: ', error.message);
    process.exitCode = 1;
  });
  server.listen(port, host, () => console.log('Hell Bar http://127.0.0.1:' + server.address().port));
}
