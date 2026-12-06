import { echo } from '@inertiajs/react/echo';
import { configureEcho } from '@laravel/echo-react';
import Pusher from 'pusher-js';
import { csrfToken } from './session';

export function liveUpdates() {
  const key = import.meta.env.VITE_REVERB_APP_KEY;
  if (!key) return undefined;
  const tls = (import.meta.env.VITE_REVERB_SCHEME ?? 'https') === 'https';
  const port = Number(import.meta.env.VITE_REVERB_PORT ?? (tls ? 443 : 80));

  configureEcho<'reverb'>({
    broadcaster: 'reverb',
    Pusher,
    key,
    wsHost: import.meta.env.VITE_REVERB_HOST || window.location.hostname,
    wsPort: port,
    wssPort: port,
    forceTLS: tls,
    enabledTransports: ['ws', 'wss'],
    disableStats: true,
    withoutInterceptors: true,
    channelAuthorization: {
      customHandler({ socketId, channelName }, callback) {
        void (async () => {
          const csrf = await csrfToken();
          const authorization = await fetch('/broadcasting/auth', {
            method: 'POST',
            headers: {
              'Content-Type': 'application/json',
              'X-CSRF-Token': csrf,
              Accept: 'application/json',
            },
            body: JSON.stringify({ socket_id: socketId, channel_name: channelName }),
          });
          if (!authorization.ok) throw new Error('Channel authorization failed');
          return await authorization.json();
        })().then(data => callback(null, data),
          error => callback(error instanceof Error ? error : new Error('Channel authorization failed'), null));
      },
    },
  });
  return echo();
}
