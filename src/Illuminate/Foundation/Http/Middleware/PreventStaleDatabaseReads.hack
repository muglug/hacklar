namespace Illuminate\Foundation\Http\Middleware;

use type HackCompat\{Handler, Middleware};
use type Illuminate\Http\{Request, Response};

/**
 * Laravel's PreventStaleDatabaseReads: for the given number of seconds
 * after a request modified records, the session's later requests read from
 * the default connection's write connection, so a replica that lags does
 * not serve stale rows. Laravel's static for() returns a middleware string
 * with the seconds; here it returns the middleware closure for them. The
 * default connection's writer is the connection that records modification
 * and chooses its read connection (Hacklar\ReadWriteConnection::writer()).
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class PreventStaleDatabaseReads {
    private \Hacklar\Clock $clock;

    // Create a new middleware instance. The clock (Laravel's Date facade)
    // defaults to the system clock.
    public function __construct(
        protected \Illuminate\Database\DatabaseManager $manager,
        ?\Hacklar\Clock $clock = null,
    ) {
        $this->clock = $clock ?? new \Hacklar\Clock();
    }

    // Specify the number of seconds after a write that reads should use the
    // write connection.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function for(
        \Illuminate\Database\DatabaseManager $manager,
        int $seconds,
        ?\Hacklar\Clock $clock = null,
    ): Middleware {
        $middleware = new PreventStaleDatabaseReads($manager, $clock);
        return (Request $request, Handler $next) ==>
            $middleware->handle($request, $next, $seconds);
    }

    // Handle an incoming request.
    public async function handle(
        Request $request,
        Handler $next,
        int $seconds = 2,
    ): Awaitable<Response> {
        $connection = $this->manager->connection()->writer();
        $modifiedAt = $request->session()->get('_database_modified_at', 0);
        $connection->useWriteConnectionWhenReading(
            $modifiedAt is int &&
                $modifiedAt >= $this->clock->timestamp() - $seconds,
        );
        $response = await $next($request);
        if ($connection->hasModifiedRecords())
            $request->session()
                ->put('_database_modified_at', $this->clock->timestamp());
        return $response;
    }
}
