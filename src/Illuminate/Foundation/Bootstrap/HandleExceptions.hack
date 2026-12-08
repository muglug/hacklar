namespace Illuminate\Foundation\Bootstrap;

use namespace HH\Lib\{C, Str};
use type Illuminate\Foundation\Application;
use type Illuminate\Http\Request;

/**
 * Laravel's HandleExceptions: turns PHP errors into ErrorException,
 * reports uncaught exceptions through the application's handler and
 * renders them, and reports fatal errors at shutdown. Differences:
 * - The handler reports with a request; outside a request the bound
 *   Illuminate\Http\Request is used, else a bare GET / request.
 * - Console rendering writes the exception's class and message to
 *   stderr, as the handler has no console renderer; HTTP rendering goes
 *   through Handler::handle() and echoes the body.
 * - Deprecations are logged as warnings through the bound
 *   Illuminate\Log\Logger, where Laravel configures a deprecations log
 *   channel; they are ignored while running unit tests unless
 *   LOG_DEPRECATIONS_WHILE_TESTING is set, as in Laravel.
 * - Fatal errors become ErrorException, as Symfony's FatalError is not
 *   ported; no memory is reserved, as HHVM's fatal handling does not
 *   need it.
 * - flushHandlersState() restores the error and exception handlers once
 *   each, as HHVM has no get_error_handler().
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's bootstrapper is extensible. */
class HandleExceptions extends \Hacklar\Bootstrapper {
    // The application instance.
    protected static ?Application $app = null;

    // Bootstrap the given application.
    <<__Override>>
    public function bootstrap(Application $app): void {
        static::$app = $app;

        \error_reporting(-1);

        \set_error_handler(
            (
                int $level,
                string $message,
                string $file = '',
                int $line = 0,
                mixed ...$_
            ) ==> static::$app is null
                ? false
                : $this->handleError($level, $message, $file, $line),
        );

        \set_exception_handler((\Throwable $e) ==> {
            if (static::$app is nonnull) $this->handleException($e);
        });

        \register_shutdown_function(() ==> {
            if (static::$app is nonnull) $this->handleShutdown();
        });

        if ($app->environment() !== 'testing')
            \ini_set('display_errors', 'Off');
    }

    // Report PHP deprecations, or convert PHP errors to ErrorException instances.
    public function handleError(
        int $level,
        string $message,
        string $file = '',
        int $line = 0,
    ): bool {
        if ($this->isDeprecation($level)) {
            $this->handleDeprecationError($message, $file, $line, $level);
            return true;
        }
        if (((int)\error_reporting() & $level) !== 0)
            throw new \ErrorException($message, 0, $level, $file, $line);
        return false;
    }

    // Reports a deprecation to the "deprecations" logger.
    public function handleDeprecationError(
        string $message,
        string $file,
        int $line,
        int $level = \E_DEPRECATED,
    ): void {
        $_ = $level;
        if ($this->shouldIgnoreDeprecationErrors()) return;
        $app = static::$app;
        if ($app is null || !$app->bound<\Illuminate\Log\Logger>()) return;

        try {
            $app->make<\Illuminate\Log\Logger>()
                ->log(
                    \Hacklar\LogLevel::WARNING,
                    Str\format('%s in %s on line %d', $message, $file, $line),
                );
        } catch (\Throwable $_) {
            return;
        }
    }

    // Determine if deprecation errors should be ignored.
    protected function shouldIgnoreDeprecationErrors(): bool {
        $app = static::$app;
        if ($app is null || !$app->hasBeenBootstrapped()) return true;
        $logWhileTesting = \getenv('LOG_DEPRECATIONS_WHILE_TESTING');
        return $app->runningUnitTests() &&
            !($logWhileTesting is string && $logWhileTesting !== '');
    }

    // Handle an uncaught exception from the application.
    public function handleException(\Throwable $e): void {
        $app = static::$app;
        if ($app is null) return;
        $exceptionHandlerFailed = false;
        try {
            $app->errors->report($this->request($app), $e);
        } catch (\Exception $_) {
            $exceptionHandlerFailed = true;
        }

        if ($app->runningInConsole()) {
            $this->renderForConsole($e);
            if ($exceptionHandlerFailed) exit(1);
        } else {
            $this->renderHttpResponse($e);
        }
    }

    // Render an exception to the console.
    protected function renderForConsole(\Throwable $e): void {
        \file_put_contents(
            'php://stderr',
            \get_class($e).': '.$e->getMessage()."\n",
        );
    }

    // Render an exception as an HTTP response and send it.
    protected function renderHttpResponse(\Throwable $e): void {
        $app = static::$app;
        if ($app is null) return;
        $response = $app->errors->handle($this->request($app), $e);
        \http_response_code($response->status);
        echo $response->body;
    }

    // Handle the PHP shutdown event.
    public function handleShutdown(): void {
        $last = \error_get_last();
        if ($last is KeyedContainer<_, _>) {
            $error = dict($last);
            $type = (int)($error['type'] ?? 0);
            if ($this->isFatal($type))
                $this->handleException($this->fatalErrorFromPhpError($error));
        }
    }

    // Create a new fatal error instance from an error array.
    protected function fatalErrorFromPhpError(
        KeyedContainer<arraykey, mixed> $error,
    ): \ErrorException {
        return new \ErrorException(
            (string)($error['message'] ?? ''),
            0,
            (int)($error['type'] ?? \E_ERROR),
            (string)($error['file'] ?? ''),
            (int)($error['line'] ?? 0),
        );
    }

    // Determine if the error level is a deprecation.
    protected function isDeprecation(int $level): bool {
        return C\contains(vec[\E_DEPRECATED, \E_USER_DEPRECATED], $level);
    }

    // Determine if the error type is fatal.
    protected function isFatal(int $type): bool {
        return C\contains(
            vec[\E_COMPILE_ERROR, \E_CORE_ERROR, \E_ERROR, \E_PARSE],
            $type,
        );
    }

    private function request(Application $app): Request {
        return $app->bound<Request>()
            ? $app->make<Request>()
            : new Request('GET', '/');
    }

    // Clear the local application instance from memory.
    public static function forgetApp(): void {
        static::$app = null;
    }

    // Flush the bootstrapper's global state.
    public static function flushState(): void {
        if (static::$app is null) return;

        static::flushHandlersState();

        static::$app = null;
    }

    // Flush the bootstrapper's global handlers state.
    public static function flushHandlersState(): void {
        \restore_exception_handler();
        \restore_error_handler();
    }
}
