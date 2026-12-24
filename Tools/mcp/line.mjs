// The phones that are connected now. A phone calls out to this server and keeps
// asking for the next step. Nothing can call the phone.
import { isNonce, nonce, pairing, plainCode, same, session } from './proof.mjs';
import { randomBytes } from 'node:crypto';
import { label } from './store.mjs';

/// A message that was turned down, as an HTTP status and one fixed word. `what` is for the log.
export class Refused extends Error {
  constructor(status, word, what) { super(word); Object.assign(this, { status, word, what }); }
}
const no = text => ({ ok: false, text });
/// The keys a phone may use: its own, and the one from before it paired again.
const keysOf = phone => [phone?.key, phone?.before].filter(Boolean);
const PATIENCE = { wait: 25_000, step: 75_000, first: 12_000, idle: 60_000, opening: 30_000, gone: 15_000 };

export class Lines {
  #sessions = new Map(); // by session, proven or still opening
  #lines = new Map(); // by phone
  constructor(store, { to, name, now = Date.now, patience = {} }) {
    Object.assign(this, { store, to, name, now, patience: { ...PATIENCE, ...patience } });
  }

  // MARK: From a phone

  pair(body) {
    const code = this.store.invitation;
    const name = label(body?.name);
    // One answer for every way to be wrong, also when no code is open.
    if (!code || body?.to !== this.to || body.name !== name || !name || !isNonce(body.nonce)
      || !same(pairing.asks(code, { to: this.to, name, nonce: body.nonce }), body.proof)) {
      throw new Refused(403, 'code', 'pairing refused');
    }
    const mine = nonce(), words = id => ({ to: this.to, id, phone: body.nonce, server: mine });
    const before = this.store.phone(body.old), old = keysOf(before)
      .find(key => same(pairing.again(Buffer.from(key, 'base64'), { to: this.to, name, nonce: body.nonce, id: before.id }), body.kept));
    const phone = this.store.accept(code, name, id => pairing.key(code, words(id)), old && before.id, old);
    if (!phone) throw new Refused(403, 'code', 'pairing refused');
    this.store.log({ what: 'paired', phone: phone.id });
    return { id: phone.id, nonce: mine, proof: pairing.answers(code, words(phone.id)).toString('base64') };
  }

  open(body) {
    const phone = this.store.phone(body?.phone);
    // Without a known phone the same work is done, for the same time.
    const used = isNonce(body?.nonce) ? [...keysOf(phone), ''].find(key => same(session.asks(Buffer.from(key, 'base64'), { to: this.to, id: String(body.phone), phone: body.nonce }), body.proof)) : '';
    if (!phone || !used) throw new Refused(403, 'phone', 'phone refused');
    if (phone.before && used === phone.key) this.store.settle(phone);
    const key = Buffer.from(used, 'base64'), now = this.now();
    for (const [id, each] of this.#sessions) if (!each.live && (now - each.at > this.patience.opening)) this.#sessions.delete(id);
    const opening = [...this.#sessions].filter(([, each]) => !each.live && each.phone === phone.id);
    if (opening.length >= 4) this.#sessions.delete(opening[0][0]);
    const words = { to: this.to, id: phone.id, phone: body.nonce, server: nonce(), session: randomBytes(18).toString('base64url') };
    // A recorded greeting gets this far, but only the phone can make the next proof.
    this.#sessions.set(words.session, { phone: phone.id, key: used, keys: session.keys(key, words), count: 0, live: false, at: now });
    return { session: words.session, nonce: words.server, proof: session.answers(key, words).toString('base64') };
  }

  knows(id) { return this.#sessions.has(id); }

  /// The results of the last step, and then the next one, or nothing after a while.
  async next({ session: id, count, proof, body, closed }) {
    const entry = this.#sessions.get(id);
    if (!entry) throw new Refused(401, 'session');
    if (!Number.isSafeInteger(count) || count <= entry.count || !same(session.proof(entry.keys.up, id, count, body), proof)) throw new Refused(401, 'proof');
    if (!keysOf(this.store.phone(entry.phone)).includes(entry.key)) {
      // One with the key from before doesn't end the session with the new one.
      if (this.#lines.get(entry.phone)?.session === id) this.#end(entry.phone, 'The owner removed this iPhone from the server.');
      this.#sessions.delete(id);
      throw new Refused(403, 'phone');
    }
    entry.count = count;
    let said;
    try { said = JSON.parse(body); } catch { throw new Refused(400, 'body'); }
    const line = this.#line(entry.phone);
    if (!entry.live) {
      entry.live = true;
      if (line.session) this.#sessions.delete(line.session);
      line.session = id;
      this.store.log({ what: 'phone connected', phone: entry.phone });
    }
    line.seen = this.now();
    line.wake?.();
    // The phone hears which results somebody still waited for.
    const took = [];
    for (const done of Array.isArray(said?.done) ? said.done.slice(0, 8) : []) {
      const step = line.todo.find(step => step.id === done?.id);
      if (step && !step.left) line.heard = [...line.heard.slice(-7), step.id];
      step?.finish(done);
      if (line.heard.includes(done?.id)) took.push(done.id);
      // A no also keeps back what the agent sent along with its question.
      if (step && done.ok !== true && (step.tool === 'ask_owner' || done.denied === true)) {
        for (const other of [...line.todo]) if (other.agent.id === step.agent.id) other.finish(no('Not done, because the owner didn’t allow what was asked before it.'));
      }
    }
    if (said?.bye === true) {
      this.#end(entry.phone, 'The owner ended the session on the iPhone.');
      this.#sessions.delete(id);
      return this.#signed(entry, id, count, { end: true });
    }
    let dropped = false;
    if (!this.#due(line, id)) {
      await new Promise(resolve => {
        const done = () => {
          clearTimeout(timer);
          if (line.wake === done) line.wake = null;
          resolve();
        };
        const timer = setTimeout(done, this.patience.wait);
        line.wake = done;
        closed?.(() => { dropped = true; done(); });
      });
      line.seen = this.now();
    }
    // The phone went away while it waited, so this step isn't on its way.
    if (dropped) throw new Refused(408, 'gone');
    const step = this.#due(line, id);
    if (step) { step.sent ??= this.now(); step.session = id; }
    return this.#signed(entry, id, count, {
      ...(step && { do: { id: step.id, tool: step.tool, args: step.args, agent: { id: step.agent.id, name: step.agent.name, look: step.agent.look } } }),
      ...(took.length && { took }),
    });
  }
  /// The step to do now. One that the phone may have missed is sent again, and
  /// the phone does each only once. What nobody may or wants to have done is dropped.
  #due(line, session) {
    for (const step of [...line.todo]) {
      if (step.sent && step.session !== session) step.finish(no('The session started again in the middle of this step, so it may or may not have been done. Call screenshot.'));
      else if (!this.store.stands(step.agent)) step.finish(no('This token was taken away or ran out.'));
      else if (step.sent && step.left) step.finish(no('Canceled.'));
    }
    return line.todo[0];
  }
  #signed(entry, id, count, value) {
    const body = JSON.stringify(value);
    return { body, proof: session.proof(entry.keys.down, id, count, body).toString('base64') };
  }
  #line(phone) {
    if (!this.#lines.has(phone)) this.#lines.set(phone, { session: null, seen: 0, todo: [], heard: [], wake: null, holder: null });
    return this.#lines.get(phone);
  }
  #end(phone, why) {
    const line = this.#lines.get(phone);
    if (!line) return;
    line.session = null;
    line.holder = null;
    for (const step of [...line.todo]) step.finish(no(why));
    line.wake?.();
    this.store.log({ what: 'phone left', phone });
  }

  // MARK: From an agent

  online(phone) {
    const line = this.#lines.get(phone);
    if (!line?.session || !this.store.phone(phone)) return false;
    return !!line.wake || line.todo.some(step => step.sent) || this.now() - line.seen < this.patience.gone;
  }
  /// One agent at a time, one step at a time.
  async run(agent, tool, args, gone) {
    if (!this.online(agent.phone)) {
      const other = this.store.phones.some(phone => phone.id !== agent.phone && this.online(phone.id));
      return no('The iPhone isn’t connected. Its owner has to open iOS Dive, choose “Cloud agent (MCP)” and start a session. Don’t retry before they have.'
        + (other ? ' Another iPhone of this server is connected. If it is the same one, paired anew, the owner has to make you a new token.' : ''));
    }
    const line = this.#line(agent.phone), now = this.now();
    if (line.holder && line.holder.agent.id !== agent.id && now < line.holder.until && this.store.stands(line.holder.agent)) return no('Another agent is using this iPhone. Try again in a minute.');
    if (line.todo.length >= 4) return no('Too many steps at once. Wait for the result of each one.');
    const until = () => ({ agent, until: this.now() + this.patience.idle });
    line.holder = until();
    const result = await new Promise(resolve => {
      const step = { id: randomBytes(9).toString('base64url'), tool, args, agent, sent: null, session: null, left: false };
      const born = now;
      step.finish = value => {
        clearInterval(timer);
        const place = line.todo.indexOf(step);
        if (place >= 0) line.todo.splice(place, 1);
        resolve(value);
      };
      const timer = setInterval(() => {
        const at = this.now();
        if (step.sent && at - step.sent > this.patience.step) step.finish(no('The iPhone took too long. Call screenshot to see where it is.'));
        else if (!step.sent && line.todo[0] === step && at - Math.max(born, line.seen) > this.patience.first) step.finish(no('The iPhone didn’t answer. Its connection may be down.'));
      }, Math.min(1000, this.patience.first / 4));
      // Nobody waits for it any more. If the phone has it, it may be done already.
      gone?.(() => { step.left = true; if (!step.sent) step.finish(no('Canceled.')); });
      line.todo.push(step);
      line.wake?.();
    });
    // Whoever the owner didn't let in doesn't keep the others waiting.
    if (line.holder?.agent.id === agent.id) line.holder = result.denied === true ? null : until();
    return result;
  }
  close() { for (const line of this.#lines.values()) line.wake?.(); }
}
export { plainCode };
