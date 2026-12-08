namespace Illuminate\Support;

use namespace HH\Lib\Str;

/**
 * Laravel's shell argument escaping. HHVM runs on Unix only, so the
 * Windows quoting branch is not ported; its isSurroundedBy helper is.
 */
final class ProcessUtils {
    // Quotes $argument for /bin/sh, as escapeshellarg does without
    // dropping percent signs.
    public static function escapeArgument(string $argument): string {
        return "'".Str\replace($argument, "'", "'\\''")."'";
    }

    // Whether the argument is longer than two bytes and starts and ends
    // with the character.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API, for the Windows branch. */
    protected static function isSurroundedBy(string $arg, string $char): bool {
        $length = Str\length($arg);
        return $length > 2 && $char === $arg[0] && $char === $arg[$length - 1];
    }
}
