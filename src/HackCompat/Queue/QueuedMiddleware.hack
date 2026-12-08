namespace HackCompat\Queue;

use namespace HH\Lib\Vec;
use type Illuminate\Queue\InvalidPayloadException;
use type Illuminate\Queue\Middleware\{
    RateLimited,
    RateLimitedWithRedis,
    Release,
    Skip,
    SkipIfBatchCancelled,
    WithoutOverlapping,
};

// The middleware Laravel's Queueable::through() takes: one middleware
// object or a list of them.
case type ThroughMiddleware = JobMiddleware | vec<JobMiddleware>;

/**
 * The typed registry of middleware that a job's through() list carries in
 * its queued payload. Each queueable middleware class has a decoder that
 * rebuilds it from its toQueuePayload() settings; the Illuminate\Queue\
 * Middleware classes without closures are registered here, and an
 * application registers its own with register().
 */
abstract final class QueuedMiddleware {
    private static dict<
        string,
        (function(dict<string, mixed>): QueueableMiddleware),
    > $decoders = dict[];

    // Register the decoder that rebuilds $class from its queued settings.
    public static function register<T as QueueableMiddleware>(
        classname<T> $class,
        (function(dict<string, mixed>): T) $decoder,
    ): void {
        self::$decoders[$class] = $decoder;
    }

    // The list through() takes, wrapped as Laravel's Arr::wrap() does.
    public static function wrap(
        ThroughMiddleware $middleware,
    ): vec<JobMiddleware> {
        return $middleware is vec<_> ? $middleware : vec[$middleware];
    }

    // The queued form of a through() list.
    public static function encode(
        vec<JobMiddleware> $middleware,
    ): vec<dict<string, mixed>> {
        return Vec\map($middleware, $layer ==> {
            if (!($layer is QueueableMiddleware))
                throw new InvalidPayloadException(
                    'Job middleware '.
                    \get_class($layer).
                    ' cannot be queued; declare it when the job is registered',
                );
            $class = \get_class($layer);
            self::decoder($class);
            return
                dict['class' => $class, 'settings' => $layer->toQueuePayload()];
        });
    }

    // The through() list a queued payload carries.
    public static function decode(mixed $queued): vec<JobMiddleware> {
        if (!($queued is vec<_>))
            throw
                new InvalidPayloadException('Malformed queued job middleware');
        return Vec\map($queued, $entry ==> {
            $class = $entry is dict<_, _> ? $entry['class'] ?? null : null;
            $settings =
                $entry is dict<_, _> ? $entry['settings'] ?? null : null;
            if (!($class is string) || !($settings is dict<_, _>))
                throw new InvalidPayloadException(
                    'Malformed queued job middleware',
                );
            $fields = dict[];
            foreach ($settings as $key => $value) {
                if (!($key is string))
                    throw new InvalidPayloadException(
                        'Malformed queued job middleware',
                    );
                $fields[$key] = $value;
            }
            return self::decoder($class)($fields);
        });
    }

    // Run $handler through the middleware, the first one outermost.
    public static function pipe(
        vec<JobMiddleware> $middleware,
        \Hacklar\ManagedJobHandler $handler,
    ): \Hacklar\ManagedJobHandler {
        foreach (Vec\reverse($middleware) as $layer) {
            $next = $handler;
            $handler = (\Illuminate\Queue\Jobs\Job $job, string $payload) ==>
                $layer->handle($job, $payload, $next);
        }
        return $handler;
    }

    private static function decoder(string $class): (function(
        dict<string, mixed>,
    ): QueueableMiddleware) {
        $decoder = self::$decoders[$class] ?? self::builtIn()[$class] ?? null;
        if ($decoder is null)
            throw new InvalidPayloadException(
                'Job middleware '.$class.' is not registered for queueing',
            );
        return $decoder;
    }

    private static function builtIn(
    ): dict<string, (function(dict<string, mixed>): QueueableMiddleware)> {
        return dict[
            nameof Skip => Skip::fromQueuePayload<>,
            nameof Release => Release::fromQueuePayload<>,
            nameof SkipIfBatchCancelled =>
                SkipIfBatchCancelled::fromQueuePayload<>,
            nameof WithoutOverlapping => WithoutOverlapping::fromQueuePayload<>,
            nameof RateLimited => RateLimited::fromQueuePayload<>,
            nameof RateLimitedWithRedis =>
                RateLimitedWithRedis::fromRedisQueuePayload<>,
        ];
    }

    // A required string setting.
    public static function string(
        dict<string, mixed> $settings,
        string $key,
    ): string {
        $value = $settings[$key] ?? null;
        if (!($value is string))
            throw new InvalidPayloadException(
                'Malformed queued job middleware setting '.$key,
            );
        return $value;
    }

    // A required int setting.
    public static function int(
        dict<string, mixed> $settings,
        string $key,
    ): int {
        $value = $settings[$key] ?? null;
        if (!($value is int))
            throw new InvalidPayloadException(
                'Malformed queued job middleware setting '.$key,
            );
        return $value;
    }

    // An optional int setting.
    public static function optionalInt(
        dict<string, mixed> $settings,
        string $key,
    ): ?int {
        $value = $settings[$key] ?? null;
        if ($value is null) return null;
        if (!($value is int))
            throw new InvalidPayloadException(
                'Malformed queued job middleware setting '.$key,
            );
        return $value;
    }

    // A required bool setting.
    public static function bool(
        dict<string, mixed> $settings,
        string $key,
    ): bool {
        $value = $settings[$key] ?? null;
        if (!($value is bool))
            throw new InvalidPayloadException(
                'Malformed queued job middleware setting '.$key,
            );
        return $value;
    }
}
