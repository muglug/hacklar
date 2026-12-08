namespace Illuminate\Console;

/**
 * Laravel's Prohibitable trait: a command class can be prohibited from
 * running (as destructive commands are in production); the command checks
 * isProhibited() before working.
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait Prohibitable {
    require extends Command;

    // Indicates if the command should be prohibited from running.
    protected static bool $prohibitedFromRunning = false;

    // Indicate whether the command should be prohibited from running.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function prohibit(bool $prohibit = true): void {
        static::$prohibitedFromRunning = $prohibit;
    }

    // Determine if the command is prohibited from running and display a warning if so.
    protected async function isProhibited(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $quiet = false,
    ): Awaitable<bool> {
        if (!static::$prohibitedFromRunning) return false;

        if (!$quiet)
            await $this->components
                ->warn(
                    'This command is prohibited from running in this environment.',
                );

        return true;
    }
}
