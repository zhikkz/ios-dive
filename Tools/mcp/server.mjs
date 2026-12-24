// MCP for agents on one side, the phone on the other. Nothing here is open:
// an agent needs its token on every request, a phone proves every message.
import { createServer as plainServer } from 'node:http';
import { createServer as secureServer } from 'node:https';
import { isIP } from 'node:net';
import { Lines, Refused } from './line.mjs';
import { LOOKING, MANUAL, TOOLS, toolsFor } from './tools.mjs';

const MODERN = ['2026-07-28'];
const LEGACY = ['2025-11-25', '2025-06-18', '2025-03-26'];
const SELF = { name: 'ios-dive', title: 'iOS Dive', version: '1.0.0' };
const META = 'io.modelcontextprotocol/';
const LIMITS = { agent: 256 << 10, small: 4 << 10, phone: 4 << 20 };

class Reply extends Error {
  constructor(status, body, headers = {}) { super(String(status)); Object.assign(this, { status, body, headers }); }
}
const failure = (id, code, message, data) => ({ jsonrpc: '2.0', id: id ?? null, error: { code, message, ...(data && { data }) } });

/// Counts per minute, and forgets the rest.
class Tally {
  #seen = new Map();
  constructor(most, now) { this.most = most; this.now = now; }
  over(who) {
    const minute = Math.floor(this.now() / 60_000), entry = this.#seen.get(who);
    if (this.#seen.size > 5000) this.#seen.clear();
    const count = entry?.minute === minute ? entry.count + 1 : 1;
    this.#seen.set(who, { minute, count });
    return count > this.most;
  }
}

/// One household or machine. With IPv6 each has a whole range of addresses.
function place(address) {
  const plain = address.replace(/^::ffff:(?=\d+\.)/i, '').split('%')[0];
  if (isIP(plain) !== 6) return plain;
  const [head, tail] = plain.split('::').map(part => part.split(':').filter(Boolean));
  const groups = tail ? [...head, ...Array(Math.max(0, 8 - head.length - tail.length)).fill('0'), ...tail] : head;
  return groups.slice(0, 4).map(group => parseInt(group, 16).toString(16)).join(':') + '::/64';
}
/// Those who haven't proven anything yet, oldest first. When there are too many
/// from one place, or altogether, the oldest has to go. Nobody new is turned
/// away, so a stranger can't keep out the phone or an agent beside them.
class Doorstep {
  #open = new Set();
  constructor(each, all) { Object.assign(this, { each, all }); }
  /// Returns how to leave it again, in either way.
  enter(who, goAway) {
    const guest = { who, goAway }, theirs = [...this.#open].filter(each => each.who === who);
    const [oldest] = theirs.length >= this.each ? theirs : this.#open.size >= this.all ? this.#open : [];
    if (oldest) { this.#open.delete(oldest); oldest.goAway(); }
    this.#open.add(guest);
    return () => { this.#open.delete(guest); };
  }
}

async function read(request, most, within) {
  const type = (request.headers['content-type'] ?? '').split(';')[0].trim().toLowerCase();
  if (type !== 'application/json') throw new Reply(415, { error: 'type' });
  if (Number(request.headers['content-length'] ?? 0) > most) throw new Reply(413, { error: 'size' });
  const parts = [], timer = within && setTimeout(() => request.destroy(), within);
  let size = 0;
  try {
    for await (const part of request) {
      size += part.length;
      if (size > most) throw new Reply(413, { error: 'size' });
      parts.push(part);
    }
  } finally { clearTimeout(timer); }
  return Buffer.concat(parts);
}
/// A name that isn't plain ASCII comes encoded in a header.
function decoded(header) {
  const [, hidden] = /^=\?base64\?([A-Za-z0-9+/]*={0,2})\?=$/.exec(header ?? '') ?? [];
  return hidden === undefined ? header : Buffer.from(hidden, 'base64').toString('utf8');
}
function parse(bytes) {
  try { return JSON.parse(bytes.toString('utf8')); } catch { return undefined; }
}

/// `to` is the address people and phones use, such as https://phone.example.com
export function createDive(store, { to, origins = [], tls, proxied = false, now = Date.now, patience } = {}) {
  const lines = new Lines(store, { to, now, patience });
  const strangers = new Tally(30, now), busy = new Tally(240, now);
  // Half-sent requests to pair or start, and connections that proved nothing so far.
  const halfway = new Doorstep(16, 400), callers = new Doorstep(40, 600), leaving = new Map();
  const socketOf = ({ remoteAddress, remotePort }) => `${remoteAddress} ${remotePort}`;
  // What agents are waiting for, by token and request, so that they can call it off.
  const calls = new Map(), callOf = (agent, id) => `${agent.id} ${JSON.stringify(id)}`;
  const from = request => {
    const told = proxied ? String(request.headers['x-forwarded-for'] ?? '').split(',').pop().trim() : '';
    return place(isIP(told) ? told : request.socket.remoteAddress ?? '');
  };

  // MARK: Agents

  function whose(request) {
    const [, bearer] = /^Bearer +(\S+) *$/i.exec(request.headers.authorization ?? '') ?? [];
    const agent = store.agent(bearer);
    if (agent) {
      request.known();
      if (busy.over(agent.id)) throw new Reply(429, { error: 'too many requests' }, { 'retry-after': '30' });
      return agent;
    }
    // Only those without a good token are ever slowed down by this.
    if (strangers.over(from(request))) throw new Reply(429, { error: 'too many requests' }, { 'retry-after': '60' });
    store.refuse({ what: 'agent refused', from: from(request) });
    throw new Reply(401, { error: 'unauthorized' }, { 'www-authenticate': `Bearer realm="ios-dive"${bearer ? ', error="invalid_token"' : ''}` });
  }

  /// The version a request speaks, and whether it is one without a handshake.
  function era(request, message) {
    const meta = message.params?._meta, named = meta?.[META + 'protocolVersion'], header = request.headers['mcp-protocol-version'];
    if (message.method === 'initialize') return false;
    if (named === undefined && (header === undefined || LEGACY.includes(header))) return false;
    const bad = (code, words, data) => new Reply(400, failure(message.id, code, words, data));
    if (named === undefined && message.id === undefined && MODERN.includes(header)) return true;
    if (typeof named !== 'string' || typeof meta[META + 'clientCapabilities'] !== 'object') {
      if (header !== undefined && !MODERN.includes(header)) throw bad(-32022, 'Unsupported protocol version', { supported: [...MODERN, ...LEGACY], requested: String(header) });
      throw bad(-32602, 'Invalid params: _meta lacks the protocol version or the client capabilities');
    }
    if (header !== named) throw bad(-32020, 'Header mismatch: MCP-Protocol-Version');
    if (!MODERN.includes(named)) throw bad(-32022, 'Unsupported protocol version', { supported: [...MODERN, ...LEGACY], requested: named });
    if (request.headers['mcp-method'] !== message.method) throw bad(-32020, 'Header mismatch: Mcp-Method');
    if (message.method === 'tools/call' && decoded(request.headers['mcp-name']) !== message.params?.name) throw bad(-32020, 'Header mismatch: Mcp-Name');
    return true;
  }

  async function agents(request, response) {
    // Browsers name the page they come from. No page has any business here.
    if (request.headers.origin !== undefined && !origins.includes(request.headers.origin)) throw new Reply(403, { error: 'origin' });
    if (request.method !== 'POST') throw new Reply(405, { error: 'method' }, { allow: 'POST' });
    const agent = whose(request);
    const message = parse(await read(request, LIMITS.agent));
    if (message === undefined) throw new Reply(400, failure(null, -32700, 'Parse error'));
    if (!message || Array.isArray(message) || message.jsonrpc !== '2.0' || typeof message.method !== 'string'
      || !['string', 'number', 'undefined'].includes(typeof message.id) || (message.params !== undefined && (typeof message.params !== 'object' || !message.params || Array.isArray(message.params)))) {
      throw new Reply(400, failure(null, -32600, 'Invalid request'));
    }
    const modern = era(request, message), { id, method, params = {} } = message;
    // Clients say so when their user stops them, and may leave the request itself open.
    if (method === 'notifications/cancelled') for (const stop of [...calls.get(callOf(agent, params.requestId)) ?? []]) stop();
    if (id === undefined) throw new Reply(202);
    const answer = result => new Reply(200, { jsonrpc: '2.0', id, result: modern ? { resultType: 'complete', ...result, _meta: { [META + 'serverInfo']: SELF } } : result });
    const kept = modern ? { ttlMs: 300_000, cacheScope: 'private' } : {};
    switch (method) {
      case 'initialize':
        return answer({
          protocolVersion: LEGACY.includes(params.protocolVersion) ? params.protocolVersion : LEGACY[0],
          capabilities: { tools: {} }, serverInfo: SELF, instructions: MANUAL,
        });
      case 'server/discover':
        return answer({ supportedVersions: [...MODERN, ...LEGACY], capabilities: { tools: {} }, instructions: MANUAL, ...kept });
      case 'ping': return answer({});
      case 'tools/list': return answer({ tools: toolsFor(agent), ...kept });
      case 'tools/call': return answer(await call(agent, params, then => response.once('close', then)));
      default: throw new Reply(modern ? 404 : 200, failure(id, -32601, 'Method not found'));
    }
    async function call(agent, { name, arguments: args = {} }, gone) {
      if (!TOOLS.some(tool => tool.name === name)) throw new Reply(200, failure(id, -32602, 'Unknown tool'));
      if (typeof args !== 'object' || !args || Array.isArray(args)) throw new Reply(200, failure(id, -32602, 'Invalid arguments'));
      if (agent.look && !LOOKING.has(name)) return { content: [{ type: 'text', text: 'This token may only look at the screen.' }], isError: true };
      const started = now(), key = callOf(agent, id), stops = calls.get(key) ?? new Set();
      calls.set(key, stops);
      let mine;
      const done = await lines.run(agent, name, args, stop => { mine = stop; stops.add(stop); gone(stop); });
      stops.delete(mine);
      if (!stops.size && calls.get(key) === stops) calls.delete(key);
      store.log({ what: 'step', phone: agent.phone, agent: agent.id, name: agent.name, tool: name, ok: done.ok === true, ms: now() - started });
      // Taken away or run out in the meantime: it doesn't get to see the screen.
      if (!store.agent(/(\S+) *$/.exec(request.headers.authorization)[1])) throw new Reply(401, { error: 'unauthorized' }, { 'www-authenticate': 'Bearer realm="ios-dive", error="invalid_token"' });
      const content = [{ type: 'text', text: String(done.text ?? (done.ok ? 'Done.' : 'That didn’t work.')).slice(0, 64_000) }];
      if (typeof done.image === 'string' && /^[A-Za-z0-9+/]+={0,2}$/.test(done.image)) content.push({ type: 'image', data: done.image, mimeType: 'image/jpeg' });
      return { content, isError: done.ok !== true };
    }
  }

  // MARK: Phones

  async function phones(request, response, path) {
    if (request.headers.origin !== undefined) throw new Reply(403, { error: 'origin' });
    if (request.method !== 'POST') throw new Reply(405, { error: 'method' }, { allow: 'POST' });
    if (path === '/phone/next') {
      const id = String(request.headers['dive-session'] ?? '');
      // Nobody without an open session gets to send a picture.
      if (!lines.knows(id)) throw new Reply(401, { error: 'session' });
      request.known();
      const body = await read(request, LIMITS.phone);
      const next = await lines.next({ session: id, count: Number(request.headers['dive-count']), proof: request.headers['dive-proof'], body, closed: then => response.once('close', then) });
      throw new Reply(200, next.body, { 'dive-proof': next.proof });
    }
    const leave = halfway.enter(from(request), () => request.destroy());
    const body = parse(await read(request, LIMITS.small, 5000).finally(leave));
    try {
      const said = path === '/phone/pair' ? lines.pair(body) : lines.open(body);
      request.known();
      return new Reply(200, said);
    } catch (error) {
      if (error instanceof Refused) {
        if (strangers.over(from(request))) throw new Reply(429, { error: 'too many requests' }, { 'retry-after': '60' });
        store.refuse({ what: error.what, from: from(request) });
      }
      throw error;
    }
  }

  async function answer(request, response) {
    let reply, known = false;
    request.known = () => { known = true; leaving.get(socketOf(request.socket))?.(); };
    try {
      const path = String(request.url).split('?')[0];
      if (path === '/mcp') reply = await agents(request, response);
      else if (['/phone/pair', '/phone/start', '/phone/next'].includes(path)) reply = await phones(request, response, path);
      else if (path === '/healthz' && request.method === 'GET') reply = new Reply(200, { ok: true });
      else reply = new Reply(404, { error: 'not found' });
    } catch (error) {
      if (error instanceof Reply) reply = error;
      else if (error instanceof Refused) reply = new Reply(error.status, { error: error.word });
      else {
        if (!request.destroyed) console.error('Unexpected:', error?.message);
        reply = new Reply(500, { error: 'server' });
      }
    }
    if (response.destroyed) return;
    const body = reply.body === undefined ? '' : typeof reply.body === 'string' ? reply.body : JSON.stringify(reply.body);
    response.writeHead(reply.status, {
      ...(body && { 'content-type': 'application/json' }), 'content-length': Buffer.byteLength(body),
      'cache-control': 'no-store', 'x-content-type-options': 'nosniff',
      // Only those who proved who they are may keep a connection.
      ...(!known && { connection: 'close' }), ...reply.headers,
    });
    response.end(body);
  }

  const options = { requestTimeout: 30_000, headersTimeout: 10_000, connectionsCheckingInterval: 5000, keepAliveTimeout: 75_000, maxHeaderSize: 16 << 10 };
  const server = tls ? secureServer({ ...options, ...tls, minVersion: 'TLSv1.2', handshakeTimeout: 10_000 }, answer) : plainServer(options, answer);
  server.maxConnections = 800;
  // Some are always left for those who proved who they are. Behind a proxy they all come from the proxy.
  if (!proxied) {
    server.on('connection', socket => {
      const name = socketOf(socket), leave = callers.enter(place(socket.remoteAddress ?? ''), () => socket.destroy());
      const gone = () => { leave(); if (leaving.get(name) === gone) leaving.delete(name); };
      leaving.set(name, gone);
      socket.once('close', gone);
    });
  }
  return { server, lines };
}
