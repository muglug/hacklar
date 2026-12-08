namespace HackCompat\Console;

use namespace HH\Lib\Str;

// Command-line parsing shared by the scheduler and the console
// application, standing in for Symfony's StringInput tokenizer.
final class CommandLine {
    // Splits a command line into arguments as the shell would, honouring
    // single and double quotes and backslash escapes.
    public static function split(string $command): vec<string> {
        $tokens = vec[];
        $current = '';
        $started = false;
        $quote = null;
        $length = Str\length($command);
        for ($i = 0; $i < $length; $i++) {
            $char = $command[$i];
            if ($quote is nonnull) {
                if ($char === $quote) {
                    $quote = null;
                } else if (
                    $char === '\\' && $quote === '"' && $i + 1 < $length
                ) {
                    $i++;
                    $current .= $command[$i];
                } else {
                    $current .= $char;
                }
                continue;
            }
            if ($char === "'" || $char === '"') {
                $quote = $char;
                $started = true;
            } else if ($char === '\\' && $i + 1 < $length) {
                $i++;
                $current .= $command[$i];
                $started = true;
            } else if ($char === ' ' || $char === "\t" || $char === "\n") {
                if ($started) $tokens[] = $current;
                $current = '';
                $started = false;
            } else {
                $current .= $char;
                $started = true;
            }
        }
        if ($started) $tokens[] = $current;
        return $tokens;
    }
}
