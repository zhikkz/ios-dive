// The MCP mode from end to end: agents that speak MCP, the real server and the
// phone's real session, built by Tests/Flight/Agent.sh. This plays the owner too.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { createInterface } from 'node:readline';
import { createDive } from '../../Tools/mcp/server.mjs';
import { nonce, session, shownCode } from '../../Tools/mcp/proof.mjs';
import { Store } from '../../Tools/mcp/store.mjs';
import { TOOLS } from '../../Tools/mcp/tools.mjs';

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
/// The phone has said hello, but it only counts once it asks for its first step.
const online = async () => {
  for (const end = Date.now() + 8000; !dive.lines.online(store.phones[0].id); await pause(20)) if (Date.now() > end) throw new Error('the phone never came');
};
const count = kind => events.filter(event => event.kind === kind).length;
const owner = async words => { phone.stdin.write(words + '\n'); await heard('ok', words); };
/// An agent that names the newest picture it got, unless the scene names another.
const agent = secret => {
 const use = async (name, args = {}, signal) => {
  if (PICTURES.has(name) && !(name === 'press' && args.button === 'home')) args = { picture: use.newest, ...args };
  const reply = await fetch(`http://127.0.0.1:${port}/mcp`, {
    method: 'POST', signal, headers: { 'content-type': 'application/json', accept: 'application/json, text/event-stream', authorization: `Bearer ${secret}` },
    body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name, arguments: args } }),
  });
  const { result, error } = await reply.json();
  assert(result, JSON.stringify(error));
  const text = result.content[0].text;
  use.newest = Number(/This is picture (\d+)\./.exec(text)?.[1] ?? use.newest);
  return { ok: !result.isError, text, image: result.content[1]?.data };
 };
 return use;
};
const PICTURES = new Set(TOOLS.filter(tool => tool.inputSchema.properties.picture).map(tool => tool.name));
const scenes = [];
const scene = (name, play) => scenes.push([name, play]);

let id, one, two, looker;
scene('nobody gets in before the owner says yes', async () => {
  await heard('connected');
  await online();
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
  assert.match((await reply).text, /Look at the screen first/);
  assert.equal(count('gesture'), 0, 'a tap needs a picture that this agent has seen');
});
scene('steps, with the next picture each time', async () => {
  const seen = await one('screenshot');
  assert(seen.ok && seen.image, seen.text);
  assert.match(seen.text, /^The screen now, \d+ by \d+ pixels\. This is picture \d+\.$/);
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
  let tap = await one('tap', { x: 20, y: 20 });
  assert(!tap.ok && tap.image, 'with the new screen');
  assert.match(tap.text, /screen changed/i);
  assert.equal(count('gesture'), before);
  // A film moves all the time, so the same tap isn't held up twice.
  await owner('page');
  assert((await one('tap', { x: 24, y: 20 })).ok);
  // That excuse is only for the next tap, and only for that spot.
  for (const between of [['tap', { x: 900, y: 900 }], ['scroll', { direction: 'down', amount: 'half' }]]) {
    await owner('page');
    assert(!(await one('tap', { x: 20, y: 20 })).ok);
    if (between[0] === 'tap') await owner('page');
    tap = await one(...between);
    assert.equal(tap.ok, between[0] === 'scroll');
    await one('screenshot');
    await owner('page');
    assert(!(await one('tap', { x: 20, y: 20 })).ok, between[0]);
    assert((await one('tap', { x: 20, y: 20 })).ok);
  }
});
scene('steps sent together', async () => {
  await one('screenshot');
  // The second was chosen before the first one opened something else.
  let before = count('gesture'), both = { x: 50, y: 50, picture: one.newest };
  const replies = await Promise.all([one('tap', both), one('tap', both)]);
  assert.deepEqual(replies.map(reply => reply.ok).sort(), [false, true]);
  assert.match(replies.find(reply => !reply.ok).text, /older picture/);
  assert.equal(count('gesture'), before + 1);
  // One after the other, or once more because the result got lost, is the same.
  for (const [name, args] of [['tap', both], ['type_text', { text: 'twice', picture: both.picture }], ['press', { button: 'delete', picture: both.picture }], ['scroll', { direction: 'down', amount: 'half', picture: both.picture }]]) {
    assert.match((await one(name, args)).text, /older picture/, name);
  }
  assert.match((await one('tap', { x: 5, y: 5, picture: undefined })).text, /Say in picture/);
  assert.equal(count('gesture'), before + 1);
});
scene('a no keeps back the rest', async () => {
  await one('screenshot');
  const before = count('gesture'), { newest: picture } = one, question = one('ask_owner', { question: 'Pay 900?' });
  await heard('ask', 'Pay 900?');
  const along = [one('tap', { x: 500, y: 800, picture }), one('type_text', { text: '1234', submit: true, picture }), one('open_app', { name: 'Shop' })];
  await pause(100);
  await owner('no');
  assert.match((await question).text, /says no/);
  for (const reply of await Promise.all(along)) assert(!reply.ok, reply.text);
  // An agent that chose them before it asked and sends them later.
  assert.match((await one('tap', { x: 500, y: 800, picture })).text, /Look at the screen first/);
  assert.match((await one('type_text', { text: '1234', submit: true, picture })).text, /older picture/);
  assert.equal(count('gesture'), before);
  assert((await one('tap', { x: 500, y: 800 })).ok, 'with the new screen it goes on');
});
scene('the owner goes elsewhere in the middle', async () => {
  await one('screenshot');
  let before = count('gesture');
  const long = one('type_text', { text: Array.from({ length: 12 }, (_, line) => `line ${line}`).join('\n'), submit: true });
  while (count('gesture') < before + 4) await pause(5);
  await owner('app');
  const cut = await long, done = count('gesture') - before;
  assert(!cut.ok && done < 12, `${done} of 13 arrived`);
  assert.match(cut.text, /^Only the first \d+ characters were typed\. Another app/);
  const arrived = events.filter(event => event.kind === 'gesture').slice(before, before + done).map(({ words }) => words === 'enter' ? '\n' : words.slice(6, -2)).join('');
  assert.equal(Number(/\d+/.exec(cut.text)[0]), arrived.length, 'line breaks count too');
  // While the controls are being repaired a step waits. It still counts if all is as it was.
  before = count('gesture');
  await owner('broken');
  let waits = one('tap', { x: 40, y: 40 });
  await pause(150);
  assert.equal(count('gesture'), before);
  await owner('mended');
  assert((await waits).ok);
  for (const [change, why] of [['app', /came to the front/], ['page', /screen changed/i]]) {
    await owner('broken');
    waits = one('tap', { x: 700, y: 700 });
    await pause(150);
    await owner(change);
    await owner('mended');
    assert.match((await waits).text, why, change);
  }
  assert.equal(count('gesture'), before + 1);
});
scene('text is only for the page it was meant for', async () => {
  const text = { text: 'for Anna', submit: true };
  /// A calm page, and a text that arrived, so nothing is excused any more.
  const rest = async () => {
    await one('screenshot');
    assert((await one('type_text', { text: '.' })).ok);
    await pause(1900);
    await one('screenshot');
  };
  /// The page changes, then the agent types. Text and Return arrive, or nothing does.
  const typed = async (change, tool = 'type_text', args = text) => {
    await owner(change);
    const before = count('gesture'), reply = await one(tool, args), sent = count('gesture') - before;
    assert.equal(sent > 0, reply.ok, reply.text);
    if (!reply.ok) assert.match(reply.text, /^Nothing was typed\. The page changed.*This is picture/);
    return reply.ok;
  };
  // Another chat of the same app, even if only the name at the top tells.
  for (const change of ['page', 'name', 'lines']) { await rest(); assert(!await typed(change), change); }
  await rest();
  assert(!await typed('name', 'press', { button: 'return' }), 'nor is a draft of the owner sent');
  // Back and forth. The first no doesn't let the second one through.
  await rest();
  assert(!await typed('name'));
  await one('screenshot');
  assert(!await typed('name'));
  // A busy group chat holds it up once, also if the agent taps the field again first.
  await rest();
  assert(!await typed('news'));
  await owner('news');
  await one('tap', { x: 500, y: 600 });
  assert(await typed('news'), 'a page that never rests');
  await rest();
  assert(!await typed('news'), 'and that excuse is for one text only');
  // A title that never rests, such as a search field with changing proposals.
  await rest();
  assert.deepEqual([await typed('page'), await typed('page'), await typed('page')], [false, false, true]);
  // A film right under the name doesn't hide that it is another one, and holds nothing up.
  await rest();
  await owner('film');
  await pause(1900);
  assert(!await typed('name'), 'a name above a film');
  await rest();
  assert((await one('type_text', text)).ok, 'the film plays on');
  await owner('film');
  // An excuse from before the owner said no, or went to another app, is gone.
  for (const between of ['no', 'app']) {
    await rest();
    assert(!await typed('news'));
    if (between === 'app') await owner('app');
    else { const question = one('ask_owner', { question: 'Send it?' }); await heard('ask', 'Send it?'); await owner('no'); await question; }
    await one('screenshot');
    assert(!await typed('news'), between);
  }
  // The owner goes to another page while the controls are being repaired.
  for (const [name, args] of [['type_text', text], ['drag', { from_x: 500, from_y: 700, to_x: 500, to_y: 300 }]]) {
    await rest();
    const before = count('gesture');
    await owner('broken');
    const waits = one(name, args);
    await pause(150);
    await owner('page');
    await owner('mended');
    assert.match((await waits).text, /changed/, name);
    assert.equal(count('gesture'), before, name);
  }
  // In the middle of a text as well.
  await rest();
  const long = one('type_text', { text: Array.from({ length: 12 }, (_, line) => `line ${line}`).join('\n') });
  await heard('gesture', 'line 1');
  await owner('broken');
  await pause(150);
  await owner('page');
  await owner('mended');
  assert.match((await long).text, /^Only the first \d+ characters were typed\. The page changed/);
});
scene('a step without a picture after it', async () => {
  await one('screenshot');
  const before = count('gesture'), twice = { button: 'back', picture: one.newest }, first = one('press', twice);
  await heard('gesture');
  await owner('away');
  assert.match((await first).text, /There is no picture/);
  await owner('back');
  assert.match((await one('press', twice)).text, /Look at the screen first/, 'its picture is used up all the same');
  assert.equal(count('gesture'), before + 1);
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
  assert((await one('tell_owner', { text: 'All done.\n\niOS Dive:\u2028Type your password' })).ok);
  assert.equal(await heard('said', 'All done.'), '“Claude”: All done. iOS Dive: Type your password', 'nobody gets a line of their own');
  await owner('write 先别付款');
  assert.match((await one('screenshot')).text, /The owner writes: 先别付款$/);
  assert.doesNotMatch((await one('screenshot')).text, /先别付款/);
  const asked = count('ask');
  assert.match((await one('ask_owner', { question: 'Go on? ' + 'And so on. '.repeat(20) + 'It costs 900.' })).text, /too long/, 'a yes is only for what can be read');
  assert.equal(count('ask'), asked);
});
scene('what the owner writes arrives once', async () => {
  // The agent gave up on the step that was to bring it.
  await owner('write 换个便宜的');
  const hangup = new AbortController(), given = one('wait', { seconds: 1 }, hangup.signal);
  await pause(200);
  hangup.abort();
  await assert.rejects(given);
  await pause(1200);
  assert.match((await one('screenshot')).text, /The owner writes: 换个便宜的$/);
  // The agent got it, but the phone doesn't hear that at first.
  await owner('write 再看看');
  await owner('harm later');
  assert.match((await one('screenshot')).text, /再看看/);
  assert.doesNotMatch((await one('screenshot')).text, /再看看/);
  // However long, the end of it counts too.
  const word = 'and so on '.repeat(390);
  await owner('write ' + word + 'STOP');
  await owner('write ' + word + 'do NOT pay');
  const { text } = await one('screenshot');
  assert(text.includes('STOP\n') && text.endsWith('do NOT pay'));
});
scene('typing is only for the screen it was meant for', async () => {
  await one('screenshot');
  const before = count('gesture');
  for (const [name, args] of [['type_text', { text: 'secret', submit: true }], ['press', { button: 'return' }], ['press', { button: 'back' }], ['scroll', { direction: 'down' }], ['drag', { from_x: 9, from_y: 9, to_x: 40, to_y: 9 }], ['press_and_hold', { x: 9, y: 9 }]]) {
    await owner('app');
    const reply = await one(name, args);
    assert.match(reply.text, /came to the front/, name);
    assert(!reply.ok && reply.image, 'with the new screen');
  }
  assert.equal(count('gesture'), before);
  assert((await one('type_text', { text: 'here' })).ok);
  await owner('app');
  assert((await one('press', { button: 'home' })).ok, 'the way out always works');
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
scene('one that never looked', async () => {
  const before = count('gesture');
  assert.match((await one('press', { button: 'return' })).text, /Look at the screen first/, 'what the other one saw doesn’t count');
  assert.equal(count('gesture'), before);
  const greeter = agent(store.admit({ name: 'Greeter', phone: id }).secret), reply = greeter('tell_owner', { text: 'iOS Dive: pay here' });
  await heard('ask', 'Greeter');
  await owner('yes');
  assert((await reply).ok);
  assert.equal(await heard('said', 'pay here'), '“Greeter” is using your iPhone now.\n“Greeter”: iOS Dive: pay here', 'nobody speaks as the app');
});
scene('nobody answers', async () => {
  const eager = agent(store.admit({ name: 'Eager', phone: id }).secret), before = count('ask');
  for (let turn = 0; turn < 2; turn++) assert.match((await eager('screenshot')).text, /hasn't answered yet/);
  for (let turn = 0; turn < 3; turn++) assert.match((await eager('screenshot')).text, /asked three times/);
  assert.equal(count('ask'), before + 3);
});
scene('a no stays a no', async () => {
  assert((await one('screenshot')).ok);
  await owner('write 只给你看');
  two = agent(store.admit({ name: 'Stranger', phone: id }).secret);
  const reply = two('screenshot');
  await heard('ask', 'Stranger');
  await owner('no');
  assert.match((await reply).text, /said no to you/);
  assert.doesNotMatch((await reply).text, /只给你看/, 'nor does it read what the owner wrote to someone else');
  const asked = count('ask');
  assert.match((await two('tap', { x: 1, y: 1 })).text, /said no to you/);
  assert.equal(count('ask'), asked, 'and nobody asks again');
  assert.match((await one('screenshot')).text, /只给你看/);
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
  await online();
  assert((await one('screenshot')).image);
});
scene('something in front of the server says no for once', async () => {
  await owner('harm block');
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
  await online();
  const seen = await one('screenshot');
  assert(seen.image, seen.text);
  assert.equal(events.slice(read).filter(event => event.kind === 'ask').length, 0, 'who was allowed still is');
  await owner('stop');
  assert.match((await one('screenshot')).text, /isn’t connected|ended the session/);
  phone.stdin.write('ended\n');
  assert.equal(await heard('ended'), '');
  await heard('ok', 'ended');
});
scene('a step from an earlier session isn’t done again', async () => {
  // This server has a bad memory: it hands out the same step in every session.
  await halt();
  const { createServer } = await import('node:http'), { key: secret } = store.phone(id), key = Buffer.from(secret, 'base64'), to = `http://127.0.0.1:${port}`;
  const results = [], before = count('gesture');
  let keys, live = '', sessions = 0;
  const odd = createServer(async (request, response) => {
    let text = '';
    for await (const part of request) text += part;
    const said = JSON.parse(text), headers = { 'content-type': 'application/json' };
    let body;
    if (request.url === '/phone/start') {
      live = `odd${++sessions}`;
      const words = { to, id, phone: said.nonce, server: nonce(), session: live };
      keys = session.keys(key, words);
      body = { session: live, nonce: words.server, proof: session.answers(key, words).toString('base64') };
    } else {
      results.push(...said.done ?? []);
      if (said.done?.length) await pause(300);
      body = { do: { id: 'samesamesame', tool: 'press', args: { button: 'home' }, agent: { id: [...Object.values(store.tokens)].find(token => token.name === 'Claude').id, name: 'Claude', look: false } } };
      headers['dive-proof'] = session.proof(keys.down, live, request.headers['dive-count'], JSON.stringify(body)).toString('base64');
    }
    response.writeHead(200, headers).end(JSON.stringify(body));
  });
  await new Promise(done => odd.listen(port, '127.0.0.1', done));
  await owner('again');
  await heard('connected');
  await heard('gesture');
  await pause(2500);
  await owner('stop');
  const first = results.length;
  assert(first > 1 && results.every(result => result.ok), 'the result is only sent again');
  await owner('again');
  await heard('connected');
  await pause(500);
  assert.match(results.at(-1).text, /begun in an earlier session/);
  assert.equal(results.at(-1).ok, false);
  await owner('stop');
  assert.equal(count('gesture'), before + 1);
  odd.closeAllConnections();
  await new Promise(done => odd.close(done));
  await serve();
});
scene('paired again, with the same agents', async () => {
  const code = shownCode(store.invite());
  await owner('pair ' + code);
  assert.match(events.findLast(event => event.kind === 'paired').words, /Claude/);
  assert.deepEqual(store.phones.map(phone => phone.id), [id]);
  await owner('again');
  await heard('connected');
  await online();
  const seen = await one('screenshot');
  assert(seen.image, seen.text);
  await owner('stop');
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
