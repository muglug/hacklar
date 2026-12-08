namespace HackCompat\Bus;

use namespace HH\Lib\{C, Str};

// A batch callback: Laravel's Closure(Batch, ?Throwable).
type BatchCallback = (function(
    \Illuminate\Bus\Batch,
    ?\Throwable,
): Awaitable<void>);

// A chain catch callback: Laravel's Closure(Throwable).
type ChainCatchCallback = (function(\Throwable): Awaitable<void>);

/**
 * The typed registry behind batch and chain callbacks. Laravel serializes
 * the closures given to PendingBatch::then() (and catch, finally,
 * progress, before and allowFailures) into the batch's options, and
 * PendingChain::catch() closures into each queued job. Hack cannot
 * serialize closures, so an application registers each callback under a
 * name when it boots, in every process that dispatches or works batches,
 * and the batch options and queued jobs store the names. The batch looks a
 * name up here when it reaches that state.
 *
 * ChainedBatch's two internal callbacks, which Laravel builds as closures
 * capturing the rest of the chain, are built in.
 */
final abstract class BatchCallbacks {
    private static dict<string, BatchCallback> $batch = dict[];
    private static dict<string, ChainCatchCallback> $chain = dict[];

    // Register a batch callback under a name.
    public static function register(
        string $name,
        BatchCallback $callback,
    ): void {
        self::$batch[$name] = $callback;
    }

    // Register a chain catch callback under a name.
    public static function registerChainCatch(
        string $name,
        ChainCatchCallback $callback,
    ): void {
        self::$chain[$name] = $callback;
    }

    // Whether a batch callback is built in or registered under the name.
    public static function has(string $name): bool {
        return self::builtIn($name) is nonnull ||
            C\contains_key(self::$batch, $name);
    }

    // The batch callback registered under the name.
    public static function get(string $name): BatchCallback {
        $callback = self::builtIn($name) ?? self::$batch[$name] ?? null;
        if ($callback is null)
            throw new \InvalidArgumentException(
                Str\format('Batch callback [%s] is not registered.', $name),
            );
        return $callback;
    }

    // The chain catch callback registered under the name.
    public static function chainCatch(string $name): ChainCatchCallback {
        $callback = self::$chain[$name] ?? null;
        if ($callback is null)
            throw new \InvalidArgumentException(Str\format(
                'Chain catch callback [%s] is not registered.',
                $name,
            ));
        return $callback;
    }

    // Forget every registered callback.
    public static function flush(): void {
        self::$batch = dict[];
        self::$chain = dict[];
    }

    private static function builtIn(string $name): ?BatchCallback {
        if ($name === \Illuminate\Bus\ChainedBatch::CATCH_CALLBACK)
            return
                \Illuminate\Bus\ChainedBatch::invokeChainCatchCallbacksForBatch<>;
        if ($name === \Illuminate\Bus\ChainedBatch::FINALLY_CALLBACK)
            return \Illuminate\Bus\ChainedBatch::dispatchRemainderOfChain<>;
        return null;
    }
}
