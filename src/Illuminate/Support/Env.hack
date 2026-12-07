namespace Illuminate\Support;

use namespace HH\Lib\{C, Regex, Str};
abstract final class Env {
    public static function get(string $name, string $fallback): string {
        $value = \getenv($name);
        return $value is string ? $value : $fallback;
    }

    public static function integer(string $name, int $fallback): int {
        $value = self::get($name, (string)$fallback);
        invariant(
            (string)(int)$value === $value,
            'Expected an integer for %s',
            $name,
        );
        return (int)$value;
    }

    public static function flag(string $name, bool $fallback): bool {
        switch (Str\lowercase(self::get($name, $fallback ? 'true' : 'false'))) {
            case '1':
            case 'true':
            case 'on':
            case 'yes':
                return true;
            case '0':
            case 'false':
            case 'off':
            case 'no':
            case '':
                return false;
            default:
                throw
                    new \InvalidArgumentException('Invalid boolean for '.$name);
        }
    }

    // Validate the complete file before publishing settings to the request
    // environment, where libraries and child processes can also read them.
    public static function load(string $path): dict<string, string> {
        if (!\file_exists($path)) return dict[];
        $text = \file_get_contents($path);
        invariant($text is string, 'Cannot read environment file');
        $values = dict[];
        foreach (Str\split($text, "\n") as $i => $raw) {
            $line = Str\trim($raw);
            if ($line === '' || Str\starts_with($line, '#')) continue;
            $line = Str\strip_prefix($line, 'export ');
            $pair = Str\split($line, '=', 2);
            $name = Str\trim($pair[0]);
            invariant(
                C\count($pair) === 2 &&
                    Regex\matches($name, re'/^[a-zA-Z_][a-zA-Z_0-9]*$/D'),
                'Invalid environment assignment on line %d',
                $i + 1,
            );
            $values[$name] = self::value(Str\trim($pair[1]), $values, $i + 1);
        }
        foreach ($values as $name => $value) {
            $external = \getenv($name);
            if ($external is string) $values[$name] = $external;
            else
                invariant(
                    \putenv($name.'='.$value) === true,
                    'Cannot set %s',
                    $name,
                );
        }
        return $values;
    }

    private static function value(
        string $source,
        dict<string, string> $values,
        int $line,
    ): string {
        $size = Str\length($source);
        if ($size === 0) return '';
        $quote = $source[0] === "'" || $source[0] === '"' ? $source[0] : '';
        $out = '';
        for ($i = $quote === '' ? 0 : 1; $i < $size; $i++) {
            $c = $source[$i];
            if ($c === $quote) {
                $tail = Str\trim(Str\slice($source, $i + 1));
                invariant(
                    $tail === '' || Str\starts_with($tail, '#'),
                    'Unexpected text on environment line %d',
                    $line,
                );
                return $out;
            }
            if (
                $quote === '' &&
                $c === '#' &&
                (
                    $i === 0 ||
                    $source[$i - 1] === ' ' ||
                    $source[$i - 1] === "\t"
                )
            ) break;
            if ($c === "\\" && $quote !== "'") {
                $i++;
                invariant(
                    $i < $size,
                    'Incomplete escape on environment line %d',
                    $line,
                );
                $next = $source[$i];
                if ($quote === '"') {
                    switch ($next) {
                        case 'n':
                            $out .= "\n";
                            break;
                        case 'r':
                            $out .= "\r";
                            break;
                        case 't':
                            $out .= "\t";
                            break;
                        case '"':
                        case '$':
                        case "\\":
                            $out .= $next;
                            break;
                        default:
                            $out .= "\\".$next;
                    }
                } else $out .= $next;
            } else if (
                $quote !== "'" &&
                $c === '$' &&
                $i + 1 < $size &&
                $source[$i + 1] === '{'
            ) {
                $end = Str\search($source, '}', $i + 2);
                invariant(
                    $end is nonnull,
                    'Unclosed variable on environment line %d',
                    $line,
                );
                $var = Str\slice($source, $i + 2, $end - $i - 2);
                invariant(
                    Regex\matches($var, re'/^[A-Za-z_][A-Za-z0-9_]*$/D'),
                    'Invalid variable on environment line %d',
                    $line,
                );
                $out .= self::get($var, $values[$var] ?? '');
                $i = $end;
            } else $out .= $c;
        }
        invariant(
            $quote === '',
            'Unclosed quote on environment line %d',
            $line,
        );
        return Str\trim_right($out);
    }
}
