// What the server keeps, one small file each, readable only by its owner. The
// commands and the running server share them, so taking a token away counts at once.
import { appendFileSync, chmodSync, closeSync, mkdirSync, openSync, readFileSync, readSync, readdirSync, renameSync, statSync, unlinkSync, writeFileSync } from 'node:fs';
import { randomBytes } from 'node:crypto';
import { join } from 'node:path';
import { plainCode, same, sha, words } from './proof.mjs';

const DAY = 86_400_000;
const ID = /^[a-z0-9]{8}$/;
const id = () => words(8).toLowerCase();
/// One line that a person can read, on the phone too.
export const label = (text, most = 40) => String(text ?? '').replace(/[\p{C}\p{Zl}\p{Zp}]/gu, ' ').replace(/\s+/g, ' ').trim().slice(0, most);

export class Store {
  #refused = { minute: 0, count: 0 };
  constructor(dir, { now = Date.now } = {}) {
    this.dir = dir;
    this.now = now;
    for (const place of [dir, join(dir, 'phones'), join(dir, 'tokens')]) {
      mkdirSync(place, { recursive: true, mode: 0o700 });
      if (process.platform === 'win32' || !(statSync(place).mode & 0o077)) continue;
      // Someone else may need a folder that was there before, such as /tmp.
      const held = readdirSync(place);
      if (place === dir && held.length && !held.includes('config.json') && !held.includes('tokens')) {
        throw new Error(`${dir} already holds other files, and others can read it. Choose an empty folder.`);
      }
      chmodSync(place, 0o700);
    }
  }
  #read(...path) {
    try { return JSON.parse(readFileSync(join(this.dir, ...path), 'utf8')); } catch { return null; }
  }
  /// Whole or not at all, even if the power goes.
  #write(value, ...path) {
    const place = join(this.dir, ...path), draft = `${place}.${randomBytes(4).toString('hex')}.new`;
    writeFileSync(draft, JSON.stringify(value, null, 1) + '\n', { mode: 0o600, flag: 'wx' });
    renameSync(draft, place);
  }
  #drop(...path) {
    try { unlinkSync(join(this.dir, ...path)); return true; } catch { return false; }
  }
  #all(kind) {
    return readdirSync(join(this.dir, kind)).filter(name => name.endsWith('.json')).map(name => this.#read(kind, name)).filter(Boolean);
  }

  get config() { return this.#read('config.json') ?? {}; }
  set config(value) { this.#write(value, 'config.json'); }

  // MARK: Pairing

  /// A code for one phone, for a few minutes. A new one replaces it.
  invite(minutes = 10) {
    const code = words(25);
    this.#write({ code, until: this.now() + minutes * 60_000 }, 'pairing.json');
    return code;
  }
  get invitation() {
    const open = this.#read('pairing.json');
    if (!open) return null;
    if (!(open.until > this.now())) { this.#drop('pairing.json'); return null; }
    return open.code;
  }
  /// Only the first to come with the right proof gets it. `known` is its place from
  /// before, and `old` the key that proved it.
  accept(code, name, makeKey, known = id(), old) {
    if (this.invitation !== code || !this.#drop('pairing.json')) return null;
    const phone = { id: known, name: label(name) || 'iPhone', paired: this.now() };
    phone.key = makeKey(phone.id).toString('base64');
    // The answer may never reach it. Until it uses the new key, the old one still counts.
    if (old) phone.before = old;
    this.#write(phone, 'phones', `${phone.id}.json`);
    return phone;
  }
  get phones() { return this.#all('phones'); }
  phone(id) { return ID.test(id ?? '') ? this.#read('phones', `${id}.json`) : null; }
  /// It has its new key, so the one from before is worth nothing now.
  settle({ before, ...phone }) { this.#write(phone, 'phones', `${phone.id}.json`); }
  /// Its tokens go with it.
  unpair(id) {
    if (!ID.test(id ?? '') || !this.#drop('phones', `${id}.json`)) return false;
    for (const token of this.tokens) if (token.phone === id) this.revoke(token.id);
    return true;
  }

  // MARK: Agents

  /// The token is shown once. Only its hash stays here.
  admit({ name, phone, look = false, days = 30 }) {
    const token = { id: id(), name: label(name), phone, look, created: this.now(), expires: this.now() + days * DAY };
    const secret = randomBytes(32).toString('base64url');
    this.#write({ ...token, hash: sha(secret) }, 'tokens', `${token.id}.json`);
    return { ...token, secret: `dive_${token.id}_${secret}` };
  }
  get tokens() { return this.#all('tokens'); }
  /// Whether an agent that was let in still may do what it asked for.
  stands({ id, phone, look }) {
    const token = ID.test(id ?? '') ? this.#read('tokens', `${id}.json`) : null;
    return !!token && token.expires > this.now() && token.phone === phone && token.look === look && !!this.phone(phone);
  }
  revoke(id) { return ID.test(id ?? '') && this.#drop('tokens', `${id}.json`); }
  /// Whose token this is, or nothing. Read anew each time.
  agent(bearer) {
    const [, id, secret] = /^dive_([a-z0-9]{8})_([A-Za-z0-9_-]{43})$/.exec(bearer ?? '') ?? [];
    const token = id && this.#read('tokens', `${id}.json`);
    // The same work either way, so the time says nothing about which ids exist.
    const right = same(Buffer.from(sha(secret ?? ''), 'hex'), Buffer.from(token?.hash ?? '0'.repeat(64), 'hex'));
    if (!token || !right || !(token.expires > this.now()) || !this.phone(token.phone)) return null;
    const { hash, ...agent } = token;
    return agent;
  }

  // MARK: Log

  /// Who did what kind of thing and when. Never what was typed, opened or seen.
  log(event, kind = 'log', most = Infinity) {
    const at = new Date(this.now()).toISOString(), place = join(this.dir, `${kind}-${at.slice(0, 7)}.jsonl`);
    try {
      if (most < Infinity && (statSync(place, { throwIfNoEntry: false })?.size ?? 0) > most) return;
      appendFileSync(place, JSON.stringify({ at, ...event }) + '\n', { mode: 0o600 });
    } catch { /* A full disk doesn't stop the phone. */ }
  }
  /// Who was turned away. Strangers can't fill the disk with it, nor bury the
  /// rest: it has a file of its own, a few lines a minute and an end.
  refuse(event) {
    const minute = Math.floor(this.now() / 60_000);
    if (this.#refused.minute !== minute) {
      if (this.#refused.count > 5) this.log({ what: 'and more', count: this.#refused.count - 5 }, 'refused', 4 << 20);
      this.#refused = { minute, count: 0 };
    }
    if (++this.#refused.count <= 5) this.log(event, 'refused', 4 << 20);
  }
  tail(count = 40, kind = 'log') {
    const files = readdirSync(this.dir).filter(name => name.startsWith(`${kind}-`) && name.endsWith('.jsonl')).sort().slice(-2);
    return files.flatMap(name => {
      const place = join(this.dir, name), size = statSync(place).size, part = Buffer.alloc(Math.min(size, 2 << 20)), file = openSync(place, 'r');
      try { readSync(file, part, 0, part.length, size - part.length); } finally { closeSync(file); }
      return part.toString('utf8').split('\n').slice(size > part.length ? 1 : 0);
    }).filter(Boolean).slice(-count);
  }
}
export { plainCode };
