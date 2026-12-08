namespace Illuminate\Support;

use namespace HH\Lib\Str;

/**
 * Laravel's shell argument escaping. HHVM runs on Unix only, so the
 * Windows quoting branch (and its isSurroundedBy helper) is not ported.
 */
final class ProcessUtils {
    // Quotes $argument for /bin/sh, as escapeshellarg does without
    // dropping percent signs.
    public static function escapeArgument(string $argument): string {
        return "'".Str\replace($argument, "'", "'\\''")."'";
    }
}
