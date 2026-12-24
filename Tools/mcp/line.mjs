// The phones that are connected now. A phone calls out to this server and keeps
// asking for the next step. Nothing can call the phone.
import { isNonce, nonce, pairing, plainCode, same, session } from './proof.mjs';
import { randomBytes } from 'node:crypto';
import { label } from './store.mjs';

/// A message that was turned down, as an HTTP status and one fixed word.
export class Refused extends Error {
  constructor(status, word) { super(word); this.status = status; this.word = word; }
}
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
      this.store.log({ what: 'pairing refused' });
      throw new Refused(403, 'code');
    }
    const mine = nonce(), words = id => ({ to: this.to, id, phone: body.nonce, server: mine });
    const phone = this.store.accept(code, name, id => pairing.key(code, words(id)));
    if (!phone) throw new Refused(403, 'code');
    this.store.log({ what: 'paired', phone: phone.id });
    return { id: phone.id, nonce: mine, proof: pairing.answers(code, words(phone.id)).toString('base64') };
  }

  open(body) {
    const phone = this.store.phone(body?.phone);
    // Without a known phone the same work is done, for the same time.
    const key = Buffer.from(phone?.key ?? '', 'base64');
    const proven = isNonce(body?.nonce) && same(session.asks(key, { to: this.to, id: String(body.phone), phone: body.nonce }), body.proof);
    if (!phone || !proven) {
      this.store.log({ what: 'phone refused' });
      throw new Refused(403, 'phone');
    }
    const now = this.now();
    for (const [id, each] of this.#sessions) if (!each.live && (now - each.at > this.patience.opening)) this.#sessions.delete(id);
    const opening = [...this.#sessions].filter(([, each]) => !each.live && each.phone === phone.id);
    if (opening.length >= 4) this.#sessions.delete(opening[0][0]);
    const words = { to: this.to, id: phone.id, phone: body.nonce, server: nonce(), session: randomBytes(18).toString('base64url') };
    // A recorded greeting gets this far, but only the phone can make the next proof.
    this.#sessions.set(words.session, { phone: phone.id, key: phone.key, keys: session.keys(key, words), count: 0, live: false, at: now });
    return { session: words.session, nonce: words.server, proof: session.answers(key, words).toString('base64') };
  }

  knows(id) { return this.#sessions.has(id); }

  /// The results of the last step, and then the next one, or nothing after a while.
  async next({ session: id, count, proof, body, closed }) {
    const entry = this.#sessions.get(id);
    if (!entry) throw new Refused(401, 'session');
    if (!Number.isSafeInteger(count) || count <= entry.count || !same(session.proof(entry.keys.up, id, count, body), proof)) throw new Refused(401, 'proof');
    if (this.store.phone(entry.phone)?.key !== entry.key) {
      this.#end(entry.phone, 'The owner removed this iPhone from the server.');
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
    for (const done of Array.isArray(said?.done) ? said.done.slice(0, 8) : []) line.todo.find(step => step.id === done?.id)?.finish(done);
    if (said?.bye === true) {
      this.#end(entry.phone, 'The owner ended the session on the iPhone.');
      this.#sessions.delete(id);
      return this.#signed(entry, id, count, { end: true });
    }
    let dropped = false;
    if (!line.todo.length) {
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
    // Sent again if the phone never got it. The phone does each only once.
    const step = line.todo[0];
    if (step) step.sent ??= this.now();
    return this.#signed(entry, id, count, step ? { do: { id: step.id, tool: step.tool, args: step.args, agent: step.agent } } : {});
  }
  #signed(entry, id, count, value) {
    const body = JSON.stringify(value);
    return { body, proof: session.proof(entry.keys.down, id, count, body).toString('base64') };
  }
  #line(phone) {
    if (!this.#lines.has(phone)) this.#lines.set(phone, { session: null, seen: 0, todo: [], wake: null, holder: null });
    return this.#lines.get(phone);
  }
  #end(phone, why) {
    const line = this.#lines.get(phone);
    if (!line) return;
    line.session = null;
    line.holder = null;
    for (const step of [...line.todo]) step.finish({ ok: false, text: why });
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
    const no = text => ({ ok: false, text });
    if (!this.online(agent.phone)) return no('The iPhone isn’t connected. Its owner has to open iOS Dive, choose “Cloud agent (MCP)” and start a session. Don’t retry before they have.');
    const line = this.#line(agent.phone), now = this.now();
    if (line.holder && line.holder.id !== agent.id && now < line.holder.until) return no('Another agent is using this iPhone. Try again in a minute.');
    if (line.todo.length >= 4) return no('Too many steps at once. Wait for the result of each one.');
    const until = () => ({ id: agent.id, until: this.now() + this.patience.idle });
    line.holder = until();
    const result = await new Promise(resolve => {
      const step = { id: randomBytes(9).toString('base64url'), tool, args, agent: { id: agent.id, name: agent.name, look: agent.look }, sent: null };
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
      // Nobody waits for it any more, and the phone hasn't got it yet.
      gone?.(() => { if (!step.sent) step.finish(no('Canceled.')); });
      line.todo.push(step);
      line.wake?.();
    });
    if (line.holder?.id === agent.id) line.holder = until();
    return result;
  }
  close() { for (const line of this.#lines.values()) line.wake?.(); }
}
export { plainCode };
