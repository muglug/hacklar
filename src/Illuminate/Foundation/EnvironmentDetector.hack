namespace Illuminate\Foundation;

use namespace HH\Lib\{C, Str};

/**
 * Laravel's environment detector: an --env console argument wins, else
 * the callback names the environment. Laravel takes a nullable array of
 * console arguments; an empty vec stands for none here.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's detector is extensible. */
class EnvironmentDetector {
    // Detect the application's current environment.
    public function detect(
        (function(): string) $callback,
        vec<string> $consoleArgs = vec[],
    ): string {
        if ($consoleArgs !== vec[])
            return $this->detectConsoleEnvironment($callback, $consoleArgs);

        return $this->detectWebEnvironment($callback);
    }

    // Set the application environment for a web request.
    protected function detectWebEnvironment(
        (function(): string) $callback,
    ): string {
        return $callback();
    }

    // Set the application environment from command-line arguments.
    protected function detectConsoleEnvironment(
        (function(): string) $callback,
        vec<string> $args,
    ): string {
        $value = $this->getEnvironmentArgument($args);
        if ($value is nonnull) return $value;

        return $this->detectWebEnvironment($callback);
    }

    // Get the environment argument from the console.
    protected function getEnvironmentArgument(vec<string> $args): ?string {
        foreach ($args as $i => $value) {
            if ($value === '--env') return $args[$i + 1] ?? null;

            if (Str\starts_with($value, '--env='))
                return C\first(\HH\Lib\Vec\drop(Str\split($value, '='), 1));
        }
        return null;
    }
}
