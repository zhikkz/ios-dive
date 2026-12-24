// The MCP mode from end to end: agents that speak MCP, the real server and the
// phone's real session, built by Tests/Flight/Agent.sh. This plays the owner too.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { createInterface } from 'node:readline';
import { createDive } from '../../Tools/mcp/server.mjs';
import { shownCode } from '../../Tools/mcp/proof.mjs';
import { Store } from '../../Tools/mcp/store.mjs';

const program = process.argv[2], dir = mkdtempSync(join(tmpdir(), 'dive-phone.'));
const pause = ms => new Promise(done => setTimeout(done, ms));
let dive, port = 0;
const store = new Store(dir), serve = async () => {
  const to = () => `http://127.0.0.1:${port}`;
  if (!port) { // the address has to be known first, because both sides sign it
    const { createServer } = await import('node:net'), probe = createServer();
    await new Promise(done => probe.listen(0, '127.0.0.1', done));
    port = probe.address().port;
    await new Promise(done => probe.close(done));
  }
  dive = createDive(store, { to: to(), patience: { wait: 300, first: 1500 } });
  await new Promise(done => dive.server.listen(port, '127.0.0.1', done));
};
const halt = () => new Promise(done => { dive.lines.close(); dive.server.closeAllConnections(); dive.server.close(done); });
await serve();

const phone = spawn(program, [`http://127.0.0.1:${port}`, shownCode(store.invite())], { cwd: dirname(program), stdio: ['pipe', 'pipe', 'inherit'] });
const events = [], waiting = new Set();
createInterface({ input: phone.stdout }).on('line', line => { events.push(JSON.parse(line)); for (const look of waiting) look(); });
const over = new Promise(done => phone.on('exit', (code, signal) => done(code ?? signal)));
over.then(code => { if (code) { console.error(`the phone ended with ${code}`); process.exit(1); } });
let read = 0;
/// The next event of a kind. What came before it is skipped.
const heard = async (kind, words) => {
  const end = Date.now() + 8000;
  for (;;) {
    const at = events.findIndex((event, index) => index >= read && event.kind === kind && (words === undefined || event.words.includes(words)));
    if (at >= 0) { read = at + 1; return events[at].words; }
    if (Date.now() > end) throw new Error(`never heard ${kind} ${words ?? ''}: ${JSON.stringify(events.slice(read))}`);
    await new Promise(done => { const look = () => { waiting.delete(look); done(); }; waiting.add(look); setTimeout(look, 200); });
  }
};
const count = kind => events.filter(event => event.kind === kind).length;
const owner = async words => { phone.stdin.write(words + '\n'); await heard('ok', words); };
const agent = secret => async (name, args = {}) => {
  const reply = await fetch(`http://127.0.0.1:${port}/mcp`, {
    method: 'POST', headers: { 'content-type': 'application/json', accept: 'application/json, text/event-stream', authorization: `Bearer ${secret}` },
    body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name, arguments: args } }),
  });
  const { result, error } = await reply.json();
  assert(result, JSON.stringify(error));
  return { ok: !result.isError, text: result.content[0].text, image: result.content[1]?.data };
};
const scenes = [];
const scene = (name, play) => scenes.push([name, play]);

let id, one, two, looker;
scene('nobody gets in before the owner says yes', async () => {
  await heard('connected');
  [{ id }] = store.phones;
  one = agent(store.admit({ name: 'Claude', phone: id }).secret);
  let reply = one('screenshot');
  assert.equal(await heard('ask'), '“Claude” wants to see and use this iPhone through your server.');
  assert.deepEqual([(await reply).ok, (await reply).image], [false, undefined], 'no answer is a no for now');
  assert.match((await reply).text, /hasn't answered yet/);
  reply = one('tap', { x: 100, y: 100 });
  await heard('ask');
  assert.equal(count('gesture'), 0);
  await owner('yes');
  await heard('kept', 'Claude true');
  await heard('said', '“Claude” is using your iPhone now.');
  assert.match((await reply).text, /There is no picture of the screen yet|isn't one|picture/);
  assert.equal(count('gesture'), 0, 'a tap needs a picture that this agent has seen');
});
scene('steps, with the next picture each time', async () => {
  const seen = await one('screenshot');
  assert(seen.ok && seen.image, seen.text);
  assert.match(seen.text, /^The screen now, \d+ by \d+ pixels\.$/);
  const [wide, tall] = seen.text.match(/\d+/g).map(Number);
  const tap = await one('tap', { x: wide / 2, y: tall / 4 });
  assert(tap.ok && tap.image, tap.text);
  assert.match(await heard('gesture'), /^tap\(0\.5\d*, 0\.2[45]/, 'in the measure of the picture');
  assert.match(tap.text, /^Done\. The screen now/);
  assert((await one('type_text', { text: '你好' })).ok);
  await heard('gesture', '你好');
  assert((await one('open_app', { name: 'Settings' })).ok);
  await heard('gesture', 'open');
  assert(!(await one('tap', { x: wide * 3, y: 5 })).ok, 'not beside the screen');
  assert((await one('wait', { seconds: 0.3 })).ok);
});
scene('the screen changed under the tap', async () => {
  await one('screenshot');
  const before = count('gesture');
  await owner('page');
  await pause(60);
  const tap = await one('tap', { x: 20, y: 20 });
  if (!tap.ok) { assert.match(tap.text, /screen changed/i); assert.equal(count('gesture'), before); assert(tap.image, 'with the new screen'); }
});
scene('questions and messages', async () => {
  const yes = one('ask_owner', { question: 'Buy two tickets?' });
  await heard('ask', 'Buy two tickets?');
  await owner('yes');
  assert.deepEqual(await yes, { ok: true, text: 'The owner allows it.', image: undefined });
  const no = one('ask_owner', { question: 'Send it?' });
  await heard('ask', 'Send it?');
  await owner('no');
  assert.equal((await no).ok, false);
  assert.match((await one('ask_owner', { question: 'Anyone there?' })).text, /didn't answer/);
  assert((await one('tell_owner', { text: 'All done.' })).ok);
  await heard('said', 'All done.');
  await owner('write 先别付款');
  assert.match((await one('screenshot')).text, /The owner writes: 先别付款$/);
  assert.doesNotMatch((await one('screenshot')).text, /先别付款/);
});
scene('someone who may only look', async () => {
  const { secret, id: token } = store.admit({ name: 'Watcher', phone: id, look: true });
  looker = agent(secret);
  assert.match((await looker('screenshot')).text, /Another agent/);
  store.revoke(token);
  dive.lines.patience.idle = 0;
  assert((await one('screenshot')).ok);
  looker = agent(store.admit({ name: 'Watcher', phone: id, look: true }).secret);
  const reply = looker('screenshot');
  assert.equal(await heard('ask'), '“Watcher” wants to see your screen through your server.');
  await owner('yes');
  assert((await reply).image);
  await heard('kept', 'Claude true, Watcher false');
});
scene('a no stays a no', async () => {
  two = agent(store.admit({ name: 'Stranger', phone: id }).secret);
  const reply = two('screenshot');
  await heard('ask', 'Stranger');
  await owner('no');
  assert.match((await reply).text, /said no to you/);
  const asked = count('ask');
  assert.match((await two('tap', { x: 1, y: 1 })).text, /said no to you/);
  assert.equal(count('ask'), asked, 'and nobody asks again');
});
scene('not while the owner is in iOS Dive', async () => {
  await owner('away');
  const before = count('gesture'), reply = one('press', { button: 'home' });
  await owner('back');
  assert((await reply).ok, 'a moment is waited for');
  assert.equal(count('gesture'), before + 1);
});
scene('a lost answer does nothing twice', async () => {
  await one('screenshot');
  const before = count('gesture');
  await owner('harm lose');
  assert((await one('press', { button: 'home' })).ok);
  assert.equal(count('gesture'), before + 1);
  assert((await one('press', { button: 'home' })).ok);
  assert.equal(count('gesture'), before + 2);
});
scene('the server starts again', async () => {
  await halt();
  await serve();
  dive.lines.patience.idle = 0;
  await pause(1200);
  assert((await one('screenshot')).image);
});
scene('a changed answer ends it', async () => {
  const before = count('gesture');
  await owner('harm change');
  phone.stdin.write('ended\n');
  assert.match(await heard('ended'), /didn’t come from the server you paired with/);
  await heard('ok', 'ended');
  assert.equal(count('gesture'), before);
  await owner('stop');
});
scene('the owner ends it, and starts it again', async () => {
  await owner('again');
  await heard('connected');
  let seen; // the first look can be a moment too early
  for (let tries = 0; !seen?.image && tries < 20; tries++) { await pause(50); seen = await one('screenshot'); }
  assert(seen.image, seen.text);
  assert.equal(events.slice(read).filter(event => event.kind === 'ask').length, 0, 'who was allowed still is');
  await owner('stop');
  assert.match((await one('screenshot')).text, /isn’t connected|ended the session/);
  phone.stdin.write('ended\n');
  assert.equal(await heard('ended'), '');
  await heard('ok', 'ended');
});
scene('an iPhone that was removed stays out', async () => {
  await owner('again');
  await heard('connected');
  store.unpair(id);
  phone.stdin.write('ended\n');
  assert.match(await heard('ended'), /doesn’t know this iPhone/);
  await heard('ok', 'ended');
});

for (const [name, play] of scenes) {
  try { await play(); } catch (error) { console.error(`✖ ${name}`); phone.kill(); throw error; }
}
phone.stdin.end();
assert.equal(await over, 0);
await halt();
rmSync(dir, { recursive: true });
console.log(`Passed ${scenes.length} scenes of an agent, the server and the phone: ${scenes.map(([name]) => name).join(', ')}`);
process.exit(0);
