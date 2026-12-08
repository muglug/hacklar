namespace Illuminate\Foundation\Testing\Concerns;

use namespace HH\Lib\C;

/**
 * Laravel's InteractsWithDeprecationHandling: withoutDeprecationHandling()
 * installs an error handler that throws ErrorException for deprecations
 * (and reported errors); withDeprecationHandling() restores the previous
 * handler.
 */
trait InteractsWithDeprecationHandling {
    // Whether the throwing deprecation handler is installed.
    protected bool $originalDeprecationHandler = false;

    // Restore deprecation handling.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function withDeprecationHandling(): this {
        if ($this->originalDeprecationHandler) {
            \restore_error_handler();
            $this->originalDeprecationHandler = false;
        }
        return $this;
    }

    // Disable deprecation handling for the test.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function withoutDeprecationHandling(): this {
        if (!$this->originalDeprecationHandler) {
            \set_error_handler(
                (
                    int $level,
                    string $message,
                    string $file = '',
                    int $line = 0,
                    mixed ...$_
                ) ==> {
                    if (
                        C\contains(
                            vec[\E_DEPRECATED, \E_USER_DEPRECATED],
                            $level,
                        ) ||
                        ((int)\error_reporting() & $level) !== 0
                    )
                        throw new \ErrorException(
                            $message,
                            0,
                            $level,
                            $file,
                            $line,
                        );
                    return false;
                },
            );
            $this->originalDeprecationHandler = true;
        }
        return $this;
    }
}
