import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';
import { WebSocketServer, WebSocket } from 'ws';

const delay = (ms) => new Promise(resolve => setTimeout(resolve, ms));

export function broadcastServer({ appUrl, origin, pollMs = 1000 }) {
  const server = createServer((_request, response) => response.writeHead(404).end());
  const sockets = new WebSocketServer({ noServer: true, maxPayload: 1024, perMessageDeflate: false });
  const upstream = new URL('/broadcast/', appUrl);
  const expectedOrigin = new URL(origin).origin;

  server.on('upgrade', async (request, socket, head) => {
    socket.on('error', () => socket.destroy());
    const deny = (status) => socket.end(`HTTP/1.1 ${status}\r\nConnection: close\r\nContent-Length: 0\r\n\r\n`);
    if (request.headers.origin !== expectedOrigin) return deny('403 Forbidden');
    const match = /^\/ws\/([A-Za-z0-9_-]{1,100})(?:\?after=(0|[1-9][0-9]{0,17}))?$/.exec(request.url);
    if (!match) return deny('404 Not Found');
    const [, channel, after = '0'] = match;
    let cursor = after;
    const endpoint = new URL(channel, upstream);
    const fetchPage = async () => {
      endpoint.searchParams.set('after', cursor);
      return fetch(endpoint, {
        headers: { cookie: request.headers.cookie || '', accept: 'application/json' },
        signal: AbortSignal.timeout(5000), redirect: 'error',
      });
    };

    let response;
    try {
      response = await fetchPage();
    } catch {
      return deny('502 Bad Gateway');
    }
    if (!response.ok) {
      await response.body?.cancel();
      return deny(response.status === 401 ? '401 Unauthorized' : response.status === 403 ? '403 Forbidden' : '502 Bad Gateway');
    }
    if (socket.destroyed) {
      await response.body?.cancel();
      return;
    }
    sockets.handleUpgrade(request, socket, head, async client => {
      client.on('error', () => client.terminate());
      client.on('message', () => client.close(1008, 'Read-only subscription'));
      try {
        while (client.readyState === WebSocket.OPEN) {
          if (!response.ok) {
            await response.body?.cancel();
            client.close([401, 403].includes(response.status) ? 1008 : 1011, 'Subscription ended');
            break;
          }
          const events = await response.json();
          for (const event of events) {
            if (client.readyState !== WebSocket.OPEN) return;
            if (client.bufferedAmount > 256 * 1024) return client.close(1013, 'Reconnect with the last received ID');
            client.send(JSON.stringify(event));
            cursor = event.id;
          }
          if (events.length < 100) await delay(pollMs);
          if (client.readyState !== WebSocket.OPEN) return;
          response = await fetchPage();
        }
      } catch {
        client.close(1011, 'Broadcast service unavailable');
      }
    });
  });
  return server;
}

if (pathToFileURL(process.argv[1]).href === import.meta.url) {
  const server = broadcastServer({
    appUrl: process.env.BROADCAST_APP_URL || 'http://127.0.0.1:8080',
    origin: process.env.APP_URL || 'http://localhost:8080',
  });
  server.listen(Number(process.env.BROADCAST_PORT || 8081), process.env.BROADCAST_HOST || '127.0.0.1');
}
