// Run against the example HTTP server and a Pusher-compatible test server.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { once } from 'node:events';
import WebSocket from 'ws';

const app = process.env.TEST_APP_URL;
const socketUrl = process.env.TEST_PUSHER_WS_URL;
assert.ok(app && socketUrl && process.env.TEST_LOGIN_PASSWORD);
const login = await fetch(new URL('/login', app), {
  method: 'POST', headers: { 'Content-Type': 'application/json', 'X-Lara-Login': '1' },
  body: JSON.stringify({ password: process.env.TEST_LOGIN_PASSWORD }),
});
assert.equal(login.status, 200);
const cookie = login.headers.getSetCookie().map(value => value.split(';')[0]).join('; ');
const { csrf } = await login.json();
const ws = new WebSocket(socketUrl, { origin: new URL(app).origin });
const timeout = setTimeout(() => ws.terminate(), 15000);
const next = async () => {
  const [bytes] = await Promise.race([once(ws, 'message'), closed]);
  return JSON.parse(bytes.toString());
};
const closed = once(ws, 'close').then(() => { throw new Error('Socket closed before event'); });
closed.catch(() => {});
try {
  const handshake = await next();
  assert.equal(handshake.event, 'pusher:connection_established');
  const { socket_id } = JSON.parse(handshake.data);
  for (const channel of ['private-announcements', 'presence-announcements']) {
    const reply = await fetch(new URL('/broadcasting/auth', app), {
      method: 'POST', headers: { cookie, 'X-CSRF-Token': csrf, 'Content-Type': 'application/json' },
      body: JSON.stringify({ socket_id, channel_name: channel }),
    });
    assert.equal(reply.status, 200);
    const subscribed = next();
    ws.send(JSON.stringify({ event: 'pusher:subscribe', data: { channel, ...await reply.json() } }));
    const ack = await subscribed;
    assert.equal(ack.event, 'pusher_internal:subscription_succeeded');
    assert.equal(ack.channel, channel);
  }
  const arriving = next();
  const cli = spawnSync(process.env.HHVM_BIN || 'hhvm', [
    '-vRepo.Authoritative=true', '-vRepo.Path=build/hhvm.hhbc', '-vServer.SourceRoot=.',
    'artisan.hack', 'broadcast:send', 'private-announcements', 'Notice', '{"text":"published"}',
  ], { encoding: 'utf8' });
  assert.equal(cli.status, 0, cli.stderr);
  const notice = await arriving;
  assert.equal(notice.event, 'Notice');
  assert.deepEqual(JSON.parse(notice.data), { text: 'published' });
  console.log('Private and presence subscriptions and signed HTTP publication passed');
} finally {
  clearTimeout(timeout);
  ws.close();
}
