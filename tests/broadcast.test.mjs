import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createServer } from 'node:http';
import { test } from 'node:test';
import WebSocket from 'ws';
import { broadcastServer } from '../bin/broadcast.mjs';

async function listen(server) {
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  return server.address().port;
}

test('private websocket checks origin and session, resumes, and stops on revocation', async t => {
  let revoked = false;
  const cursors = [];
  const app = createServer((request, response) => {
    if (request.headers.cookie !== 'session=owner' || revoked) return response.writeHead(401).end();
    const url = new URL(request.url, 'http://localhost');
    assert.equal(url.pathname, '/broadcast/announcements');
    const after = url.searchParams.get('after');
    cursors.push(after);
    response.writeHead(200, { 'content-type': 'application/json' });
    response.end(JSON.stringify(after === '19' ? [{ id: '20', message: 'Hello' }] : []));
  });
  const port = await listen(app);
  const origin = 'https://app.example';
  const gateway = broadcastServer({ appUrl: `http://127.0.0.1:${port}`, origin, pollMs: 10 });
  const wsPort = await listen(gateway);
  t.after(() => {
    gateway.close();
    app.closeAllConnections();
    app.close();
  });
  const url = `ws://127.0.0.1:${wsPort}/ws/announcements?after=19`;
  for (const [source, cookie, status] of [[origin, '', 401], ['https://foreign.example', 'session=owner', 403]]) {
    const ws = new WebSocket(url, { origin: source, headers: { cookie } });
    const [, response] = await once(ws, 'unexpected-response');
    assert.equal(response.statusCode, status);
    response.resume();
  }
  const ws = new WebSocket(url, { origin, headers: { cookie: 'session=owner' } });
  const [frame] = await once(ws, 'message');
  assert.deepEqual(JSON.parse(frame), { id: '20', message: 'Hello' });
  await new Promise(resolve => setTimeout(resolve, 40));
  revoked = true;
  const [code] = await once(ws, 'close');
  assert.equal(code, 1008);
  assert.ok(cursors.includes('20'));
});
