// Who is on the other end. The phone and this server share a key that neither
// ever sends, and every message between them carries a proof made with it.
// iOS/App/AgentLink.swift does the same on the phone.
import { createHash, createHmac, randomBytes, timingSafeEqual } from 'node:crypto';

export const hmac = (key, ...lines) => createHmac('sha256', key).update(lines.join('\n')).digest();
export const sha = text => createHash('sha256').update(text).digest('hex');
export const nonce = () => randomBytes(32).toString('base64');

/// Takes as long for a near miss as for a wild guess.
export function same(a, b) {
  const [left, right] = [a, b].map(value => (Buffer.isBuffer(value) ? value : Buffer.from(String(value ?? ''), 'base64')));
  return left.length === right.length && left.length > 0 && timingSafeEqual(left, right);
}
export const isNonce = text => typeof text === 'string' && /^[A-Za-z0-9+/]{43}=$/.test(text);

// No 0/O or 1/I/L to mix up. 25 of them are 125 bits, far too many to guess.
const LETTERS = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
export function words(count) {
  return Array.from(randomBytes(count), byte => LETTERS[byte % 32]).join('');
}
/// What a person types, with dashes, spaces and look-alikes put right.
export const plainCode = text => String(text).toUpperCase().replace(/[\s-]/g, '').replace(/O/g, '0').replace(/[IL]/g, '1');
export const shownCode = code => code.match(/.{1,5}/g).join('-');

// MARK: What each message proves

export const pairing = {
  /// The phone knows the code, and means this server at this address.
  asks: (code, { to, name, nonce }) => hmac(code, 'ios-dive pair 1', to, name, nonce),
  /// The same iPhone as before, which still has its old key. It keeps its place and its tokens.
  again: (key, { to, name, nonce, id }) => hmac(key, 'ios-dive pair again 1', to, name, nonce, id),
  /// This server knows it too.
  answers: (code, { to, id, phone, server }) => hmac(code, 'ios-dive paired 1', to, id, phone, server),
  /// The lasting key. The code alone isn't enough to make it later.
  key: (code, { to, id, phone, server }) => hmac(code, 'ios-dive key 1', to, id, phone, server),
};
export const session = {
  asks: (key, { to, id, phone }) => hmac(key, 'ios-dive start 1', to, id, phone),
  answers: (key, { to, id, phone, server, session }) => hmac(key, 'ios-dive started 1', to, id, phone, server, session),
  /// A key each way, new for every session, so nothing recorded works again.
  keys(key, { to, id, phone, server, session }) {
    const root = hmac(key, 'ios-dive session 1', to, id, phone, server, session);
    return { up: hmac(root, 'up'), down: hmac(root, 'down') };
  },
  proof: (key, session, count, body) => createHmac('sha256', key).update(`${session}\n${count}\n`).update(body).digest(),
};
