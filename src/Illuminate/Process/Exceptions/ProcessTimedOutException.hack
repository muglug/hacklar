namespace Illuminate\Process\Exceptions;

/**
 * Laravel wraps Symfony's ProcessTimedOutException; there is no Symfony
 * process here, so the exception takes the command and the exceeded
 * timeout directly and builds Symfony's message.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] ProcessIdleTimedOutException extends it, as in Laravel. */
class ProcessTimedOutException extends \RuntimeException {
    public function __construct(
        string $message,
        public \Illuminate\Contracts\Process\ProcessResult $result,
        private ?float $exceededTimeout,
    ) {
        parent::__construct($message);
    }

    // The exception for the kind of timeout that stopped the process.
    public static function make(
        bool $idle,
        float $timeout,
        \Illuminate\Contracts\Process\ProcessResult $result,
    ): ProcessTimedOutException {
        $message = 'The process "'.
            $result->command().
            '" exceeded the '.
            ($idle ? 'idle ' : '').
            'timeout of '.
            (string)$timeout.
            ' seconds.';
        return $idle
            ? new ProcessIdleTimedOutException($message, $result, $timeout)
            : new ProcessTimedOutException($message, $result, $timeout);
    }

    // The number of seconds the process was allowed to run (or to stay
    // silent, for an idle timeout).
    public function exceededTimeout(): ?float {
        return $this->exceededTimeout;
    }
}
