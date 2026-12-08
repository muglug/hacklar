# Events and broadcasting

## Events

An `Events<T>` dispatcher can register a durable listener with `listenQueued`, a stable job name and an event encoder and decoder. Use `listenAtDispatch` for transaction-aware listeners and `listenAfterCommit` for listeners that need committed rows. A queued listener can supply a predicate, middleware, and a debounce key. `background` schedules an event on the request’s deferred work list. Tests can record all or selected dispatches with `Testing\FakeEvents`. Register the listener on both the sending and worker processes. Pass the transaction to `dispatch` to roll back queued listeners with the triggering write, or use `afterCommit` to delay all listeners until commit.

## Server-sent events and the WebSocket gateway

Run `npm run broadcast` to serve WebSocket subscriptions. Reverse-proxy `/ws/` on the application origin to the gateway's loopback listener (default port 8081), preserving WebSocket upgrade headers. `APP_URL` supplies the allowed browser origin and `BROADCAST_APP_URL` identifies the internal HHVM server. Authenticated clients can connect to `/ws/announcements` or their own `/ws/user-<sha256(identity)>` channel. Each frame includes a string `id` and `message`. Pass the last received ID in `?after=ID` to resume. The gateway checks the session and channel policy on each poll and closes revoked subscriptions. `/events` continues to serve EventSource clients.

## Reverb and Pusher-compatible broadcasting

For local development, set `REVERB_APP_ID`, `REVERB_APP_KEY`, and `REVERB_APP_SECRET` in `.env` and run `reverb:start` through Artisan or `npm run reverb`. The bundled server uses Node and listens on `127.0.0.1:6001`. It handles public, private, presence, and cache channels, and relays client whispers among subscribed private or presence members. Use `--host`, `--port`, `--path`, or `--debug` for local overrides. `REVERB_APP_ALLOWED_ORIGINS` restricts the browser origins that can connect. `REVERB_APP_ACCEPT_CLIENT_EVENTS_FROM=none` disables whispers. The bundled server keeps connection state in one process. For a separate compatible server, `make realtime` starts Soketi using Docker Compose.

The local server accepts signed Pusher HTTP API requests for publication, channel and cache details, presence rosters, and connection counts. The signed user termination endpoint closes all matching connections within the selected application. [Pusher HTTP API reference](https://pusher.com/docs/channels/library_auth_reference/rest-api/)

## Broadcasting

Broadcasting is Laravel's `Illuminate\Broadcasting`. The example builds a `BroadcastManager` from the environment (`broadcastManager()` in `example/runtime.hack`) and binds it as `Contracts\Broadcasting\Factory`. `BROADCAST_CONNECTION` picks the connection:

- `database` (the default): the example's `DatabaseBroadcaster` driver, registered with `extend('database')`. It stores each event in `lara_broadcasts` under the channel name without its `private-` or `presence-` prefix. `GET /broadcast/{channel}?after=ID` returns stored events and `/events` streams the announcements channel to EventSource clients; each message is the JSON `{"event": ..., "data": ...}` (the stream sends it as the `data:` line). When `REVERB_APP_KEY` is set, browsers subscribe through Reverb, so the driver lets the `reverb` connection sign `/broadcasting/auth` responses.
- `reverb`: Laravel's Pusher broadcaster over the Pusher HTTP API, for a Reverb or Pusher-compatible server. Set `REVERB_URL` (the server's HTTP origin, or `REVERB_SCHEME`, `REVERB_HOST` and `REVERB_PORT`), `REVERB_APP_ID`, `REVERB_APP_KEY` and `REVERB_APP_SECRET`. Its browser WebSocket endpoint and public app key belong in the Echo client configuration.
- `log` and `discard` (Laravel's `null` driver).

An event implementing `ShouldBroadcast` is broadcast by the event dispatcher before its listeners run, as in Laravel: the dispatcher calls the container's broadcasting factory, which queues a `BroadcastEvent` job through the bus (or sends at once for `ShouldBroadcastNow`). When the event is dispatched with a transaction, the broadcast waits for the commit. Laravel's optional event methods are `HackCompat\Broadcasting` interfaces: `HasBroadcastName` (`broadcastAs`), `HasBroadcastPayload` (`broadcastWith`), `HasBroadcastCondition` (`broadcastWhen`), `HasBroadcastQueue` and `UniqueBroadcast`. Without `broadcastWith()`, the payload is the event's public properties. Use `InteractsWithSockets::dontBroadcastToCurrentUser($request)` to exclude the request's `X-Socket-ID` connection, and `InteractsWithBroadcasting::broadcastVia()` to pick a connection. The manager's `on()`, `private()` and `presence()` build an `AnonymousEvent`.

Hack cannot rebuild an object from its class name, so a queued broadcast carries a snapshot of the event's name, channels, connections and payload as JSON, read when it is queued. Register the worker handler with `BroadcastEvent::register($jobs, $factory)`. A 4xx rejection from the provider (other than 408 and 429) fails the job without a retry.

Configure Echo's channel authorization endpoint as `/broadcasting/auth` and send the logged-in session's `X-CSRF-Token`. `BroadcastManager::routes()` registers it behind the example's session middleware. Channels are registered with `channel($pattern, $callback)`: the callback receives the user and the pattern's named parameters. The example authorizes `announcements` (private and presence) and each user's own `user-<hash>` channel; presence membership uses an opaque principal hash (`BrowserUser::getAuthIdentifierForBroadcasting`).

Announcements are the `App\Announcement` event, named `Announcement`, on `private-announcements` and `presence-announcements`. Set `VITE_REVERB_APP_KEY`, `VITE_REVERB_HOST`, `VITE_REVERB_PORT`, and `VITE_REVERB_SCHEME` when building the live Inertia example. Sign in before opening the directory to authorize its private channel. `InertiaProp` accepts a `live` option with channel listeners, event names, and an optional throttle. A broadcast with `__inertia.props` updates the affected props directly. An event without that data triggers a partial reload. The client releases private subscriptions when the page changes. For an individual event, use `broadcast:send CHANNEL EVENT JSON [EXCLUDE_SOCKET]`, which broadcasts on the `reverb` connection.

In tests, bind a `Contracts\Broadcasting\Factory` that records `queue()` calls, or extend the manager with a recording broadcaster. An `EventFake` records events without broadcasting them.

[Back to the documentation index](README.md)
