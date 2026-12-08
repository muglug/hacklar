namespace HackCompat\Foundation;

use namespace HH\Lib\{C, Regex, Str, Vec};

/**
 * phpdotenv's Dotenv\Parser\Lines::process(), which env:encrypt and
 * env:decrypt use to read an environment file entry by entry: a quoted
 * value spread over several lines is one entry, and comments and blank
 * lines are dropped. phpdotenv is not a dependency here.
 */
abstract final class EnvironmentFileLines {
    // Process the array of lines of an environment file.
    public static function process(vec<string> $lines): vec<string> {
        $output = vec[];
        $multiline = false;
        $buffer = vec[];

        foreach ($lines as $line) {
            $startsOnCurrentLine =
                $multiline ? false : self::looksLikeMultilineStart($line);

            if ($startsOnCurrentLine) {
                $multiline = true;
            }

            if ($multiline) {
                $buffer[] = $line;

                if (self::looksLikeMultilineStop($line, $startsOnCurrentLine)) {
                    $multiline = false;
                    $line = Str\join($buffer, "\n");
                    $buffer = vec[];
                }
            }

            if (!$multiline && !self::isCommentOrWhitespace($line)) {
                $output[] = $line;
            }
        }

        return $output;
    }

    // Split contents on any line ending, as Laravel's preg_split does.
    public static function split(string $contents): vec<string> {
        return Regex\split($contents, re"/\r\n|\r|\n/");
    }

    private static function looksLikeMultilineStart(string $line): bool {
        return Str\contains($line, '="') &&
            !self::looksLikeMultilineStop($line, true);
    }

    private static function looksLikeMultilineStop(
        string $line,
        bool $started,
    ): bool {
        if ($line === '"') {
            return true;
        }

        $count = C\count(Vec\map(
            Regex\every_match(
                Str\replace($line, '\\\\', ''),
                re"/(?=([^\\\\]\"))/",
            ),
            $match ==> $match[0],
        ));

        return $started ? $count > 1 : $count >= 1;
    }

    private static function isCommentOrWhitespace(string $line): bool {
        $line = Str\trim($line);
        return $line === '' || $line[0] === '#';
    }
}
