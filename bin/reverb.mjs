import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { createServer as httpServer, STATUS_CODES } from 'node:http';
import { createServer as httpsServer } from 'node:https';
import { pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';
import { WebSocketServer } from 'ws';
import { ReverbChannels, channelName, presenceChannel, secretMatches, signature, socketId } from './reverb-channels.mjs';

const identifier = /^[A-Za-z0-9_-]+$/;
const maxBufferSize = 2 ** 31 - 1;

function integer(value, name, minimum = 1, maximum = maxBufferSize) {
  if (typeof value === 'string' && /^[0-9]+$/.test(value)) value = Number(value);
  if (!Number.isSafeInteger(value) || value < minimum || value > maximum)
    throw new Error(`Invalid ${name}`);
  return value;
}

function routePrefix(value) {
  const clean = value.replace(/^\/+|\/+$/g, '');
  if (!clean) return '';
  if (clean.split('/').some(part => !/^[A-Za-z0-9._-]+$/.test(part) || part === '.' || part === '..'))
    throw new Error('Invalid Reverb server path');
  return '/' + clean;
}

function route(target, prefix) {
  const [path, ...query] = target.split('?');
  if (!path.startsWith(prefix + '/')) return null;
  return { path: path.slice(prefix.length), query: query.join('?') };
}

function browserOrigin(value) {
  try {
    const url = new URL(value);
    if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password ||
        url.pathname !== '/' || url.search || url.hash) return null;
    return url;
  } catch {
    return null;
  }
}

function originPolicy(values) {
  if (!Array.isArray(values) || values.some(value => typeof value !== 'string' || !value.trim()))
    throw new Error('Invalid Reverb allowed origins');
  const origins = values.map(value => value.trim());
  if (origins.includes('*')) return () => true;
  const matchers = origins.map(value => {
    if (value.includes('://')) {
      const allowed = browserOrigin(value);
      if (!allowed) throw new Error('Invalid Reverb allowed origin');
      return url => url.origin === allowed.origin;
    }
    if (!/^[a-z0-9.*_:\[\]-]+$/i.test(value)) throw new Error('Invalid Reverb allowed origin');
    const pattern = value.split('*')
      .map(part => part.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))
      .join('.*');
    const match = new RegExp(`^${pattern}$`, 'i');
    return url => match.test(url.hostname);
  });
  return value => {
    const url = browserOrigin(value);
    return url !== null && matchers.some(matches => matches(url));
  };
}

function application(app, debug) {
  const { id, key, secret, clientEvents = 'members' } = app;
  if (typeof id !== 'string' || !identifier.test(id) || typeof key !== 'string' ||
      !identifier.test(key) || typeof secret !== 'string' || secret.length === 0)
    throw new Error('Configure REVERB_APP_ID, REVERB_APP_KEY, and REVERB_APP_SECRET');
  if (!['members', 'all', 'none'].includes(clientEvents))
    throw new Error('Invalid Reverb client event policy');
  const maxMessageSize = integer(app.maxMessageSize ?? 10000, 'Reverb message limit');
  const config = {
    id, key, secret, clientEvents, maxMessageSize,
    activityTimeout: integer(app.activityTimeout ?? 30, 'Reverb activity timeout'),
    pingInterval: integer(app.pingInterval ?? 60, 'Reverb ping interval'),
    maxChannels: integer(app.maxChannels ?? 1000, 'Reverb channel limit'),
    rate: app.rate == null ? undefined : {
      attempts: integer(app.rate.attempts ?? 60, 'Reverb rate limit attempts'),
      seconds: integer(app.rate.seconds ?? 60, 'Reverb rate limit window'),
      terminate: app.rate.terminate === true,
    },
  };
  return {
    id, key, secret,
    allowsOrigin: originPolicy(app.allowedOrigins ?? ['*']),
    maxConnections: integer(app.maxConnections ?? 0, 'Reverb connection limit', 0),
    channels: new ReverbChannels(config, debug),
    sockets: new WebSocketServer({ noServer: true, maxPayload: maxMessageSize, perMessageDeflate: false }),
  };
}

function authenticate(app, method, pathname, query, body) {
  const parameters = new Map();
  for (const [name, value] of new URLSearchParams(query)) {
    const key = name.toLowerCase();
    if (!/^[a-z0-9_]+$/.test(key) || parameters.has(key) || /[&\x00-\x1f\x7f]/.test(value)) return null;
    parameters.set(key, value);
  }
  const proof = parameters.get('auth_signature');
  const stamp = parameters.get('auth_timestamp');
  if (parameters.get('auth_key') !== app.key || parameters.get('auth_version') !== '1.0' ||
      !stamp || !/^\d+$/.test(stamp) || Math.abs(Math.floor(Date.now() / 1000) - Number(stamp)) > 600)
    return null;
  const digest = body.length === 0 ? undefined : createHash('md5').update(body).digest('hex');
  if (parameters.get('body_md5') !== digest) return null;
  parameters.delete('auth_signature');
  const canonical = [...parameters.keys()].sort().map(key => `${key}=${parameters.get(key)}`).join('&');
  return secretMatches(proof, signature(app.secret, `${method}\n${pathname}\n${canonical}`)) ? parameters : null;
}

function event(body) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) return null;
  const { name, data, channel, socket_id: except } = body;
  if (typeof name !== 'string' || name.length === 0 || Buffer.byteLength(name) > 200 || typeof data !== 'string')
    return null;
  const channels = body.channels ?? [channel];
  if (!Array.isArray(channels) || channels.length === 0 || channels.length > 100 ||
      channels.some(item => typeof item !== 'string' || !channelName.test(item))) return null;
  if (except !== undefined && (typeof except !== 'string' || !socketId.test(except))) return null;
  return { name, data, channels, socket_id: except };
}

function json(response, status, data) {
  response.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
  response.end(JSON.stringify(data));
}

function reply(response, status, error) {
  return json(response, status, error ? { error } : {});
}

function decodeJson(body) {
  try {
    return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(body));
  } catch {
    return undefined;
  }
}

function publish(app, body, batch, response) {
  const contents = decodeJson(body);
  if (contents === undefined) return reply(response, 400, 'Invalid JSON payload');
  const entries = batch ? contents?.batch : [contents];
  if (!Array.isArray(entries) || entries.length === 0 || entries.length > 10)
    return reply(response, 400, 'Invalid event batch');
  const events = entries.map(event);
  if (events.some(entry => entry === null)) return reply(response, 400, 'Invalid event payload');
  for (const entry of events) app.channels.publish(entry);
  return reply(response, 200);
}

const infoFields = new Set(['occupied', 'user_count', 'subscription_count', 'cache']);

function channelFields(parameters) {
  const info = parameters.get('info');
  if (!info) return new Set();
  const fields = info.split(',').map(field => field.trim());
  return fields.every(field => infoFields.has(field)) ? new Set(fields) : null;
}

function pathValue(value) {
  try {
    return decodeURIComponent(value);
  } catch {
    return '';
  }
}

function channelList(app, parameters, response) {
  const prefix = parameters.get('filter_by_prefix') ?? '';
  const fields = channelFields(parameters);
  if (!fields || (prefix !== '' && !channelName.test(prefix)))
    return reply(response, 400, 'Invalid channel list options');
  if (fields.has('user_count') && !presenceChannel.test(prefix))
    return reply(response, 400, 'User counts require a presence channel prefix');
  return json(response, 200, { channels: app.channels.channelList(prefix, fields) });
}

function channelDetails(app, segment, parameters, response) {
  const name = pathValue(segment);
  const fields = channelFields(parameters);
  if (!fields || !channelName.test(name)) return reply(response, 400, 'Invalid channel details options');
  if (fields.has('user_count') && !presenceChannel.test(name))
    return reply(response, 400, 'Only presence channels have user counts');
  fields.add('occupied');
  return json(response, 200, app.channels.channelInfo(name, fields));
}

function channelUsers(app, segment, response) {
  const name = pathValue(segment);
  if (!channelName.test(name) || !presenceChannel.test(name))
    return reply(response, 400, 'Only presence channels have users');
  const users = app.channels.presenceUsers(name);
  return users === null ? reply(response, 404) : json(response, 200, { users });
}

function terminateUser(app, segment, body, response) {
  const user = pathValue(segment);
  if (user.length === 0 || user.length > 128) return reply(response, 400, 'Invalid user ID');
  if (body.length > 0) {
    const data = decodeJson(body);
    if (!data || typeof data !== 'object' || Array.isArray(data) || Object.keys(data).length !== 0)
      return reply(response, 400, 'User termination takes an empty body');
  }
  app.channels.terminateUser(user);
  return reply(response, 200);
}

const apiRoutes = [
  ['POST', /^(events|batch_events)$/, (app, path, _parameters, body, response) =>
    publish(app, body, path[1] === 'batch_events', response)],
  ['GET', /^channels$/, (app, _path, parameters, _body, response) =>
    channelList(app, parameters, response)],
  ['GET', /^channels\/([^/]+)$/, (app, path, parameters, _body, response) =>
    channelDetails(app, path[1], parameters, response)],
  ['GET', /^channels\/([^/]+)\/users$/, (app, path, _parameters, _body, response) =>
    channelUsers(app, path[1], response)],
  ['GET', /^connections$/, (app, _path, _parameters, _body, response) =>
    json(response, 200, { connections: app.channels.subscribedConnections() })],
  ['POST', /^users\/([^/]+)\/terminate_connections$/, (app, path, _parameters, body, response) =>
    terminateUser(app, path[1], body, response)],
];

function apiRoute(path) {
  const match = /^\/apps\/([A-Za-z0-9_-]+)\/(.+)$/.exec(path);
  if (!match) return null;
  for (const [method, pattern, handle] of apiRoutes) {
    const segments = pattern.exec(match[2]);
    if (segments) return { appId: match[1], method, handle, segments };
  }
  return null;
}

function readBody(request, response, limit, accept) {
  let size = 0;
  const chunks = [];
  const reject = () => {
    response.setHeader('Connection', 'close');
    reply(response, 413, 'Request body is too large');
  };
  request.on('error', () => {
    if (!response.headersSent && !response.destroyed) reply(response, 400, 'Request body could not be read');
  });
  if (Number(request.headers['content-length']) > limit) {
    reject();
    request.resume();
    return;
  }
  request.on('data', chunk => {
    if (response.writableEnded) return;
    size += chunk.length;
    if (size > limit) {
      chunks.length = 0;
      reject();
      return;
    }
    chunks.push(chunk);
  });
  request.on('end', () => {
    if (!response.writableEnded) accept(Buffer.concat(chunks, size));
  });
}

function denyUpgrade(socket, status) {
  socket.end(`HTTP/1.1 ${status} ${STATUS_CODES[status]}\r\nConnection: close\r\nContent-Length: 0\r\n\r\n`);
}

function closeApplication(app) {
  app.channels.close();
  return new Promise(resolve => {
    const timeout = setTimeout(() => {
      for (const ws of app.sockets.clients) ws.terminate();
    }, 1000);
    timeout.unref();
    app.sockets.close(() => {
      clearTimeout(timeout);
      resolve();
    });
  });
}

export function reverbServer({ apps, path = '', tls, maxRequestSize = 10000, debug = () => {} }) {
  if (!Array.isArray(apps) || apps.length === 0) throw new Error('Configure a Reverb application');
  const prefix = routePrefix(path);
  const limit = integer(maxRequestSize, 'Reverb request limit');
  const byId = new Map();
  const byKey = new Map();
  for (const settings of apps) {
    const app = application(settings, debug);
    if (byId.has(app.id) || byKey.has(app.key)) throw new Error('Duplicate Reverb application ID or key');
    byId.set(app.id, app);
    byKey.set(app.key, app);
  }
  let shutdown;
  const handle = (request, response) => {
    const target = route(request.url, prefix);
    if (request.method === 'GET' && target?.path === '/up') return reply(response, 200);
    const operation = apiRoute(target?.path ?? '');
    const app = operation ? byId.get(operation.appId) : undefined;
    if (!app) return reply(response, 404, 'Not found');
    if (request.method !== operation.method) {
      response.setHeader('Allow', operation.method);
      return reply(response, 405, 'Method not allowed');
    }
    if (shutdown) return reply(response, 503, 'Reverb is shutting down');
    return readBody(request, response, limit, body => {
      const parameters = authenticate(app, request.method, target.path, target.query, body);
      if (!parameters) return reply(response, 401, 'Invalid authentication signature');
      if (request.method === 'GET' && body.length > 0)
        return reply(response, 400, 'Channel queries take an empty body');
      return operation.handle(app, operation.segments, parameters, body, response);
    });
  };
  const timeouts = { headersTimeout: 10000, requestTimeout: 10000 };
  const server = tls ? httpsServer({ ...tls, ...timeouts }, handle) : httpServer(timeouts, handle);
  server.on('upgrade', (request, socket, head) => {
    socket.on('error', () => socket.destroy());
    if (shutdown) return denyUpgrade(socket, 503);
    const target = route(request.url, prefix);
    const match = /^\/app\/([A-Za-z0-9_-]+)$/.exec(target?.path ?? '');
    const app = match ? byKey.get(match[1]) : undefined;
    if (!app) return denyUpgrade(socket, 404);
    if (!app.allowsOrigin(request.headers.origin)) return denyUpgrade(socket, 403);
    if (app.maxConnections > 0 && app.channels.peers.size >= app.maxConnections)
      return denyUpgrade(socket, 429);
    return app.sockets.handleUpgrade(request, socket, head, ws => app.channels.connect(ws));
  });
  const heartbeat = setInterval(() => {
    const now = Date.now();
    for (const app of byId.values()) app.channels.sweep(now);
  }, 1000);
  heartbeat.unref();
  const close = server.close.bind(server);
  server.close = callback => {
    if (!shutdown) {
      clearInterval(heartbeat);
      shutdown = Promise.all([...byId.values()].map(closeApplication));
    }
    return close(error => { void shutdown.then(() => callback?.call(server, error)); });
  };
  return server;
}

function environmentFlag(name) {
  const value = process.env[name]?.toLowerCase();
  if (value === '1' || value === 'true') return true;
  if (value === undefined || value === '' || value === '0' || value === 'false') return false;
  throw new Error(`Invalid ${name}`);
}

function tlsOptions() {
  const certificate = process.env.REVERB_SERVER_TLS_CERT;
  const key = process.env.REVERB_SERVER_TLS_KEY;
  if (!certificate) {
    if (key) throw new Error('Configure REVERB_SERVER_TLS_CERT for the Reverb TLS key');
    return undefined;
  }
  try {
    const cert = readFileSync(certificate);
    return { cert, key: key ? readFileSync(key) : cert };
  } catch {
    throw new Error('Could not read the Reverb TLS certificate or key');
  }
}

function start() {
  try {
    process.loadEnvFile();
  } catch (error) {
    if (error.code !== 'ENOENT') throw new Error('Could not read the Reverb .env file');
  }
  let values;
  try {
    ({ values } = parseArgs({ options: {
      host: { type: 'string' }, port: { type: 'string' }, path: { type: 'string' }, debug: { type: 'boolean' },
    } }));
  } catch {
    throw new Error('Usage: node bin/reverb.mjs [--host=HOST] [--port=PORT] [--path=PREFIX] [--debug]');
  }
  const env = process.env;
  const host = values.host ?? (env.REVERB_SERVER_HOST || '127.0.0.1');
  const port = integer(values.port ?? (env.REVERB_SERVER_PORT || 6001), 'Reverb port', 0, 65535);
  const path = routePrefix(values.path ?? (env.REVERB_SERVER_PATH || ''));
  const tls = tlsOptions();
  const allowedOrigins = env.REVERB_APP_ALLOWED_ORIGINS?.split(',').map(origin => origin.trim()).filter(Boolean);
  const app = {
    id: env.REVERB_APP_ID,
    key: env.REVERB_APP_KEY,
    secret: env.REVERB_APP_SECRET,
    allowedOrigins: allowedOrigins?.length ? allowedOrigins : undefined,
    activityTimeout: env.REVERB_APP_ACTIVITY_TIMEOUT || undefined,
    pingInterval: env.REVERB_APP_PING_INTERVAL || undefined,
    maxMessageSize: env.REVERB_APP_MAX_MESSAGE_SIZE || undefined,
    maxConnections: env.REVERB_APP_MAX_CONNECTIONS || undefined,
    maxChannels: env.REVERB_APP_MAX_CHANNELS_PER_CONNECTION || undefined,
    clientEvents: env.REVERB_APP_ACCEPT_CLIENT_EVENTS_FROM || undefined,
    rate: environmentFlag('REVERB_APP_RATE_LIMITING_ENABLED') ? {
      attempts: env.REVERB_APP_RATE_LIMIT_MAX_ATTEMPTS || undefined,
      seconds: env.REVERB_APP_RATE_LIMIT_DECAY_SECONDS || undefined,
      terminate: environmentFlag('REVERB_APP_RATE_LIMIT_TERMINATE'),
    } : undefined,
  };
  const server = reverbServer({
    apps: [app], path, tls,
    maxRequestSize: env.REVERB_MAX_REQUEST_SIZE || undefined,
    debug: values.debug ? (...details) => console.error('Reverb', ...details) : undefined,
  });
  server.on('error', error => {
    console.error(`Could not run Reverb server (${error.code ?? 'unknown error'})`);
    process.exitCode = 1;
    server.close();
  });
  server.listen(port, host, () => {
    const address = server.address();
    const displayHost = host.includes(':') ? `[${host}]` : host;
    console.log(`Reverb running at ${tls ? 'wss' : 'ws'}://${displayHost}:${address.port}${path}`);
  });
  for (const signum of ['SIGINT', 'SIGTERM']) process.once(signum, () => server.close());
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  try {
    start();
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
