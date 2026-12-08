namespace HackCompat\Console;

use namespace HH\Lib\C;

type SignalHandler = (function(int): mixed);

/**
 * Symfony's SignalRegistry: the handlers registered for each signal,
 * called in order when the signal arrives. The first handler for a
 * signal installs a pcntl handler for it. HHVM delivers signals when
 * pcntl_signal_dispatch() runs, and only HUP, INT, ALRM, TERM, USR1,
 * USR2 and WINCH reach Hack handlers. Laravel's Signals reads and writes
 * the registry's private handler list through closure binding; here the
 * list is reached through getHandlers() and setHandlers().
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Tests replace install(). */
class SignalRegistry {
    private dict<int, vec<SignalHandler>> $signalHandlers = dict[];

    // Register a handler for the signal.
    public function register(int $signal, SignalHandler $signalHandler): void {
        if (!C\contains_key($this->signalHandlers, $signal)) {
            $this->signalHandlers[$signal] = vec[];
            $this->install($signal);
        }
        $this->signalHandlers[$signal][] = $signalHandler;
    }

    // Call the signal's handlers.
    public function handle(int $signal): void {
        foreach ($this->signalHandlers[$signal] ?? vec[] as $handler)
            $handler($signal);
    }

    public function getHandlers(): dict<int, vec<SignalHandler>> {
        return $this->signalHandlers;
    }

    public function setHandlers(dict<int, vec<SignalHandler>> $handlers): void {
        $this->signalHandlers = $handlers;
    }

    // Route the signal to handle().
    protected function install(int $signal): void {
        \pcntl_signal($signal, (int $received) ==> {
            $this->handle($received);
        });
    }
}
