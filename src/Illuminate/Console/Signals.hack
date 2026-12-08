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
            $this->previousHandlers[$signal] = $this->initializeSignal($signal);

        $this->registry->register($signal, $callback);

        $handlers = $this->getHandlers();
        $list = $handlers[$signal];
        $last = C\lastx($list);
        $handlers[$signal] =
            Vec\concat(vec[$last], Vec\take($list, C\count($list) - 1));
        $this->setHandlers($handlers);
    }

    // The signal's handlers from before Laravel's registration. Laravel
    // keeps a callable pcntl handler installed outside the registry; HHVM
    // has no pcntl_signal_get_handler, so a signal starts with none.
    protected function initializeSignal(int $_signal): ?vec<SignalHandler> {
        return null;
    }

    // Laravel reads and writes the registry's private signalHandlers by
    // binding a closure to it; the Hack registry exposes them.
    protected function getHandlers(): dict<int, vec<SignalHandler>> {
        return $this->registry->getHandlers();
    }

    protected function setHandlers(
        dict<int, vec<SignalHandler>> $handlers,
    ): void {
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
        $this->setHandlers($restored);
    }

    // Execute the given callback if "signals" should be used and are available.
    public static function whenAvailable((function(): void) $callback): void {
        $resolver = static::$availabilityResolver;
        $available =
            $resolver is null ? \function_exists('pcntl_signal') : $resolver();
        if ($available) $callback();
    }

    // Set the availability resolver.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function resolveAvailabilityUsing(
        ?(function(): bool) $resolver,
    ): void {
        static::$availabilityResolver = $resolver;
    }
}
