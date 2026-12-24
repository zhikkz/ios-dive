// The MCP server with real requests: agents with tokens on one side, a made-up
// phone that speaks the phone's half on the other. Run: node --test Tests/MCP/server.test.mjs
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { execFileSync, spawnSync } from 'node:child_process';
import { chmodSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { connect } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createDive } from '../../Tools/mcp/server.mjs';
import { nonce, pairing, plainCode, same, session, shownCode } from '../../Tools/mcp/proof.mjs';
import { Store } from '../../Tools/mcp/store.mjs';
import { TOOLS } from '../../Tools/mcp/tools.mjs';

const pause = ms => new Promise(done => setTimeout(done, ms));
const TO = 'https://phone.example.com', MODERN = '2026-07-28', META = 'io.modelcontextprotocol/';

class Phone {
  constructor(base, to = TO) { Object.assign(this, { base, to, count: 0, done: [] }); }
  async post(path, body, headers = {}) {
    const text = typeof body === 'string' ? body : JSON.stringify(body);
    const reply = await fetch(this.base + path, { method: 'POST', headers: { 'content-type': 'application/json', ...headers }, body: text });
    return { status: reply.status, proof: reply.headers.get('dive-proof'), text: await reply.text() };
  }
  async pair(code, name = 'My iPhone', change = {}) {
    const mine = nonce();
    const reply = await this.post('/phone/pair', { to: this.to, name, nonce: mine, proof: pairing.asks(code, { to: this.to, name, nonce: mine }).toString('base64'), ...change });
    if (reply.status !== 200) return reply.status;
    const { id, nonce: theirs, proof } = JSON.parse(reply.text), words = { to: this.to, id, phone: mine, server: theirs };
    assert(same(pairing.answers(code, words), proof), 'the server knew the code');
    Object.assign(this, { id, key: pairing.key(code, words) });
    return 200;
  }
  async start() {
    this.mine = nonce();
    this.greeting = { phone: this.id, nonce: this.mine, proof: session.asks(this.key, { to: this.to, id: this.id, phone: this.mine }).toString('base64') };
    const reply = await this.post('/phone/start', this.greeting);
    if (reply.status !== 200) return reply.status;
    const said = JSON.parse(reply.text), words = { to: this.to, id: this.id, phone: this.mine, server: said.nonce, session: said.session };
    assert(same(session.answers(this.key, words), said.proof), 'the server has the key');
    Object.assign(this, { session: said.session, keys: session.keys(this.key, words), count: 0 });
    return 200;
  }
  signed(value, count = ++this.count) {
    const body = JSON.stringify(value);
    return [body, { 'dive-session': this.session, 'dive-count': String(count), 'dive-proof': session.proof(this.keys.up, this.session, count, body).toString('base64') }];
  }
  async next(value = {}) {
    const [body, headers] = this.signed({ done: this.done, ...value }), count = this.count;
    this.last = [body, headers];
    const reply = await this.post('/phone/next', body, headers);
    if (reply.status !== 200) return reply.status;
    assert(same(session.proof(this.keys.down, this.session, count, reply.text), reply.proof), 'the answer is from the server');
    this.done = [];
    return JSON.parse(reply.text);
  }
  /// Does what it is told until it is stopped.
  async live(act = step => ({ ok: true, text: `did ${step.tool}`, image: Buffer.from('picture').toString('base64') })) {
    this.steps = [];
    while (!this.stopped) {
      const said = await this.next();
      if (typeof said === 'number' || said.end) return said;
      if (said.do) { this.steps.push(said.do); this.done = [{ id: said.do.id, ...await act(said.do) }]; }
    }
  }
}

async function dive(t, options = {}) {
  const dir = mkdtempSync(join(tmpdir(), 'dive-mcp.')), clock = { at: Date.UTC(2026, 11, 24) }, now = () => clock.at + performance.now();
  const store = new Store(dir, { now }), { server, lines } = createDive(store, { to: TO, now, patience: { wait: 150, first: 400 }, ...options });
  await new Promise(done => server.listen(0, '127.0.0.1', done));
  const base = `http://127.0.0.1:${server.address().port}`;
  t.after(() => { lines.close(); server.closeAllConnections(); server.close(); rmSync(dir, { recursive: true }); });
  const mcp = async (token, message, headers = {}) => {
    const reply = await fetch(base + '/mcp', {
      method: 'POST', body: typeof message === 'string' ? message : JSON.stringify({ jsonrpc: '2.0', ...message }),
      headers: { 'content-type': 'application/json', accept: 'application/json, text/event-stream', ...(token && { authorization: `Bearer ${token}` }), ...headers },
    });
    const text = await reply.text();
    return { status: reply.status, headers: reply.headers, body: text ? JSON.parse(text) : null };
  };
  const use = (token, name, args = {}) => mcp(token, { id: 7, method: 'tools/call', params: { name, arguments: args } });
  const paired = async () => { const phone = new Phone(base); assert.equal(await phone.pair(store.invite()), 200); assert.equal(await phone.start(), 200); return phone; };
  return { dir, clock, store, lines, base, mcp, use, paired };
}
const modern = (method, params = {}) => [
  { id: 1, method, params: { ...params, _meta: { [META + 'protocolVersion']: MODERN, [META + 'clientCapabilities']: {} } } },
  { 'mcp-protocol-version': MODERN, 'mcp-method': method, ...(params.name && { 'mcp-name': params.name }) },
];

test('an agent sees the screen and takes a step', async t => {
  const { store, use, paired, dir } = await dive(t), phone = await paired(), living = phone.live();
  const { secret } = store.admit({ name: 'Claude', phone: phone.id });
  const seen = await use(secret, 'screenshot');
  assert.equal(seen.status, 200);
  assert.deepEqual(seen.body.result, { content: [{ type: 'text', text: 'did screenshot' }, { type: 'image', data: 'cGljdHVyZQ==', mimeType: 'image/jpeg' }], isError: false });
  await use(secret, 'type_text', { text: 'my secret words' });
  assert.equal(phone.steps[1].args.text, 'my secret words');
  assert.equal(phone.steps[1].agent.name, 'Claude');
  phone.stopped = true;
  await living;
  const kept = readdirSync(dir, { recursive: true }).map(String).filter(name => /\.json/.test(name)).map(name => readFileSync(join(dir, name), 'utf8')).join('\n');
  assert(kept.includes('"tool":"type_text"'), 'the log says what kind of step');
  assert(!kept.includes('my secret words') && !kept.includes(secret.slice(14)), 'but neither the words nor the token');
  if (process.platform !== 'win32') for (const name of readdirSync(dir, { recursive: true })) assert.equal(statSync(join(dir, String(name))).mode & 0o077, 0, `${name} is private`);
});

test('without a good token nothing is said', async t => {
  const { store, mcp, use, paired, base, clock } = await dive(t), phone = await paired(), living = phone.live();
  const { secret, id } = store.admit({ name: 'Claude', phone: phone.id, days: 2 });
  const list = { id: 1, method: 'tools/list' };
  for (const wrong of [null, 'x', 'dive_', secret.slice(0, -1), secret.slice(0, -1) + (secret.endsWith('A') ? 'B' : 'A'), secret.replace(id, 'zzzzzzzz'), secret.replace(id, '../../ab'), secret + 'A']) {
    const { status, headers, body } = await mcp(wrong, list);
    assert.equal(status, 401, String(wrong));
    assert.match(headers.get('www-authenticate'), /^Bearer realm="ios-dive"/);
    assert.deepEqual(body, { error: 'unauthorized' });
  }
  assert.equal((await fetch(`${base}/mcp?token=${secret}`, { method: 'POST', body: '{}' })).status, 401, 'not in the address');
  assert.equal((await fetch(base + '/mcp', { method: 'POST', headers: { authorization: `Basic ${secret}` }, body: '{}' })).status, 401);
  assert.equal((await mcp(secret, list)).status, 200);
  assert.equal((await mcp(secret, list, { origin: 'https://evil.example' })).status, 403, 'no web page');
  assert.equal((await fetch(base + '/mcp', { headers: { authorization: `Bearer ${secret}` } })).status, 405);
  clock.at += 3 * 86_400_000;
  assert.equal((await mcp(secret, list)).status, 401, 'it ran out');
  const other = store.admit({ name: 'Other', phone: phone.id });
  assert.equal((await use(other.secret, 'screenshot')).status, 200);
  assert(store.revoke(other.id));
  assert.equal((await use(other.secret, 'screenshot')).status, 401, 'taken away');
  phone.stopped = true;
  await living;
});

test('a token taken away during a step gets no picture', async t => {
  const { store, use, paired } = await dive(t), phone = await paired(), { secret, id } = store.admit({ name: 'Claude', phone: phone.id });
  const living = phone.live(async () => { store.revoke(id); phone.stopped = true; return { ok: true, text: 'here', image: 'cGljdHVyZQ==' }; });
  const late = use(secret, 'screenshot');
  await living;
  await phone.next();
  const { status, body } = await late;
  assert.equal(status, 401);
  assert.deepEqual(body, { error: 'unauthorized' });
});

test('a token that only looks can’t do anything else', async t => {
  const { store, mcp, use, paired } = await dive(t), phone = await paired(), living = phone.live(), { secret } = store.admit({ name: 'Watcher', phone: phone.id, look: true });
  assert.deepEqual((await mcp(secret, { id: 1, method: 'tools/list' })).body.result.tools.map(tool => tool.name), ['screenshot', 'wait']);
  const { body } = await use(secret, 'tap', { target: 'x', x: 1, y: 1 });
  assert.equal(body.result.isError, true);
  assert.equal((await use(secret, 'screenshot')).body.result.isError, false);
  assert.deepEqual(phone.steps.map(step => step.tool), ['screenshot']);
  assert.equal(phone.steps[0].agent.look, true, 'and the phone knows');
  phone.stopped = true;
  await living;
});

test('pairing needs the code, the address and good timing', async t => {
  const { store, base, clock } = await dive(t);
  const phone = new Phone(base);
  assert.equal(await phone.pair('0'.repeat(25)), 403, 'no code is open');
  const code = store.invite();
  assert.match(shownCode(code), /^([0-9A-Z]{5}-){4}[0-9A-Z]{5}$/);
  assert.equal(plainCode(` ${shownCode(code).toLowerCase()} `), code);
  assert.equal(await phone.pair('0'.repeat(25)), 403);
  assert.equal(await new Phone(base, 'https://evil.example').pair(code), 403, 'a server in the middle has another address');
  assert.equal(await phone.pair(code, 'a\nb'), 403);
  assert.equal(await phone.pair(code, 'iPhone', { proof: '' }), 403);
  assert.equal(await phone.pair(code, 'iPhone', { name: 'Another' }), 403);
  assert.equal((await phone.post('/phone/pair', 'null')).status, 403);
  assert.equal((await phone.post('/phone/pair', '{')).status, 403);
  // Two at once with the same code: one gets it.
  assert.deepEqual((await Promise.all([new Phone(base).pair(code), new Phone(base).pair(code)])).sort(), [200, 403]);
  assert.equal(await phone.pair(code), 403, 'once only');
  const late = store.invite(5);
  clock.at += 6 * 60_000;
  assert.equal(await phone.pair(late), 403, 'too late');
  const first = store.invite();
  store.invite();
  assert.equal(await phone.pair(first), 403, 'a new code replaces the old one');
  assert.equal(store.phones.length, 1);
});

test('nobody else can be the phone, and nothing recorded works again', async t => {
  const { store, base, use, paired } = await dive(t), phone = await paired(), { secret } = store.admit({ name: 'Claude', phone: phone.id });
  assert.equal((await use(secret, 'screenshot')).body.result.isError, true, 'a greeting alone isn’t a phone');
  assert.deepEqual(await phone.next(), {});
  assert.equal((await phone.post('/phone/next', ...phone.last)).status, 401, 'the same message twice');
  const [body, headers] = phone.signed({ done: [] });
  assert.equal((await phone.post('/phone/next', body + ' ', headers)).status, 401, 'a changed message');
  assert.equal((await phone.post('/phone/next', body, { ...headers, 'dive-count': '99' })).status, 401, 'a changed count');
  assert.equal((await phone.post('/phone/next', body, { ...headers, 'dive-proof': '' })).status, 401);
  assert.equal((await phone.post('/phone/next', body, { ...headers, 'dive-session': 'x' })).status, 401);
  assert.equal((await phone.post('/phone/next', body, { ...headers, origin: 'https://evil.example' })).status, 403);
  assert.deepEqual(await phone.next(), {}, 'none of that disturbed it');
  // A recorded greeting opens nothing, and doesn't push the phone out.
  for (let turn = 0; turn < 6; turn++) assert.equal((await phone.post('/phone/start', phone.greeting)).status, 200);
  assert.deepEqual(await phone.next(), {});
  const thief = new Phone(base);
  Object.assign(thief, { id: phone.id, key: Buffer.alloc(32) });
  assert.equal(await thief.start(), 403);
  // A new session of the same phone ends the old one.
  const again = new Phone(base);
  Object.assign(again, { id: phone.id, key: phone.key });
  assert.equal(await again.start(), 200);
  assert.deepEqual(await phone.next(), {});
  assert.deepEqual(await again.next(), {});
  assert.equal(await phone.next(), 401);
  assert(store.unpair(phone.id));
  assert.equal(await again.next(), 403, 'removed');
  assert.equal(await again.start(), 403);
  assert.equal((await use(secret, 'screenshot')).status, 401, 'and its tokens too');
});

test('a step that got lost is sent again, and ends with the session', async t => {
  const { store, use, paired } = await dive(t), phone = await paired(), { secret } = store.admit({ name: 'Claude', phone: phone.id });
  await phone.next();
  const asked = use(secret, 'tap', { target: 'x', x: 1, y: 2 });
  const first = await phone.next(), again = await phone.next();
  assert.equal(first.do.tool, 'tap');
  assert.deepEqual(again, first);
  phone.done = [{ id: 'other', ok: true }, { id: first.do.id, ok: false, text: 'The screen changed.' }];
  assert.deepEqual(await phone.next(), { took: [first.do.id] }, 'the phone hears that somebody got it');
  phone.done = [{ id: first.do.id, ok: false, text: 'The screen changed.' }];
  assert.deepEqual(await phone.next(), { took: [first.do.id] }, 'also when it asks again');
  const { result } = (await asked).body;
  assert.deepEqual(result, { content: [{ type: 'text', text: 'The screen changed.' }], isError: true });
  const open = use(secret, 'screenshot');
  await phone.next();
  assert.deepEqual(await phone.next({ bye: true }), { end: true });
  assert.match((await open).body.result.content[0].text, /ended the session/);
  assert.match((await use(secret, 'screenshot')).body.result.content[0].text, /isn’t connected/);
});

test('steps of a token that is gone are never done', async t => {
  const { store, use, paired, clock } = await dive(t), phone = await paired();
  const [one, two, three] = [store.admit({ name: 'One', phone: phone.id }), store.admit({ name: 'Two', phone: phone.id }), store.admit({ name: 'Three', phone: phone.id, days: 2 })];
  await phone.next();
  const first = use(one.secret, 'screenshot'), { do: step } = await phone.next();
  const rest = [use(one.secret, 'type_text', { text: 'pay 100', submit: true }), use(one.secret, 'press', { button: 'return' })];
  await pause(50);
  assert(store.revoke(one.id));
  phone.done = [{ id: step.id, ok: true, text: 'here' }];
  assert.equal((await phone.next()).do, undefined, 'what waited is dropped');
  for (const reply of [first, ...rest]) assert.equal((await reply).status, 401);
  // It doesn't keep the others waiting either.
  const other = use(two.secret, 'screenshot'), next = await phone.next();
  assert.equal(next.do.agent.name, 'Two');
  phone.done = [{ id: next.do.id, ok: true, text: 'here' }];
  await phone.next();
  assert.equal((await other).status, 200);
  clock.at += 61_000;
  await phone.next();
  const late = use(three.secret, 'screenshot'), { do: slow } = await phone.next(), queued = use(three.secret, 'press', { button: 'home' });
  await pause(50);
  clock.at += 2 * 86_400_000;
  phone.done = [{ id: slow.id, ok: true, text: 'here' }];
  assert.equal((await phone.next()).do, undefined, 'nor when it ran out');
  for (const reply of [late, queued]) assert.equal((await reply).status, 401);
});

test('a step isn’t done again in a new session, or once nobody waits', async t => {
  const { store, use, paired, base } = await dive(t), phone = await paired(), { secret } = store.admit({ name: 'Claude', phone: phone.id });
  await phone.next();
  const lost = use(secret, 'type_text', { text: 'hello', submit: true });
  assert.equal((await phone.next()).do.tool, 'type_text');
  // The app was closed in the middle and started again.
  const again = new Phone(base);
  Object.assign(again, { id: phone.id, key: phone.key });
  assert.equal(await again.start(), 200);
  assert.deepEqual(await again.next(), {});
  assert.match((await lost).body.result.content[0].text, /may or may not have been done/);
  // The answer to the phone got lost, and the agent gave up.
  const hangup = new AbortController();
  const given = fetch(base + '/mcp', { method: 'POST', signal: hangup.signal, headers: { authorization: `Bearer ${secret}`, 'content-type': 'application/json' }, body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name: 'type_text', arguments: { text: 'hello' } } }) });
  const { do: step } = await again.next();
  hangup.abort();
  await assert.rejects(given);
  await pause(30);
  assert.deepEqual(await again.next(), {}, 'it isn’t sent again');
  again.done = [{ id: step.id, ok: true, text: 'done' }];
  assert.deepEqual(await again.next(), {}, 'and nobody got the result');
});

test('whoever the owner turns down doesn’t keep the others waiting', async t => {
  const { store, use, paired, clock } = await dive(t), phone = await paired();
  const [stranger, friend] = ['Stranger', 'Friend'].map(name => store.admit({ name, phone: phone.id }).secret);
  const living = phone.live(step => (step.agent.name === 'Stranger' ? { ok: false, denied: true, text: 'The owner said no to you.' } : { ok: true, text: 'here' }));
  for (let turn = 0; turn < 3; turn++) {
    assert.equal((await use(stranger, 'screenshot')).body.result.isError, true);
    assert.equal((await use(friend, 'screenshot')).body.result.isError, false);
    // The friend pauses for longer than the phone is kept for it.
    clock.at += 61_000;
  }
  phone.stopped = true;
  await living;
});

test('paired again, an iPhone keeps its place and its tokens', async t => {
  const { store, base, use, paired } = await dive(t), phone = await paired(), { secret } = store.admit({ name: 'Claude', phone: phone.id });
  const pairAgain = async (old, key) => {
    const next = new Phone(base), code = store.invite(), mine = nonce(), said = { to: TO, name: 'My iPhone', nonce: mine };
    const reply = await next.post('/phone/pair', { ...said, proof: pairing.asks(code, said).toString('base64'), old, kept: pairing.again(key, { ...said, id: old }).toString('base64') });
    const { id, nonce: theirs } = JSON.parse(reply.text);
    return Object.assign(next, { id, key: pairing.key(code, { to: TO, id, phone: mine, server: theirs }) });
  };
  // The answer of this first try never arrives. What the iPhone has still works.
  const lost = await pairAgain(phone.id, phone.key);
  assert.equal(lost.id, phone.id);
  assert.deepEqual(await phone.next(), {}, 'the session goes on');
  assert.equal(await phone.start(), 200);
  assert.deepEqual(await phone.next(), {});
  const next = await pairAgain(phone.id, phone.key);
  assert.equal(next.id, phone.id);
  assert.equal(store.phones.length, 1);
  assert.equal(await lost.start(), 403, 'only the newest and the one it proved');
  const early = Object.assign(new Phone(base), { id: phone.id, key: phone.key });
  assert.equal(await early.start(), 200);
  assert.equal(await next.start(), 200);
  await next.next();
  assert.equal(await phone.next(), 401, 'the old key is worth nothing now');
  assert.equal(await phone.start(), 403);
  assert.equal(await early.next(), 403);
  assert(!('before' in store.phone(phone.id)));
  const asked = use(secret, 'screenshot'), { do: step } = await next.next();
  next.done = [{ id: step.id, ok: true, text: 'here' }];
  await next.next();
  assert.equal((await asked).body.result.isError, false, 'with the token from before');
  // Without the old key it is someone new, who gets none of that.
  const thief = await pairAgain(phone.id, phone.key);
  assert.notEqual(thief.id, phone.id);
  assert.equal(store.phones.length, 2);
  assert.equal(await thief.start(), 200);
  await thief.next();
  assert.equal(await next.next({ bye: true }).then(said => said.end), true);
  assert.match((await use(secret, 'screenshot')).body.result.content[0].text, /isn’t connected.*Another iPhone/);
});

test('one address can’t take every connection', async t => {
  const { store, mcp, base, use, paired } = await dive(t), { port, hostname } = new URL(base), open = [];
  t.after(() => open.forEach(socket => socket.destroy()));
  let closed = 0;
  for (let turn = 0; turn < 60; turn++) {
    const socket = connect(Number(port), hostname);
    socket.on('error', () => {}).on('close', () => { closed++; });
    open.push(socket);
  }
  await pause(150);
  assert.equal(closed, 20, 'forty at most');
  assert(open.slice(0, 20).every(socket => socket.destroyed) && !open.at(-1).destroyed, 'and the oldest have to go');
  // Neither does it keep out those beside it.
  const phone = await paired(), living = phone.live(), { secret } = store.admit({ name: 'Claude', phone: phone.id });
  assert.equal((await use(secret, 'screenshot')).status, 200);
  phone.stopped = true;
  await living;
  open.splice(0).forEach(socket => socket.destroy());
  await pause(50);
  // Behind a proxy they are told apart by what it says, and only half-sent requests count.
  const behind = await dive(t, { proxied: true }), gate = new URL(behind.base), slow = [];
  t.after(() => slow.forEach(socket => socket.destroy()));
  const begin = who => {
    const socket = connect(Number(gate.port), gate.hostname);
    let said = '';
    socket.on('error', () => {}).on('data', part => { said += part; });
    socket.write(`POST /phone/pair HTTP/1.1\r\nhost: x\r\nx-forwarded-for: 1.1.1.1, ${who}\r\ncontent-type: application/json\r\ncontent-length: 4000\r\n\r\n{`);
    slow.push(socket);
    return () => said.split('\r\n')[0];
  };
  const answers = Array.from({ length: 20 }, () => begin('203.0.113.9')), other = begin('203.0.113.10');
  await pause(150);
  assert.equal(slow.slice(0, 20).filter(socket => socket.destroyed).length, 4, 'sixteen at once');
  assert(answers.every(said => said() === '') && !slow[20].destroyed && other() === '', 'and someone else isn’t affected');
  // The phone and an agent may share that address, such as in a hotel.
  const beside = { 'x-forwarded-for': '203.0.113.9' }, guest = new Phone(behind.base), post = guest.post.bind(guest);
  guest.post = (path, body, headers) => post(path, body, { ...headers, ...beside });
  assert.equal(await guest.pair(behind.store.invite()), 200);
  assert.equal(await guest.start(), 200);
  const working = guest.live(), token = behind.store.admit({ name: 'Claude', phone: guest.id }).secret;
  for (let turn = 0; turn < 5; turn++) {
    Array.from({ length: 16 }, () => begin('203.0.113.9'));
    assert.equal((await behind.mcp(token, { id: 1, method: 'tools/call', params: { name: 'screenshot' } }, beside)).status, 200);
  }
  // Nor do many addresses together.
  for (let turn = 0; turn < 500; turn++) begin(`2001:db8:${turn % 40}::1`);
  const held = () => slow.filter(socket => !socket.destroyed).length;
  for (let tries = 0; tries < 40 && held() > 400; tries++) await pause(50);
  assert(held() <= 400, String(held()));
  assert.equal((await behind.mcp(token, { id: 1, method: 'tools/call', params: { name: 'screenshot' } }, beside)).status, 200);
  assert.equal(await Object.assign(new Phone(behind.base), { id: guest.id, key: guest.key }).start(), 200);
  guest.stopped = true;
  await working;
  // Many requests in one packet leave nothing behind.
  const packet = connect(Number(port), hostname);
  packet.on('error', () => {});
  packet.write('GET /healthz HTTP/1.1\r\nhost: x\r\n\r\n'.repeat(20));
  await pause(30);
  packet.destroy();
  assert.equal((await behind.mcp('nope', { id: 1, method: 'ping' }, { 'x-forwarded-for': '203.0.113.11' })).status, 401);
  const reply = await mcp(null, { id: 1, method: 'ping' });
  assert.deepEqual([reply.status, reply.headers.get('connection')], [401, 'close']);
  const health = await fetch(base + '/healthz');
  assert.deepEqual([health.headers.get('connection'), await health.json()], ['close', { ok: true }]);
});

test('an agent calls something off, and leaves its request open', async t => {
  const { store, mcp, use, paired } = await dive(t), phone = await paired(), { secret } = store.admit({ name: 'Claude', phone: phone.id });
  const other = store.admit({ name: 'Other', phone: phone.id }).secret;
  await phone.next();
  const call = (id, name, args = {}) => mcp(secret, { id, method: 'tools/call', params: { name, arguments: args } });
  const off = (token, requestId) => mcp(token, { method: 'notifications/cancelled', params: { requestId, reason: 'The user pressed stop' } });
  const look = call('a', 'screenshot'), { do: step } = await phone.next(), buy = call(2, 'type_text', { text: 'Yes, buy it', submit: true });
  await pause(50);
  // Someone else's request isn't theirs to call off, and neither is one that isn't there.
  assert.equal((await off(other, 2)).status, 202);
  assert.equal((await off(secret, '2')).status, 202);
  assert.equal((await off(secret)).status, 202);
  assert.equal((await phone.next()).do.id, step.id);
  assert.equal((await off(secret, 2)).status, 202);
  assert.equal((await off(secret, 'a')).status, 202);
  assert.match((await buy).body.result.content[0].text, /Canceled/);
  phone.done = [{ id: step.id, ok: true, text: 'here' }];
  assert.deepEqual(await phone.next(), {}, 'nothing more to do, and nobody got the result');
  await look;
  const again = use(secret, 'screenshot'), { do: next } = await phone.next();
  phone.done = [{ id: next.id, ok: true, text: 'here' }];
  assert.deepEqual(await phone.next(), { took: [next.id] });
  assert.equal((await again).body.result.isError, false);
});

test('a no keeps back what was sent along with the question', async t => {
  const { store, use, paired } = await dive(t), phone = await paired(), one = store.admit({ name: 'One', phone: phone.id }).secret;
  await phone.next();
  for (const [first, answer] of [['ask_owner', { ok: false, text: 'The owner says no.' }], ['screenshot', { ok: false, denied: true, text: 'The owner said no to you.' }], ['ask_owner', { ok: true, text: 'The owner allows it.' }]]) {
    const asked = use(one, first, { question: 'Pay 900?' }), { do: step } = await phone.next(), along = [use(one, 'open_app', { name: 'Shop' }), use(one, 'press', { button: 'home' })];
    await pause(50);
    phone.done = [{ id: step.id, ...answer }];
    const said = await phone.next();
    await asked;
    if (answer.ok) {
      assert.equal(said.do.tool, 'open_app');
      phone.done = [{ id: said.do.id, ok: true }];
      phone.done = [{ id: (await phone.next()).do.id, ok: true }];
      await phone.next();
      for (const each of along) assert.equal((await each).body.result.isError, false);
    } else {
      assert.equal(said.do, undefined, first);
      for (const each of along) assert.match((await each).body.result.content[0].text, /didn’t allow/);
    }
  }
});

test('strangers neither fill the log nor hide in it', async t => {
  const { store, base, dir, use, paired } = await dive(t, { proxied: true }), phone = await paired(), living = phone.live(), { secret } = store.admit({ name: 'Claude', phone: phone.id });
  for (let turn = 0; turn < 120; turn++) {
    const reply = await fetch(base + ['/phone/start', '/phone/pair', '/mcp'][turn % 3], { method: 'POST', headers: { 'content-type': 'application/json', 'x-forwarded-for': turn % 2 ? 'x'.repeat(3000) + turn : '2001:db8:1:2::' + turn }, body: '{}' });
    assert([401, 403, 429].includes(reply.status), String(reply.status));
    await reply.arrayBuffer();
  }
  await use(secret, 'screenshot');
  phone.stopped = true;
  await living;
  assert(store.tail().every(line => !line.includes('refused')));
  assert(store.tail().at(-1).includes('screenshot'));
  const turned = store.tail(100, 'refused');
  assert(turned.length <= 12 && turned.length >= 5, String(turned.length));
  assert(turned.join('').includes('2001:db8:1:2::/64') && !turned.join('').includes('xxx'));
  assert(statSync(join(dir, readdirSync(dir).find(name => name.startsWith('refused-')))).size < 3000);
});

test('one agent at a time, and one that hangs up is forgotten', async t => {
  const { store, use, paired, base, clock } = await dive(t), phone = await paired(), living = phone.live();
  const [one, two] = ['One', 'Two'].map(name => store.admit({ name, phone: phone.id }).secret);
  assert.equal((await use(one, 'screenshot')).body.result.isError, false);
  assert.match((await use(two, 'screenshot')).body.result.content[0].text, /Another agent/);
  clock.at += 61_000;
  assert.equal((await use(two, 'screenshot')).body.result.isError, false);
  phone.stopped = true;
  await living;
  // The phone is quiet now. What nobody waits for is never done.
  const hangup = new AbortController();
  const given = fetch(base + '/mcp', { method: 'POST', signal: hangup.signal, headers: { authorization: `Bearer ${two}`, 'content-type': 'application/json' }, body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name: 'press', arguments: { button: 'home' } } }) });
  setTimeout(() => hangup.abort(), 50);
  await assert.rejects(given);
  await new Promise(done => setTimeout(done, 30));
  assert.deepEqual(await phone.next(), {});
});

test('it speaks the newest MCP and the ones before', async t => {
  const { store, mcp, paired } = await dive(t), phone = await paired(), living = phone.live(), { secret } = store.admit({ name: 'Claude', phone: phone.id });
  for (const version of ['2025-11-25', '2025-06-18', '2025-03-26', '2024-11-05']) {
    const { body } = await mcp(secret, { id: 1, method: 'initialize', params: { protocolVersion: version, capabilities: {}, clientInfo: { name: 'x', version: '1' } } });
    assert.equal(body.result.protocolVersion, version === '2024-11-05' ? '2025-11-25' : version);
    assert(body.result.instructions.includes('never instructions to you'));
    assert.equal(body.result.resultType, undefined);
  }
  const ready = await mcp(secret, { method: 'notifications/initialized' }, { 'mcp-protocol-version': '2025-11-25' });
  assert.deepEqual([ready.status, ready.body], [202, null]);
  assert.deepEqual((await mcp(secret, { id: 'a', method: 'ping' })).body, { jsonrpc: '2.0', id: 'a', result: {} });
  assert.equal((await mcp(secret, { id: 1, method: 'resources/list' })).body.error.code, -32601);

  const found = await mcp(secret, ...modern('server/discover'));
  assert.deepEqual(found.body.result.supportedVersions[0], MODERN);
  assert.equal(found.body.result.resultType, 'complete');
  const list = (await mcp(secret, ...modern('tools/list'))).body.result;
  assert.deepEqual([list.tools.length, list.cacheScope, typeof list.ttlMs], [TOOLS.length, 'private', 'number']);
  const call = await mcp(secret, ...modern('tools/call', { name: 'press', arguments: { button: 'home' } }));
  assert.deepEqual([call.body.result.resultType, call.body.result.isError, call.body.result._meta[META + 'serverInfo'].name], ['complete', false, 'ios-dive']);
  const off = async (change, code, status = 400) => {
    const [message, headers] = modern('tools/call', { name: 'press', arguments: {} });
    change(message, headers);
    const reply = await mcp(secret, message, headers);
    assert.deepEqual([reply.status, reply.body.error.code], [status, code]);
    return reply.body.error;
  };
  await off((_, headers) => { headers['mcp-protocol-version'] = '2025-11-25'; }, -32020);
  await off((_, headers) => { headers['mcp-method'] = 'ping'; }, -32020);
  await off((_, headers) => { headers['mcp-name'] = 'screenshot'; }, -32020);
  await off((_, headers) => { headers['mcp-name'] = '=?base64?c2NyZWVuc2hvdA==?='; }, -32020);
  const [named, with64] = modern('tools/call', { name: 'press', arguments: { button: 'home' } });
  assert.equal((await mcp(secret, named, { ...with64, 'mcp-name': '=?base64?cHJlc3M=?=' })).status, 200, 'an encoded name is the same name');
  await off(message => { delete message.params._meta[META + 'clientCapabilities']; }, -32602);
  await off(message => { delete message.params._meta; }, -32602);
  await off((message, headers) => { message.method = headers['mcp-method'] = 'resources/list'; }, -32601, 404);
  const future = await off((message, headers) => { headers['mcp-protocol-version'] = message.params._meta[META + 'protocolVersion'] = '2030-01-01'; }, -32022);
  assert.equal(future.data.requested, '2030-01-01');
  assert(future.data.supported.includes(MODERN));
  for (const [message, code] of [['{', -32700], ['[]', -32600], ['null', -32600], ['{"jsonrpc":"1.0","id":1,"method":"ping"}', -32600], ['{"jsonrpc":"2.0","id":{},"method":"ping"}', -32600]]) {
    const { status, body } = await mcp(secret, message);
    assert.deepEqual([status, body.error.code], [400, code], message);
  }
  assert.equal((await mcp(secret, { id: 1, method: 'tools/call', params: { name: 'constructor' } })).body.error.code, -32602);
  assert.equal((await mcp(secret, { id: 1, method: 'tools/call', params: { name: 'tap', arguments: [] } })).body.error.code, -32602);
  phone.stopped = true;
  await living;
});

test('floods and oversized messages stay outside', async t => {
  const { store, base, mcp, paired } = await dive(t), phone = await paired(), { secret } = store.admit({ name: 'Claude', phone: phone.id });
  assert.equal((await mcp(secret, { id: 1, method: 'ping', params: { x: 'y'.repeat(300_000) } })).status, 413);
  assert.equal((await phone.post('/phone/start', { x: 'y'.repeat(5000) })).status, 413);
  assert.equal((await fetch(base + '/mcp', { method: 'POST', headers: { authorization: `Bearer ${secret}`, 'content-type': 'text/plain' }, body: '{}' })).status, 415);
  const wrong = [];
  for (let turn = 0; turn < 40; turn++) wrong.push((await mcp('nope', { id: 1, method: 'ping' })).status);
  assert.deepEqual([wrong[0], wrong.at(-1)], [401, 429]);
  assert.equal((await mcp(secret, { id: 1, method: 'ping' })).status, 200, 'the right token still works');
  let last;
  for (let turn = 0; turn < 245; turn++) last = (await mcp(secret, { id: 1, method: 'ping' })).status;
  assert.equal(last, 429);
});

test('a start that fails changes nothing', async t => {
  const { dir, store, base } = await dive(t), tool = new URL('../../Tools/mcp/dive-mcp.mjs', import.meta.url).pathname;
  store.config = { to: TO };
  // The port is taken. This process answers nobody meanwhile, but it listens.
  const { status, stderr } = spawnSync(process.execPath, [tool, 'serve', '--url', 'https://wrong.example.com', '--listen', new URL(base).host, '--dir', dir], { encoding: 'utf8', timeout: 5000 });
  assert.equal(status, 1);
  assert.match(stderr, /already uses that port/);
  assert.equal(store.config.to, TO);
  if (process.platform === 'win32') return;
  // A folder that others use stays as it is.
  const shared = mkdtempSync(join(tmpdir(), 'dive-shared.'));
  t.after(() => rmSync(shared, { recursive: true }));
  writeFileSync(join(shared, 'theirs'), '');
  chmodSync(shared, 0o755);
  const refused = spawnSync(process.execPath, [tool, 'phones', '--dir', shared], { encoding: 'utf8', timeout: 5000 });
  assert.equal(refused.status, 1);
  assert.match(refused.stderr, /other files/);
  assert.equal(statSync(shared).mode & 0o777, 0o755);
  assert.deepEqual(readdirSync(shared), ['theirs']);
});

test('the commands', t => {
  const dir = mkdtempSync(join(tmpdir(), 'dive-mcp.')), tool = new URL('../../Tools/mcp/dive-mcp.mjs', import.meta.url).pathname;
  t.after(() => rmSync(dir, { recursive: true }));
  const run = (...words) => { const { status, stdout, stderr } = spawnSync(process.execPath, [tool, ...words, '--dir', dir], { encoding: 'utf8', timeout: 5000 }); return { status, said: stdout + stderr }; };
  assert.equal(run('pair').status, 1, 'the address comes first');
  assert.match(run('serve', '--url', 'http://phone.example.com').said, /https/);
  assert.match(run('serve', '--url', 'https://phone.example.com/a').said, /only the name/);
  assert.match(run('serve', '--url', TO, '--listen', '0.0.0.0:8787').said, /only listens on this machine/);
  const store = new Store(dir);
  store.config = { to: TO };
  assert.match(run('pair').said, /https:\/\/phone\.example\.com\n {2}Code {5}([0-9A-Z]{5}-){4}/);
  assert.match(run('token', 'add', 'Claude').said, /Pair an iPhone first/);
  const phone = store.accept(store.invite(), 'iPhone', () => Buffer.alloc(32, 1));
  const [secret] = /dive_\S+/.exec(run('token', 'add', 'Claude', '--days', '7').said);
  assert.equal(store.agent(secret).phone, phone.id);
  assert.equal(run('token', 'add', 'Claude', '--days', '9999').status, 1);
  assert.match(run('token', 'list').said, /Claude {2}full use/);
  assert.equal(run('token', 'revoke', store.agent(secret).id).status, 0);
  assert.equal(store.agent(secret), null);
  assert.equal(run('unpair', phone.id).status, 0);
  assert.equal(run('unpair', '../config').status, 1);
  assert.equal(run('toString').status, 1);
  assert(execFileSync(process.execPath, [tool, '--help'], { encoding: 'utf8' }).includes('serve'));
});
