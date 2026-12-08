namespace Illuminate\Console\Concerns;

use type HackCompat\Console\SignalHandler;
use type Illuminate\Console\Signals;

/**
 * Laravel's InteractsWithSignals: trap() registers a command's signal
 * handler through its console application's signal registry, and
 * untrap() restores the earlier handlers. Signals are integers.
 */
trait InteractsWithSignals {
    // The signal registrar instance.
    protected ?Signals $signals = null;

    // The console application's signal registry.
    abstract protected function signalRegistry(
    ): \HackCompat\Console\SignalRegistry;

    // Define a callback to be run when the given signal(s) occurs.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function trap(vec<int> $signals, SignalHandler $callback): void {
        Signals::whenAvailable(() ==> {
            $registrar = $this->signals ?? new Signals($this->signalRegistry());
            $this->signals = $registrar;

            foreach ($signals as $signal)
                $registrar->register($signal, $callback);
        });
    }

    // Untrap signal handlers set within the command's handler.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function untrap(): void {
        $this->signals?->unregister();
        $this->signals = null;
    }
}
