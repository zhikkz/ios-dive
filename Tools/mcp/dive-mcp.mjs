#!/usr/bin/env node
// Lets agents in the cloud use your iPhone through iOS Dive, over MCP.
// It needs Node 18 or later and nothing else. See Docs/MCP.md.
import { readFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { parseArgs } from 'node:util';
import { createDive } from './server.mjs';
import { shownCode } from './proof.mjs';
import { Store, label } from './store.mjs';

const HELP = `node dive-mcp.mjs <command>

  serve --url https://phone.example.com   run the server
        --listen 127.0.0.1:8787           where, behind a proxy that does https (default)
        --cert file --key file            or do https itself
        --behind-proxy                    listen beyond this machine without https, for a container
  pair [--minutes 10]                     a code for one iPhone
  phones                                  paired iPhones
  unpair <phone>                          remove one, and its tokens
  token add <name> [--phone id] [--look] [--days 30]
                                          a token for one agent; --look: only see the screen
  token list
  token revoke <token>
  log [--lines 40] [--refused]            who did what, never what was on the screen; or who was turned away

  --dir folder    where it keeps its files (default ~/.ios-dive-mcp, or DIVE_MCP_DIR)`;

const stop = words => { console.error(words); process.exit(1); };
let given;
try {
  given = parseArgs({
    allowPositionals: true,
    options: {
      url: { type: 'string' }, listen: { type: 'string' }, cert: { type: 'string' }, key: { type: 'string' }, 'behind-proxy': { type: 'boolean' },
      minutes: { type: 'string' }, phone: { type: 'string' }, look: { type: 'boolean' }, days: { type: 'string' }, lines: { type: 'string' },
      refused: { type: 'boolean' }, dir: { type: 'string' }, help: { type: 'boolean', short: 'h' },
    },
  });
} catch (error) { stop(`${error.message}\n\n${HELP}`); }
const { values, positionals: [command, verb, subject] } = given;
if (!command || values.help) { console.log(HELP); process.exit(command || values.help ? 0 : 1); }

if (!['serve', 'pair', 'phones', 'unpair', 'token', 'log'].includes(command)) stop(`There is no command ${command}.\n\n${HELP}`);
let store;
try { store = new Store(values.dir ?? process.env.DIVE_MCP_DIR ?? join(homedir(), '.ios-dive-mcp')); } catch (error) { stop(error.message); }
const number = (text, usual, least, most) => {
  if (text === undefined) return usual;
  const value = Number(text);
  return Number.isInteger(value) && value >= least && value <= most ? value : stop(`Use a whole number from ${least} to ${most}.`);
};
const day = time => new Date(time).toISOString().slice(0, 10);
const address = () => store.config.to ?? stop('Start the server once first: node dive-mcp.mjs serve --url https://phone.example.com');

switch (command) {
  case 'serve': serve(); break;
  case 'pair': {
    const to = address(), minutes = number(values.minutes, 10, 1, 60);
    console.log(`In iOS Dive, open Settings, Your AI, Cloud agent (MCP), and enter:\n\n  Address  ${to}\n  Code     ${shownCode(store.invite(minutes))}\n\nIt works once, within ${minutes} minutes.`);
    if (store.phones.length) console.log(`\nAlready paired: ${store.phones.map(phone => `${phone.id} ${phone.name}`).join(', ')}. An iPhone that is still paired keeps its tokens. If you unpaired it in the app first, it comes as a new one: give your agents new tokens and remove the old one with unpair.`);
    break;
  }
  case 'phones':
    for (const phone of store.phones) console.log(`${phone.id}  ${phone.name}  paired ${day(phone.paired)}`);
    if (!store.phones.length) console.log('No iPhone yet. Run: node dive-mcp.mjs pair');
    break;
  case 'unpair': store.unpair(verb) ? console.log('Removed, with its tokens.') : stop('There is no such iPhone. See: node dive-mcp.mjs phones'); break;
  case 'token': token(); break;
  case 'log': console.log(store.tail(number(values.lines, 40, 1, 5000), values.refused ? 'refused' : 'log').join('\n') || 'Nothing yet.'); break;
  default: stop(HELP);
}

function token() {
  if (verb === 'list') {
    for (const each of store.tokens) console.log(`${each.id}  ${each.name}  ${each.look ? 'looks only' : 'full use'}  iPhone ${each.phone}  ${each.expires > Date.now() ? 'until' : 'ran out'} ${day(each.expires)}`);
    if (!store.tokens.length) console.log('No tokens yet.');
  } else if (verb === 'revoke') {
    store.revoke(subject) ? console.log('Revoked. It stops working at once.') : stop('There is no such token. See: node dive-mcp.mjs token list');
  } else if (verb === 'add') {
    const to = address(), name = label(subject), phones = store.phones;
    if (!name) stop('Name the agent, such as: node dive-mcp.mjs token add Claude');
    if (!phones.length) stop('Pair an iPhone first: node dive-mcp.mjs pair');
    if (!values.phone && phones.length > 1) stop('Say which iPhone with --phone. See: node dive-mcp.mjs phones');
    const phone = values.phone ?? phones[0].id;
    if (!store.phone(phone)) stop('There is no such iPhone. See: node dive-mcp.mjs phones');
    const made = store.admit({ name, phone, look: values.look === true, days: number(values.days, 30, 1, 365) });
    console.log(`Give this to ${name} only. It isn’t shown again and works until ${day(made.expires)}.\n\n  Address  ${to}/mcp\n  Token    ${made.secret}\n\nIt goes into the header “Authorization: Bearer …”, never into the address.`);
  } else stop(HELP);
}

function serve() {
  let to;
  try {
    const url = new URL(values.url ?? store.config.to ?? stop('Say where people reach it: --url https://phone.example.com'));
    if (url.protocol !== 'https:') stop('It has to be an https address. See Docs/MCP.md for the quickest way to get one.');
    if (url.username || url.password || url.search || url.hash || !['/', '/mcp'].includes(url.pathname)) stop('Use only the name and port, such as https://phone.example.com');
    to = url.origin;
  } catch { stop('That isn’t an address. It looks like https://phone.example.com'); }
  const place = /^(?:\[(.+)\]|([^:]+)):(\d+)$/.exec(values.listen ?? '127.0.0.1:8787') ?? stop('--listen looks like 127.0.0.1:8787');
  const host = place[1] ?? place[2], port = Number(place[3]);
  if (!values.cert !== !values.key) stop('--cert and --key belong together.');
  const tls = values.cert && { cert: readFileSync(values.cert), key: readFileSync(values.key) };
  if (!tls && !values['behind-proxy'] && !['127.0.0.1', '::1', 'localhost'].includes(host)) stop('Without https it only listens on this machine. Use --cert and --key, or --behind-proxy inside a container.');
  const { server, lines } = createDive(store, { to, tls, proxied: !tls });
  server.on('error', error => stop(error.code === 'EADDRINUSE' ? 'Something else already uses that port.' : `Couldn’t start: ${error.message}`));
  server.listen(port, host, () => {
    // Only now, so that a start that failed doesn't change what the other commands say.
    store.config = { ...store.config, to };
    console.log(`Running at ${host}:${port} for ${to}\nAgents use ${to}/mcp with a token. Phones pair with a code.`);
    if (!store.phones.length) console.log('Next, in another window: node dive-mcp.mjs pair');
  });
  const end = () => { lines.close(); server.close(); server.closeIdleConnections?.(); setTimeout(() => process.exit(0), 1500).unref(); };
  process.on('SIGINT', end);
  process.on('SIGTERM', end);
}
