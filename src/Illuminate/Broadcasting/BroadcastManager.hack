namespace Illuminate\Broadcasting;

use type Illuminate\Broadcasting\Broadcasters\{
    Broadcaster,
    ChannelAuthorizer,
    Ably2Broadcaster,
    ChannelOptions,
    LogBroadcaster,
    NullBroadcaster,
    PusherBroadcaster,
    RedisBroadcaster,
};
use type Illuminate\Contracts\Container\Container;
use type Illuminate\Contracts\Broadcasting\{
    Broadcaster as BroadcasterContract,
    Factory as FactoryContract,
    ShouldBroadcast,
    ShouldBroadcastNow,
};
use type Illuminate\Http\Request;

// One entry of Laravel's broadcasting.connections config. The Redis key
// prefix is Laravel's database.redis.options.prefix.
type BroadcastConnectionConfig = shape(
    ?'driver' => string,
    ?'key' => string,
    ?'secret' => string,
    ?'app_id' => string,
    ?'options' => \HackCompat\Broadcasting\PusherOptions,
    // The HTTP client the Pusher, Ably and Mercure drivers use; defaults to curl.
    ?'client' => \Hacklar\HttpClient,
    ?'jsonp' => bool,
    // The Ably driver's REST host, port and TLS flag (the SDK's options).
    ?'restHost' => string,
    ?'port' => int,
    ?'tls' => bool,
    // The Mercure driver's hub URLs, token secrets and algorithms, token
    // lifetimes (in minutes), JWT claims, topic prefix, whisper switch,
    // end-to-end encryption key and cookie name.
    ?'url' => string,
    ?'public_url' => string,
    ?'publish_secret' => string,
    ?'subscribe_secret' => string,
    ?'algorithm' => string,
    ?'publish_algorithm' => string,
    ?'subscribe_algorithm' => string,
    ?'publish_expiration' => num,
    ?'subscribe_expiration' => num,
    ?'claims' => dict<string, mixed>,
    ?'topic_prefix' => string,
    ?'client_events' => bool,
    ?'encryption_key' => string,
    ?'cookie_name' => string,
    ?'connection' => string,
    ?'prefix' => string,
);

// Laravel's broadcasting config: the default connection and each connection.
type BroadcastingConfig = shape(
    ?'default' => string,
    ?'connections' => dict<string, BroadcastConnectionConfig>,
);

type BroadcasterCreator = (function(
    Container,
    BroadcastConnectionConfig,
): BroadcasterContract);

/**
 * Laravel's broadcast manager. Hack differences:
 * - The config is a typed shape instead of the config repository.
 * - extend() creators receive the container and the connection config, as
 *   Hack closures cannot be rebound to the manager.
 * - Laravel's __call forwards to the default broadcaster; channel(), auth()
 *   and the user-authentication methods are explicit here.
 * - queue() takes the transaction the event was dispatched in: the
 *   broadcast is pushed (or, for ShouldBroadcastNow, sent) once it
 *   commits. Queued broadcasts go through the container's bus dispatcher.
 * - event() returns a PendingBroadcast that is sent with dispatch(), since
 *   Hack has no destructor to dispatch it.
 * - The Mercure driver needs a hub URL (see CreatesMercureDrivers). A ShouldBeUnique event
 *   whose lock is held is skipped without Laravel's UniqueJobSkipped event.
 *   ShouldRescue broadcast failures are discarded (there is no report()).
 */
final class BroadcastManager implements FactoryContract {
    use Mercure\CreatesMercureDrivers;
    use \Illuminate\Queue\Attributes\ReadsQueueAttributes;
    use \Illuminate\Support\Queue\Concerns\ResolvesQueueRoutes;

    // The array of resolved broadcast drivers.
    protected dict<string, BroadcasterContract> $drivers = dict[];

    // The registered custom driver creators.
    protected dict<string, BroadcasterCreator> $customCreators = dict[];

    // Create a new manager instance.
    public function __construct(
        protected Container $app,
        private BroadcastingConfig $config = shape(),
    ) {}

    /**
     * Register the routes for handling broadcast channel authentication and
     * sockets: GET and POST /broadcasting/auth. Laravel's default group
     * applies the web middleware; Hack applications pass the middleware
     * that authenticates the request's user. The router defaults to the
     * container's.
     */
    public function routes(
        ?\Illuminate\Routing\RouteGroupAttributes $attributes = null,
        ?\Illuminate\Routing\Router $router = null,
    ): void {
        $this->registerRoute(
            '/broadcasting/auth',
            $attributes,
            $router,
            $r ==> (new BroadcastController($this))->authenticate($r),
        );
    }

    // Register the routes for handling broadcast user authentication.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function userRoutes(
        ?\Illuminate\Routing\RouteGroupAttributes $attributes = null,
        ?\Illuminate\Routing\Router $router = null,
    ): void {
        $this->registerRoute(
            '/broadcasting/user-auth',
            $attributes,
            $router,
            $r ==> (new BroadcastController($this))->authenticateUser($r),
        );
    }

    // Register the routes for handling broadcast authentication and sockets.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function channelRoutes(
        ?\Illuminate\Routing\RouteGroupAttributes $attributes = null,
        ?\Illuminate\Routing\Router $router = null,
    ): void {
        $this->routes($attributes, $router);
    }

    private function registerRoute(
        string $uri,
        ?\Illuminate\Routing\RouteGroupAttributes $attributes,
        ?\Illuminate\Routing\Router $router,
        \HackCompat\Handler $handler,
    ): void {
        $router ??= $this->app->get<\Illuminate\Routing\Router>();
        $router->group(
            $attributes ??
                shape(
                    'middleware' =>
                        vec[\Hacklar\MiddlewareReference::group('web')],
                ),
            $group ==> {
                $group->match(
                    vec[\Hacklar\Method::GET, \Hacklar\Method::POST],
                    $uri,
                    $handler,
                );
            },
        );
    }

    // Get the socket ID for the given request.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function socket(?Request $request = null): ?string {
        return self::socketFrom($request, $this->app);
    }

    /**
     * Hack-only: the X-Socket-ID header of the request (or the container's
     * request), when it is a valid Pusher socket ID.
     */
    public static function socketFrom(
        ?Request $request,
        ?Container $app = null,
    ): ?string {
        if ($request is null) {
            $app ??= \Illuminate\Container\Container::getInstance();
            if (!$app->bound<Request>()) return null;
            $request = $app->get<Request>();
        }
        $socket = $request->header('X-Socket-ID');
        return $socket is string &&
            \HackCompat\Broadcasting\Pusher::validSocket($socket)
            ? $socket
            : null;
    }

    // Begin sending an anonymous broadcast to the given channels.
    public function on(vec<Channel> $channels): AnonymousEvent {
        return new AnonymousEvent($channels, $this);
    }

    // Begin sending an anonymous broadcast to the given private channels.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function private(string $channel): AnonymousEvent {
        return $this->on(vec[new PrivateChannel($channel)]);
    }

    // Begin sending an anonymous broadcast to the given presence channels.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function presence(string $channel): AnonymousEvent {
        return $this->on(vec[new PresenceChannel($channel)]);
    }

    /**
     * Begin broadcasting an event. It is dispatched through the given event
     * dispatcher, or a new one that only broadcasts.
     */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function event(
        ShouldBroadcast $event,
        ?\Illuminate\Events\Dispatcher<ShouldBroadcast> $events = null,
    ): PendingBroadcast {
        return new PendingBroadcast(
            $events ?? new \Illuminate\Events\Dispatcher($this->app),
            $event,
        );
    }

    // Queue the given event for broadcast.
    public async function queue(
        ShouldBroadcast $event,
        ?\Hacklar\Transaction $transaction = null,
    ): Awaitable<void> {
        if (
            $event is ShouldBroadcastNow ||
            (
                $event is \HackCompat\Broadcasting\ShouldBroadcastNowWhen &&
                $event->shouldBroadcastNow()
            )
        ) {
            $job = new BroadcastEvent($event);
            $dispatch = async () ==> {
                if ($this->app->bound<\Illuminate\Contracts\Bus\Dispatcher>())
                    await $this->app
                        ->get<\Illuminate\Contracts\Bus\Dispatcher>()
                        ->dispatchNow(() ==> $job->handle($this));
                else await $job->handle($this);
            };
            await $this->run($event, $transaction, $dispatch);
            return;
        }

        $queue = null;
        $connection = null;
        if ($event is \HackCompat\Broadcasting\HasBroadcastQueue) {
            $queue = $event->broadcastQueue();
            $connection = $event->broadcastQueueConnection();
        }

        // The event class's Queue and Connection attributes, then the
        // queue routes, as Laravel falls back to them.
        $class = \HH\classname_to_class(\get_class($event));
        $queue ??= static::getAttributeValue(
            $class,
            \Illuminate\Queue\Attributes\Queue::class,
        )?->queue;
        $connection ??= static::getAttributeValue(
            $class,
            \Illuminate\Queue\Attributes\Connection::class,
        )?->connection;

        if ($event is \Illuminate\Contracts\Broadcasting\ShouldBeUnique) {
            $unique = new UniqueBroadcastEvent($event);
            if (await $this->mustBeUniqueAndCannotAcquireLock($unique)) {
                await \HackCompat\Queue\UniqueJobEvents::skipped(
                    $this->app,
                    $unique->uniqueJob(),
                );
                return;
            }
            $broadcastEvent = $unique;
        } else {
            $broadcastEvent = new BroadcastEvent($event);
        }
        $command = $broadcastEvent->toQueuedCommand();
        $queue ??= $this->resolveQueueFromQueueRoute($command);
        $connection ??= $this->resolveConnectionFromQueueRoute($command);
        $broadcastEvent->onConnection($connection)->onQueue($queue);

        await $this->run(
            $event,
            $transaction,
            async () ==> {
                await $this->app
                    ->get<\Illuminate\Contracts\Bus\QueueingDispatcher>()
                    ->dispatchToQueue($broadcastEvent->toQueuedCommand());
            },
        );
    }

    private async function run(
        ShouldBroadcast $event,
        ?\Hacklar\Transaction $transaction,
        (function(): Awaitable<void>) $work,
    ): Awaitable<void> {
        $guarded = $event is \Illuminate\Contracts\Broadcasting\ShouldRescue
            ? () ==> $this->rescue($work)
            : $work;
        if ($transaction is nonnull) $transaction->afterCommit($guarded);
        else await $guarded();
    }

    // Determine if the broadcastable event must be unique and its lock
    // cannot be acquired; an acquired lock's owner goes with the job.
    protected async function mustBeUniqueAndCannotAcquireLock(
        UniqueBroadcastEvent $event,
    ): Awaitable<bool> {
        $lock = $event->uniqueJob();
        if (
            !await (new \Illuminate\Bus\UniqueLock($event->uniqueVia()))
                ->acquire($lock)
        )
            return true;
        $event->lockedBy($lock);
        return false;
    }

    // Execute the given callback using "rescue" if possible: Laravel's
    // rescue() reports and discards the failure; there is no report() here,
    // so it is discarded.
    protected async function rescue(
        (function(): Awaitable<void>) $callback,
    ): Awaitable<void> {
        try {
            await $callback();
        } catch (\Exception $_) {
        }
    }

    // Attempt to get the connection from the local cache.
    protected function get(string $name): BroadcasterContract {
        return $this->drivers[$name] ?? $this->resolve($name);
    }

    // Call a custom driver creator.
    protected function callCustomCreator(
        BroadcastConnectionConfig $config,
    ): BroadcasterContract {
        return
            $this->customCreators[$config['driver'] ?? '']($this->app, $config);
    }

    // Create an instance of the driver: Reverb speaks Pusher's protocol.
    protected function createReverbDriver(
        BroadcastConnectionConfig $config,
    ): BroadcasterContract {
        return $this->createPusherDriver($config);
    }

    // Get a broadcaster instance by name.
    public function connection(?string $name = null): BroadcasterContract {
        return $this->driver($name);
    }

    // Get a driver instance.
    public function driver(?string $name = null): BroadcasterContract {
        $name =
            ($name ?? '') === '' ? $this->getDefaultDriver() : $name as nonnull;
        $driver = $this->get($name);
        $this->drivers[$name] = $driver;
        return $driver;
    }

    // Resolve the given broadcaster.
    protected function resolve(string $name): BroadcasterContract {
        $config = $this->getConfig($name);
        if ($config is null)
            throw new \InvalidArgumentException(
                'Broadcast connection ['.$name.'] is not defined.',
            );
        $driver = $config['driver'] ?? '';
        if (\HH\Lib\C\contains_key($this->customCreators, $driver))
            return $this->callCustomCreator($config);
        if (
            !\HH\Lib\C\contains(
                vec[
                    'reverb',
                    'pusher',
                    'ably',
                    'mercure',
                    'redis',
                    'log',
                    'null',
                ],
                $driver,
            )
        )
            throw new \InvalidArgumentException(
                'Driver ['.$driver.'] is not supported.',
            );
        try {
            switch ($driver) {
                case 'reverb':
                    return $this->createReverbDriver($config);
                case 'pusher':
                    return $this->createPusherDriver($config);
                case 'ably':
                    return $this->createAblyDriver($config);
                case 'mercure':
                    return $this->createMercureDriver($config);
                case 'redis':
                    return $this->createRedisDriver($config);
                case 'log':
                    return $this->createLogDriver($config);
                default:
                    return $this->createNullDriver($config);
            }
        } catch (\Exception $e) {
            throw new \RuntimeException(
                'Failed to create broadcaster for connection "'.
                $name.
                '" with error: '.
                $e->getMessage().
                '.',
                0,
                $e,
            );
        }
    }

    // Create an instance of the driver.
    protected function createPusherDriver(
        BroadcastConnectionConfig $config,
    ): BroadcasterContract {
        return new PusherBroadcaster(
            $this->pusher($config),
            $config['jsonp'] ?? false,
        );
    }

    // Get a Pusher instance for the given configuration.
    public function pusher(
        BroadcastConnectionConfig $config,
    ): \HackCompat\Broadcasting\Pusher {
        return new \HackCompat\Broadcasting\Pusher(
            $config['key'] ?? '',
            $config['secret'] ?? '',
            $config['app_id'] ?? '',
            $config['options'] ?? shape(),
            $config['client'] ?? null,
        );
    }

    // Create an instance of the driver.
    protected function createAblyDriver(
        BroadcastConnectionConfig $config,
    ): BroadcasterContract {
        return new Ably2Broadcaster($this->ably($config));
    }

    // Get an Ably instance for the given configuration.
    public function ably(
        BroadcastConnectionConfig $config,
    ): \HackCompat\Broadcasting\Ably {
        $options = shape();
        $host = $config['restHost'] ?? null;
        if ($host is nonnull) $options['host'] = $host;
        $port = $config['port'] ?? null;
        if ($port is nonnull) $options['port'] = $port;
        $tls = $config['tls'] ?? null;
        if ($tls is nonnull) $options['scheme'] = $tls ? 'https' : 'http';
        return new \HackCompat\Broadcasting\Ably(
            $config['key'] ?? '',
            $options,
            $config['client'] ?? null,
        );
    }

    // Create an instance of the driver.
    protected function createRedisDriver(
        BroadcastConnectionConfig $config,
    ): BroadcasterContract {
        return new RedisBroadcaster(
            $this->app->get<\Illuminate\Redis\RedisManager>(),
            $config['connection'] ?? null,
            $config['prefix'] ?? '',
        );
    }

    // Create an instance of the driver.
    protected function createLogDriver(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API: the log driver reads no options. */
        BroadcastConnectionConfig $config,
    ): BroadcasterContract {
        return new LogBroadcaster($this->app->get<\Illuminate\Log\Logger>());
    }

    // Create an instance of the driver.
    protected function createNullDriver(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API: the null driver reads no options. */
        BroadcastConnectionConfig $config,
    ): BroadcasterContract {
        return new NullBroadcaster();
    }

    // Get the connection configuration.
    protected function getConfig(string $name): ?BroadcastConnectionConfig {
        if ($name !== 'null')
            return ($this->config['connections'] ?? dict[])[$name] ?? null;
        return shape('driver' => 'null');
    }

    // Get the default driver name.
    public function getDefaultDriver(): string {
        return $this->config['default'] ?? 'null';
    }

    // Set the default driver name.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setDefaultDriver(string $name): void {
        $this->config['default'] = $name;
    }

    // Disconnect the given driver / connection and remove it from local cache.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function purge(?string $name = null): void {
        $name ??= $this->getDefaultDriver();
        unset($this->drivers[$name]);
    }

    // Register a custom driver creator.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function extend(string $driver, BroadcasterCreator $callback): this {
        $this->customCreators[$driver] = $callback;
        return $this;
    }

    // Get the application instance used by the manager.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getApplication(): Container {
        return $this->app;
    }

    // Set the application instance used by the manager.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setApplication(Container $app): this {
        $this->app = $app;
        return $this;
    }

    // Forget all of the resolved driver instances.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function forgetDrivers(): this {
        $this->drivers = dict[];
        return $this;
    }

    // Laravel's __call to the default broadcaster: register a channel.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function channel(
        ChannelName $channel,
        ChannelAuthorizer $callback,
        ChannelOptions $options = shape(),
    ): Broadcaster {
        return
            $this->authorizingDriver()->channel($channel, $callback, $options);
    }

    // Laravel's __call to the default broadcaster: authorize a request.
    public function auth(Request $request): Awaitable<mixed> {
        return $this->driver()->auth($request);
    }

    // Laravel's __call to the default broadcaster.
    public function resolveAuthenticatedUser(
        Request $request,
    ): Awaitable<mixed> {
        return $this->authorizingDriver()->resolveAuthenticatedUser($request);
    }

    // Laravel's __call to the default broadcaster.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveAuthenticatedUserUsing(
        \Illuminate\Broadcasting\Broadcasters\AuthenticatedUserResolver
            $callback,
    ): void {
        $this->authorizingDriver()->resolveAuthenticatedUserUsing($callback);
    }

    // Laravel's __call to the default broadcaster: broadcast at once.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function broadcast(
        vec<string> $channels,
        string $event,
        dict<string, mixed> $payload = dict[],
    ): Awaitable<void> {
        return $this->driver()->broadcast($channels, $event, $payload);
    }

    private function authorizingDriver(): Broadcaster {
        $driver = $this->driver();
        invariant(
            $driver is Broadcaster,
            'The default broadcaster does not authorize channels',
        );
        return $driver;
    }
}
