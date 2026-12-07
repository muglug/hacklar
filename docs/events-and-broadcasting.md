# Events and broadcasting

## Events

An `Events<T>` dispatcher can register a durable listener with `listenQueued`, a stable job name and an event encoder and decoder. Use `listenAtDispatch` for transaction-aware listeners and `listenAfterCommit` for listeners that need committed rows. A queued listener can supply a predicate, middleware, and a debounce key. `background` schedules an event on the request’s deferred work list. Tests can record all or selected dispatches with `Testing\FakeEvents`. Register the listener on both the sending and worker processes. Pass the transaction to `dispatch` to roll back queued listeners with the triggering write, or use `afterCommit` to delay all listeners until commit.

## Server-sent events and the WebSocket gateway

Run `npm run broadcast` to serve WebSocket subscriptions. Reverse-proxy `/ws/` on the application origin to the gateway's loopback listener (default port 8081), preserving WebSocket upgrade headers. `APP_URL` supplies the allowed browser origin and `BROADCAST_APP_URL` identifies the internal HHVM server. Authenticated clients can connect to `/ws/announcements` or their own `/ws/user-<sha256(identity)>` channel. Each frame includes a string `id` and `message`. Pass the last received ID in `?after=ID` to resume. The gateway checks the session and channel policy on each poll and closes revoked subscriptions. `/events` continues to serve EventSource clients.

## Reverb and Pusher-compatible broadcasting

For local development, set `REVERB_APP_ID`, `REVERB_APP_KEY`, and `REVERB_APP_SECRET` in `.env` and run `reverb:start` through Artisan or `npm run reverb`. The bundled server uses Node and listens on `127.0.0.1:6001`. It handles public, private, presence, and cache channels, and relays client whispers among subscribed private or presence members. Use `--host`, `--port`, `--path`, or `--debug` for local overrides. `REVERB_APP_ALLOWED_ORIGINS` restricts the browser origins that can connect. `REVERB_APP_ACCEPT_CLIENT_EVENTS_FROM=none` disables whispers. The bundled server keeps connection state in one process. For a separate compatible server, `make realtime` starts Soketi using Docker Compose.

The local server accepts signed Pusher HTTP API requests for publication, channel and cache details, presence rosters, and connection counts. The signed user termination endpoint closes all matching connections within the selected application. [Pusher HTTP API reference](https://pusher.com/docs/channels/library_auth_reference/rest-api/)

Set `BROADCAST_CONNECTION=reverb`, `REVERB_URL` (the server's HTTP origin), `REVERB_APP_ID`, `REVERB_APP_KEY` and `REVERB_APP_SECRET` to send the announcement job to a Reverb or Pusher-compatible server. Its browser WebSocket endpoint and public app key belong in the Echo client configuration. Configure Echo's channel authorization endpoint as `/broadcasting/auth` and send the logged-in session's `X-CSRF-Token`. The endpoint signs private and presence subscriptions for the authenticated principal. Presence membership uses an opaque principal hash.

Announcements use event name `Announcement` on `private-announcements` and `presence-announcements`. Set `VITE_REVERB_APP_KEY`, `VITE_REVERB_HOST`, `VITE_REVERB_PORT`, and `VITE_REVERB_SCHEME` when building the live Inertia example. Sign in before opening the directory to authorize its private channel. `InertiaProp` accepts a `live` option with channel listeners, event names, and an optional throttle. A broadcast with `__inertia.props` updates the affected props directly. An event without that data triggers a partial reload. The client releases private subscriptions when the page changes. For an individual event, use `broadcast:send CHANNEL EVENT JSON [EXCLUDE_SOCKET]`. The server signs the body and can exclude the originating socket.

Resolve `EventBroadcasts` to attach broadcasts to typed events with `listen` or dispatch a one-off message with `send`. Messages carry channel names, an event name, and a payload. `send` queues delivery, and `sendNow` publishes directly. Both wait for commit when given a transaction. `toOthers` uses Echo's `X-Socket-ID` to exclude the originating connection on Reverb. Set `BROADCAST_QUEUE_CONNECTION` or `BROADCAST_QUEUE` to route queued broadcasts. `Testing\FakeBroadcasts` records committed broadcasts while ordinary event listeners continue to run.

[Back to the documentation index](README.md)
