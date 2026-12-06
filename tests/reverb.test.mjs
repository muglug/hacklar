import assert from 'node:assert/strict';
import { createHash, createHmac } from 'node:crypto';
import { on, once } from 'node:events';
import { test } from 'node:test';
import WebSocket from 'ws';
import { reverbServer } from '../bin/reverb.mjs';

const shop = { id: 'shop', key: 'shop-app', secret: 'shop-test-secret' };
const office = { id: 'office', key: 'office-app', secret: 'office-test-secret' };
const timeout = { timeout: 10000 };

function sign(secret, text) {
  return createHmac('sha256', secret).update(text).digest('hex');
}

async function fixture(t, { path = '', ...options }) {
  const server = reverbServer({ ...options, path });
  const sockets = new Set();
  t.after(async () => {
    for (const socket of sockets) socket.terminate();
    if (!server.listening) return;
    await new Promise((resolve, reject) => {
      server.close(error => error ? reject(error) : resolve());
      server.closeAllConnections();
    });
  });
  const listening = once(server, 'listening', { signal: t.signal });
  server.listen(0, '127.0.0.1');
  await listening;
  const host = `127.0.0.1:${server.address().port}`;

  function socketFor(app, origin) {
    const socket = new WebSocket(
      `ws://${host}${path}/app/${app.key}?protocol=7&client=js&version=8.6.0`,
      { origin, handshakeTimeout: 3000, perMessageDeflate: false },
    );
    sockets.add(socket);
    socket.once('close', () => sockets.delete(socket));
    return socket;
  }

  function request(app, endpoint, {
    method = 'GET', payload, parameters = {}, secret = app.secret,
    signingMethod = method, timestamp = Math.floor(Date.now() / 1000), signed = true,
  } = {}) {
    const route = `/apps/${app.id}/${endpoint}`;
    const body = payload === undefined ? undefined : JSON.stringify(payload);
    const query = new URLSearchParams(parameters);
    if (signed) {
      query.set('auth_version', '1.0');
      query.set('auth_key', app.key);
      query.set('auth_timestamp', String(timestamp));
      if (body !== undefined) query.set('body_md5', createHash('md5').update(body).digest('hex'));
      const canonical = [...query].map(([key, value]) => `${key.toLowerCase()}=${value}`).sort().join('&');
      query.set('auth_signature', sign(secret, `${signingMethod}\n${route}\n${canonical}`));
    }
    return fetch(`http://${host}${path}${route}?${query}`, {
      method,
      headers: body === undefined ? undefined : { 'content-type': 'application/json' },
      body,
      signal: AbortSignal.any([t.signal, AbortSignal.timeout(3000)]),
    });
  }

  return {
    async connect(app, origin) {
      const socket = socketFor(app, origin);
      const frames = on(socket, 'message', { signal: t.signal, close: ['close'] });
      const next = async (event, channel) => {
        const { done, value } = await frames.next();
        assert.ok(!done, `Socket closed while waiting for ${event}`);
        const frame = JSON.parse(value[0].toString());
        assert.equal(frame.event, event);
        if (channel !== undefined) assert.equal(frame.channel, channel);
        return frame;
      };
      const established = JSON.parse((await next('pusher:connection_established')).data);
      assert.match(established.socket_id, /^\d+\.\d+$/);
      return {
        socket,
        id: established.socket_id,
        activityTimeout: established.activity_timeout,
        next,
        send: frame => socket.send(JSON.stringify(frame)),
      };
    },
    async rejectedUpgrade(app, origin) {
      const socket = socketFor(app, origin);
      socket.on('error', () => {});
      const [, response] = await once(socket, 'unexpected-response', { signal: t.signal });
      response.resume();
      socket.terminate();
      return response.statusCode;
    },
    request,
    publish: (app, payload, { operation = 'events', secret = app.secret } = {}) =>
      request(app, operation, { method: 'POST', payload, secret }),
  };
}

async function subscribe(peer, channel, authorization = {}) {
  peer.send({ event: 'pusher:subscribe', data: { channel, ...authorization } });
  return JSON.parse((await peer.next('pusher_internal:subscription_succeeded', channel)).data);
}

async function ping(peer) {
  peer.send({ event: 'pusher:ping', data: {} });
  assert.deepEqual(JSON.parse((await peer.next('pusher:pong')).data), {});
}

function presenceAuth(app, peer, channel, userId, userInfo) {
  const channelData = JSON.stringify({ user_id: userId, user_info: userInfo });
  return {
    channel_data: channelData,
    auth: `${app.key}:${sign(app.secret, `${peer.id}:${channel}:${channelData}`)}`,
  };
}

async function jsonReply(pending, status = 200) {
  const response = await pending;
  assert.equal(response.status, status);
  return response.json();
}

test('signed channel queries report occupancy, requested counts, and cached data', timeout, async t => {
  const relay = await fixture(t, { path: '/realtime', apps: [shop, office] });
  const first = await relay.connect(shop);
  const second = await relay.connect(shop);
  await relay.connect(shop);
  const presence = 'presence-crew';
  const publicChannel = 'orders=new';
  await subscribe(first, publicChannel);
  await subscribe(first, presence, presenceAuth(shop, first, presence, 'member', { label: 'Private profile' }));
  await subscribe(second, presence, presenceAuth(shop, second, presence, 'member', {}));

  assert.deepEqual(await jsonReply(relay.request(shop, 'channels')), {
    channels: { [publicChannel]: {}, [presence]: {} },
  });
  assert.deepEqual(await jsonReply(relay.request(office, 'channels')), { channels: {} });
  assert.deepEqual(await jsonReply(relay.request(shop, 'channels', {
    parameters: { filter_by_prefix: 'presence-', info: 'user_count' },
  })), { channels: { [presence]: { user_count: 1 } } });
  assert.deepEqual(await jsonReply(relay.request(shop, `channels/${encodeURIComponent(publicChannel)}`, {
    parameters: { info: 'subscription_count' },
  })), { occupied: true, subscription_count: 1 });
  assert.deepEqual(await jsonReply(relay.request(shop, `channels/${presence}/users`)), {
    users: [{ id: 'member' }],
  });
  assert.deepEqual(await jsonReply(relay.request(shop, 'channels/presence-absent/users'), 404), {});
  await jsonReply(relay.request(shop, `channels/${encodeURIComponent(publicChannel)}/users`), 400);
  await jsonReply(relay.request(shop, 'channels', { parameters: { info: 'user_count' } }), 400);
  await jsonReply(relay.request(shop, `channels/${presence}`, { parameters: { info: 'occupied,invalid' } }), 400);
  await jsonReply(relay.request(shop, 'channels/invalid%2Fchannel'), 400);
  assert.deepEqual(await jsonReply(relay.request(shop, 'connections')), { connections: 2 });

  const cache = { event: 'PriceChanged', channel: 'cache-prices', data: '{"price":8}' };
  await jsonReply(relay.publish(shop, { channel: cache.channel, name: cache.event, data: cache.data }));
  assert.deepEqual(await jsonReply(relay.request(shop, `channels/${cache.channel}`, {
    parameters: { info: 'cache, subscription_count' },
  })), { occupied: false, subscription_count: 0, cache });
  assert.deepEqual(await jsonReply(relay.request(shop, 'channels', {
    parameters: { filter_by_prefix: 'cache-', info: 'cache' },
  })), { channels: {} });
  assert.deepEqual(await jsonReply(relay.request(office, `channels/${cache.channel}`, {
    parameters: { info: 'cache' },
  })), { occupied: false });
});

test('channel administration authenticates the method, application, and timestamp', timeout, async t => {
  const relay = await fixture(t, { apps: [shop, office] });
  await jsonReply(relay.request(shop, 'channels', { signed: false }), 401);
  await jsonReply(relay.request(office, 'channels', { secret: shop.secret }), 401);
  await jsonReply(relay.request(shop, 'channels', { signingMethod: 'POST' }), 401);
  await jsonReply(relay.request(shop, 'channels', { timestamp: Math.floor(Date.now() / 1000) - 601 }), 401);
  await jsonReply(relay.request(shop, 'channels', { method: 'POST' }), 405);
  await jsonReply(relay.request({ ...shop, id: 'unknown' }, 'channels'), 404);
});

test('signed presence termination closes all matching sockets in its application', timeout, async t => {
  const relay = await fixture(t, { path: '/realtime', apps: [shop, office] });
  const first = await relay.connect(shop);
  const otherTab = await relay.connect(shop);
  const observer = await relay.connect(shop);
  const otherApp = await relay.connect(office);
  const user = 'member/é+1';
  const shared = 'presence-crew';
  const separate = 'presence-project';
  for (const [app, peer, name, id] of [
    [shop, first, shared, user],
    [shop, otherTab, shared, user],
    [shop, otherTab, separate, user],
    [shop, observer, shared, 'observer'],
    [office, otherApp, shared, user],
  ]) {
    await subscribe(peer, name, presenceAuth(app, peer, name, id, {}));
  }
  const endpoint = `users/${encodeURIComponent(user)}/terminate_connections`;
  await jsonReply(relay.request(shop, endpoint, { method: 'POST', signingMethod: 'GET' }), 401);
  await jsonReply(relay.request(shop, endpoint, { method: 'POST', payload: { unexpected: true } }), 400);
  assert.equal(first.socket.readyState, WebSocket.OPEN);
  assert.equal(otherTab.socket.readyState, WebSocket.OPEN);

  const firstClosed = once(first.socket, 'close', { signal: t.signal });
  const secondClosed = once(otherTab.socket, 'close', { signal: t.signal });
  assert.deepEqual(await jsonReply(relay.request(shop, endpoint, { method: 'POST' })), {});
  for (const [code] of await Promise.all([firstClosed, secondClosed])) assert.equal(code, 1000);
  const removed = await observer.next('pusher_internal:member_removed', shared);
  assert.deepEqual(JSON.parse(removed.data), { user_id: user });
  assert.deepEqual(await jsonReply(relay.request(shop, `channels/${separate}`)), { occupied: false });
  assert.deepEqual(await jsonReply(relay.request(shop, `channels/${shared}/users`)), { users: [{ id: 'observer' }] });
  assert.deepEqual(await jsonReply(relay.request(office, `channels/${shared}/users`)), { users: [{ id: user }] });
  await ping(observer);
  await ping(otherApp);
  assert.deepEqual(await jsonReply(relay.request(shop, endpoint, { method: 'POST', payload: {} })), {});
});

test('signed HTTP publication respects socket exclusion and application boundaries', timeout, async t => {
  const relay = await fixture(t, {
    path: '/realtime',
    apps: [{ ...shop, activityTimeout: 90 }, office],
  });
  const sender = await relay.connect(shop);
  const recipient = await relay.connect(shop);
  const unrelated = await relay.connect(office);
  assert.equal(sender.activityTimeout, 90);
  assert.notEqual(sender.id, recipient.id);

  const channel = 'orders';
  for (const peer of [sender, recipient, unrelated]) {
    assert.deepEqual(await subscribe(peer, channel), {});
  }
  const data = JSON.stringify({ text: 'Café order', ready: true });
  const posted = await relay.publish(shop, { name: 'OrderPlaced', channels: [channel], data });
  assert.equal(posted.status, 200);
  assert.deepEqual(await posted.json(), {});
  assert.equal((await sender.next('OrderPlaced', channel)).data, data);
  assert.equal((await recipient.next('OrderPlaced', channel)).data, data);
  await ping(unrelated);

  const excluded = await relay.publish(shop, {
    name: 'OrderUpdated', channel, data, socket_id: sender.id,
  });
  assert.equal(excluded.status, 200);
  await excluded.json();
  assert.equal((await recipient.next('OrderUpdated', channel)).data, data);
  // A protocol ping is a barrier on the recipient's ordered stream.
  await ping(sender);
  await ping(unrelated);

  const invalid = await relay.publish(shop, {
    name: 'OrderRejected', channels: [channel], data,
  }, { secret: 'wrong-test-secret' });
  assert.equal(invalid.status, 401);
  await invalid.text();
  await ping(sender);
  await ping(recipient);
});

test('presence accounts for unique members and binds whispers to authorized identity', timeout, async t => {
  const relay = await fixture(t, { apps: [{ ...shop, clientEvents: 'members' }] });
  const alice = await relay.connect(shop);
  const bob = await relay.connect(shop);
  const aliceOtherTab = await relay.connect(shop);
  const visitor = await relay.connect(shop);
  const channel = 'presence-team';
  const aliceInfo = { name: 'Alice' };
  const bobInfo = { name: 'Bob' };
  assert.deepEqual(await subscribe(alice, 'private-team', {
    auth: `${shop.key}:${sign(shop.secret, `${alice.id}:private-team`)}`,
  }), {});
  assert.deepEqual(await subscribe(alice, channel, presenceAuth(shop, alice, channel, 'alice', aliceInfo)), {
    presence: { ids: ['alice'], hash: { alice: aliceInfo }, count: 1 },
  });
  const roster = {
    presence: { ids: ['alice', 'bob'], hash: { alice: aliceInfo, bob: bobInfo }, count: 2 },
  };
  assert.deepEqual(await subscribe(bob, channel, presenceAuth(shop, bob, channel, 'bob', bobInfo)), roster);
  const added = await alice.next('pusher_internal:member_added', channel);
  assert.deepEqual(JSON.parse(added.data), { user_id: 'bob', user_info: bobInfo });

  const duplicate = presenceAuth(shop, aliceOtherTab, channel, 'alice', { name: 'Second tab' });
  assert.deepEqual(await subscribe(aliceOtherTab, channel, duplicate), roster);
  await ping(alice);
  await ping(bob);

  aliceOtherTab.send({ event: 'client-typing', channel, data: { active: true }, user_id: 'bob' });
  for (const peer of [alice, bob]) {
    const incoming = await peer.next('client-typing', channel);
    assert.equal(incoming.user_id, 'alice');
    assert.deepEqual(JSON.parse(incoming.data), { active: true });
  }
  await ping(aliceOtherTab);

  visitor.send({ event: 'pusher:subscribe', data: { channel: 'private-team', auth: `${shop.key}:invalid` } });
  assert.equal(JSON.parse((await visitor.next('pusher:error')).data).code, 4009);
  visitor.send({ event: 'client-typing', channel, data: { active: false } });
  assert.equal(JSON.parse((await visitor.next('pusher:error')).data).code, 4009);
  await ping(alice);
  await ping(bob);

  aliceOtherTab.send({ event: 'pusher:unsubscribe', data: { channel } });
  await ping(aliceOtherTab);
  await ping(bob);
  alice.socket.close();
  const removed = await bob.next('pusher_internal:member_removed', channel);
  assert.deepEqual(JSON.parse(removed.data), { user_id: 'alice' });
});

test('cache channels report misses and replay the most recent signed event', timeout, async t => {
  const relay = await fixture(t, { apps: [shop] });
  const first = await relay.connect(shop);
  const channel = 'cache-prices';
  await subscribe(first, channel);
  await first.next('pusher:cache_miss', channel);

  const batch = [3, 5].map(price => ({ name: 'Price', channel, data: JSON.stringify({ price }) }));
  const response = await relay.publish(shop, { batch }, { operation: 'batch_events' });
  assert.equal(response.status, 200);
  await response.json();
  assert.deepEqual(JSON.parse((await first.next('Price', channel)).data), { price: 3 });
  assert.deepEqual(JSON.parse((await first.next('Price', channel)).data), { price: 5 });

  const late = await relay.connect(shop);
  await subscribe(late, channel);
  assert.deepEqual(JSON.parse((await late.next('Price', channel)).data), { price: 5 });
  await ping(late);
});

test('WebSocket upgrades enforce allowed origins and peers have a frame rate limit', timeout, async t => {
  const relay = await fixture(t, { apps: [{
    ...shop,
    allowedOrigins: ['https://shop.example.test:8443', '*.teams.example.test'],
    rate: { attempts: 2, seconds: 30, terminate: true },
  }] });
  assert.equal(await relay.rejectedUpgrade(shop, 'https://shop.example.test'), 403);
  assert.equal(await relay.rejectedUpgrade(shop), 403);

  const peer = await relay.connect(shop, 'https://billing.teams.example.test');
  await ping(peer);
  await ping(peer);
  const closed = once(peer.socket, 'close', { signal: t.signal });
  peer.send({ event: 'pusher:ping', data: {} });
  assert.equal(JSON.parse((await peer.next('pusher:error')).data).code, 4301);
  assert.equal((await closed)[0], 4301);

  const fresh = await relay.connect(shop, 'https://shop.example.test:8443');
  await ping(fresh);
});
