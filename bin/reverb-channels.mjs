import { createHmac, randomInt, timingSafeEqual } from 'node:crypto';
import { WebSocket } from 'ws';

export const channelName = /^[A-Za-z0-9_=@,.;-]{1,164}$/;
export const socketId = /^[0-9]+\.[0-9]+$/;
export const presenceChannel = /^presence-/;
const cachedChannel = /^(?:(?:private|presence)-)?cache-/;
const restrictedChannel = /^(?:private|presence)-/;
const cacheLifetime = 30 * 60 * 1000;
const cacheCapacity = 1000;

export function signature(secret, text) {
  return createHmac('sha256', secret).update(text).digest('hex');
}

export function secretMatches(provided, expected) {
  if (typeof provided !== 'string') return false;
  const left = Buffer.from(provided);
  const right = Buffer.from(expected);
  return left.length === right.length && timingSafeEqual(left, right);
}

function message(event, data, channel, userId) {
  const frame = { event, data: typeof data === 'string' ? data : JSON.stringify(data) };
  if (channel !== undefined) frame.channel = channel;
  if (userId !== undefined) frame.user_id = userId;
  return JSON.stringify(frame);
}

function send(peer, frame) {
  if (peer.ws.readyState !== WebSocket.OPEN) return;
  if (peer.ws.bufferedAmount > 256 * 1024) {
    peer.ws.close(1013, 'Client is not reading');
    return;
  }
  peer.ws.send(frame);
}

function presenceMember(channelData) {
  if (typeof channelData !== 'string') return null;
  try {
    const { user_id: id, user_info: info = {} } = JSON.parse(channelData);
    if (typeof id !== 'string' && !Number.isSafeInteger(id)) return null;
    if (String(id).length === 0 || String(id).length > 128) return null;
    return { id: String(id), info };
  } catch {
    return null;
  }
}

export class ReverbChannels {
  channels = new Map();
  cached = new Map();
  peers = new Map();

  constructor(config, debug) {
    this.config = config;
    this.debug = debug;
  }

  connect(ws) {
    let id;
    do {
      id = randomInt(1, 2 ** 30) + '.' + randomInt(1, 2 ** 30);
    } while (this.peers.has(id));
    const peer = { id, ws, members: new Map(), seen: Date.now(), window: 0, attempts: 0 };
    this.peers.set(id, peer);
    this.debug('connected', this.config.id, peer.id);
    send(peer, message('pusher:connection_established', {
      socket_id: peer.id, activity_timeout: this.config.activityTimeout,
    }));
    ws.on('message', (bytes, binary) => this.receive(peer, bytes, binary));
    ws.on('pong', () => { peer.seen = Date.now(); });
    ws.on('error', () => ws.terminate());
    ws.on('close', () => {
      for (const name of peer.members.keys()) this.unsubscribe(peer, name);
      this.peers.delete(peer.id);
      this.debug('disconnected', this.config.id, peer.id);
    });
  }

  error(peer, code, text) {
    this.debug('protocol error', this.config.id, peer.id, code, text);
    send(peer, message('pusher:error', { code, message: text }));
  }

  receive(peer, bytes, binary) {
    if (peer.ws.readyState !== WebSocket.OPEN) return;
    const now = Date.now();
    peer.seen = now;
    const rate = this.config.rate;
    if (rate) {
      if (now >= peer.window) {
        peer.window = now + rate.seconds * 1000;
        peer.attempts = 0;
      }
      if (peer.attempts >= rate.attempts) {
        this.error(peer, 4301, 'Rate limit exceeded');
        if (rate.terminate) peer.ws.close(4301, 'Rate limit exceeded');
        return;
      }
      peer.attempts++;
    }
    if (binary || bytes.length > this.config.maxMessageSize)
      return this.error(peer, 4009, 'Invalid message size or format');

    let frame;
    try {
      frame = JSON.parse(bytes.toString());
    } catch {
      return this.error(peer, 4009, 'Invalid JSON message');
    }
    const event = frame?.event;
    if (event === 'pusher:ping') return send(peer, message('pusher:pong', {}));
    if (event === 'pusher:pong') return;
    if (event === 'pusher:subscribe') return this.subscribe(peer, frame.data);
    if (event === 'pusher:unsubscribe') return this.unsubscribe(peer, frame.data?.channel);
    if (typeof event === 'string' && /^client-[A-Za-z0-9_.:-]{1,193}$/.test(event))
      return this.whisper(peer, frame);
    return this.error(peer, 4009, 'Unknown event');
  }

  subscribe(peer, data) {
    const name = data?.channel;
    if (typeof name !== 'string' || !channelName.test(name))
      return this.error(peer, 4009, 'Invalid channel');
    if (peer.members.has(name)) return;
    if (peer.members.size >= this.config.maxChannels)
      return this.error(peer, 4009, 'Too many subscriptions');
    let member = null;
    if (presenceChannel.test(name)) {
      member = presenceMember(data.channel_data);
      if (!member) return this.error(peer, 4009, 'Invalid presence data');
    }
    if (restrictedChannel.test(name)) {
      const text = peer.id + ':' + name + (member ? ':' + data.channel_data : '');
      const expected = this.config.key + ':' + signature(this.config.secret, text);
      if (!secretMatches(data.auth, expected))
        return this.error(peer, 4009, 'Invalid channel authorization');
    }

    let subscribers = this.channels.get(name);
    if (!subscribers) {
      subscribers = new Map();
      this.channels.set(name, subscribers);
    }
    let presence;
    if (member) {
      const users = new Map();
      for (const prior of subscribers.values()) users.set(prior.id, prior.info);
      if (!users.has(member.id)) {
        this.fanout(name, 'pusher_internal:member_added', { user_id: member.id, user_info: member.info });
        users.set(member.id, member.info);
      } else {
        member.info = users.get(member.id);
      }
      presence = { ids: [...users.keys()], hash: Object.fromEntries(users), count: users.size };
    }
    subscribers.set(peer, member);
    peer.members.set(name, member);
    send(peer, message('pusher_internal:subscription_succeeded', presence ? { presence } : {}, name));
    if (cachedChannel.test(name)) {
      const cached = this.cachedEvent(name);
      if (cached) send(peer, cached.frame);
      else send(peer, message('pusher:cache_miss', {}, name));
    }
    this.debug('subscribed', this.config.id, peer.id, name);
  }

  unsubscribe(peer, name) {
    if (!peer.members.has(name)) return;
    const member = peer.members.get(name);
    peer.members.delete(name);
    const subscribers = this.channels.get(name);
    subscribers.delete(peer);
    if (subscribers.size === 0) this.channels.delete(name);
    if (member && ![...subscribers.values()].some(other => other.id === member.id))
      this.fanout(name, 'pusher_internal:member_removed', { user_id: member.id });
    this.debug('unsubscribed', this.config.id, peer.id, name);
  }

  whisper(peer, { channel, event, data }) {
    const mode = this.config.clientEvents;
    if (typeof channel !== 'string' || !channelName.test(channel) || !restrictedChannel.test(channel) ||
        mode === 'none' || (mode === 'members' && !peer.members.has(channel)))
      return this.error(peer, 4009, 'Client event is not allowed');
    if (data === undefined) return this.error(peer, 4009, 'Client event requires data');
    this.fanout(channel, event, data, peer.id, peer.members.get(channel)?.id);
    this.debug('client event', this.config.id, peer.id, channel, event);
  }

  publish({ channels, name, data, socket_id: except }) {
    for (const channel of new Set(channels)) {
      const frame = this.fanout(channel, name, data, except);
      if (cachedChannel.test(channel)) {
        this.cached.delete(channel);
        if (this.cached.size >= cacheCapacity) this.cached.delete(this.cached.keys().next().value);
        this.cached.set(channel, { until: Date.now() + cacheLifetime, frame });
      }
      this.debug('published', this.config.id, channel, name);
    }
  }

  fanout(channel, event, data, except, userId) {
    const frame = message(event, data, channel, userId);
    for (const peer of this.channels.get(channel)?.keys() ?? []) {
      if (peer.id !== except) send(peer, frame);
    }
    return frame;
  }

  cachedEvent(name) {
    const event = this.cached.get(name);
    return event && event.until > Date.now() ? event : null;
  }

  channelInfo(name, fields) {
    const subscribers = this.channels.get(name);
    const cached = this.cachedEvent(name);
    const details = {};
    if (fields.has('occupied')) details.occupied = Boolean(subscribers?.size);
    if (!subscribers && !cached) return details;
    if (fields.has('user_count') && presenceChannel.test(name))
      details.user_count = this.presenceUsers(name)?.length ?? 0;
    if (fields.has('subscription_count') && !presenceChannel.test(name))
      details.subscription_count = subscribers?.size ?? 0;
    if (fields.has('cache') && cached) details.cache = JSON.parse(cached.frame);
    return details;
  }

  channelList(prefix, fields) {
    const names = [...this.channels.keys()].filter(name => name.startsWith(prefix)).sort();
    return Object.fromEntries(names.map(name => [name, this.channelInfo(name, fields)]));
  }

  presenceUsers(name) {
    if (!presenceChannel.test(name)) return null;
    const subscribers = this.channels.get(name);
    if (!subscribers) return this.cachedEvent(name) ? [] : null;
    const ids = new Set();
    for (const member of subscribers.values()) ids.add(member.id);
    return [...ids].map(id => ({ id }));
  }

  subscribedConnections() {
    let count = 0;
    for (const peer of this.peers.values()) {
      if (peer.members.size > 0) count++;
    }
    return count;
  }

  terminateUser(user) {
    const closing = [];
    for (const peer of this.peers.values()) {
      if ([...peer.members.values()].some(member => member?.id === user)) closing.push(peer);
    }
    for (const peer of closing) peer.ws.close(1000, 'User connection terminated');
    for (const peer of closing) {
      for (const name of peer.members.keys()) this.unsubscribe(peer, name);
    }
  }

  sweep(now) {
    const interval = this.config.pingInterval * 1000;
    for (const peer of this.peers.values()) {
      if (now - peer.seen >= 2 * interval) peer.ws.terminate();
      else if (now - peer.seen >= interval && peer.ws.readyState === WebSocket.OPEN) peer.ws.ping();
    }
    for (const [name, cached] of this.cached) {
      if (cached.until <= now) this.cached.delete(name);
    }
  }

  close() {
    for (const peer of this.peers.values()) peer.ws.close(1001, 'Server shutting down');
  }
}
