namespace Illuminate\Console;

use namespace HH\Lib\{C, Vec};
use type HackCompat\Console\{SignalHandler, SignalRegistry};

/**
 * Laravel's Signals: registers a command's signal handlers ahead of the
 * ones already registered, and unregister() restores the handlers that
 * were registered before. Signals are integers (SIGTERM and so on).
 * Laravel also keeps a signal's pre-existing pcntl handler; HHVM has no
 * pcntl_signal_get_handler(), so a signal without earlier registry
 * handlers is reset to SIG_DFL on unregister().
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's Signals is extensible. */
class Signals {
    // The signal registry's handlers before this instance changed them,
    // null for a signal that had none.
    protected dict<int, ?vec<SignalHandler>> $previousHandlers = dict[];

    // The availability resolver.
    protected static ?(function(): bool) $availabilityResolver = null;

    // Create a new signal registrar instance.
    public function __construct(protected SignalRegistry $registry) {
        foreach ($registry->getHandlers() as $signal => $handlers)
            $this->previousHandlers[$signal] = $handlers;
    }

    // Register a new signal handler.
    public function register(int $signal, SignalHandler $callback): void {
        if (!C\contains_key($this->previousHandlers, $signal))
            $this->previousHandlers[$signal] = null;

        $this->registry->register($signal, $callback);

        $handlers = $this->registry->getHandlers();
        $list = $handlers[$signal];
        $last = C\lastx($list);
        $handlers[$signal] =
            Vec\concat(vec[$last], Vec\take($list, C\count($list) - 1));
        $this->registry->setHandlers($handlers);
    }

    // Unregister the current signal handlers.
    public function unregister(): void {
        $restored = dict[];
        foreach ($this->previousHandlers as $signal => $handlers) {
            if ($handlers is null) {
                if (\function_exists('pcntl_signal'))
                    \pcntl_signal($signal, \SIG_DFL);
                continue;
            }
            $restored[$signal] = $handlers;
        }
        $this->registry->setHandlers($restored);
    }

    // Execute the given callback if "signals" should be used and are available.
    public static function whenAvailable((function(): void) $callback): void {
        $resolver = static::$availabilityResolver;
        $available = $resolver is null
            ? \function_exists('pcntl_signal')
            : $resolver();
        if ($available) $callback();
    }

    // Set the availability resolver.
    public static function resolveAvailabilityUsing(
        ?(function(): bool) $resolver,
    ): void {
        static::$availabilityResolver = $resolver;
    }
}
