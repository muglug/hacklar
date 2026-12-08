namespace Illuminate\Console;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type HackCompat\Console\{InputArgument, InputOption};

/**
 * Laravel's command signature parser: "name {argument} {--option=}" into
 * the name, the arguments and the options. Symfony's InputArgument and
 * InputOption are HackCompat\Console's stand-ins.
 */
abstract final class Parser {
    // Parse the given console command definition into an array.
    public static function parse(
        string $expression,
    ): (string, vec<InputArgument>, vec<InputOption>) {
        $name = self::name($expression);

        $matches = Regex\every_match($expression, re'/\{\s*(.*?)\s*\}/');
        if (C\count($matches) > 0) {
            list($arguments, $options) =
                self::parameters(Vec\map($matches, $match ==> $match[1]));
            return tuple($name, $arguments, $options);
        }

        return tuple($name, vec[], vec[]);
    }

    // Extract the name of the command from the expression.
    protected static function name(string $expression): string {
        $match = Regex\first_match($expression, re'/[^\s]+/');
        if ($match is null)
            throw new \InvalidArgumentException(
                'Unable to determine command name from signature.',
            );

        return $match[0];
    }

    // Extract all parameters from the tokens.
    protected static function parameters(
        vec<string> $tokens,
    ): (vec<InputArgument>, vec<InputOption>) {
        $arguments = vec[];
        $options = vec[];

        foreach ($tokens as $token) {
            $match = Regex\first_match($token, re'/^-{2,}(.*)/');
            if ($match is nonnull) {
                $options[] = self::parseOption($match[1]);
            } else {
                $arguments[] = self::parseArgument($token);
            }
        }

        return tuple($arguments, $options);
    }

    // Parse an argument expression.
    protected static function parseArgument(string $token): InputArgument {
        list($token, $description) = self::extractDescription($token);

        if (Str\ends_with($token, '?*'))
            return new InputArgument(
                Str\trim($token, '?*'),
                InputArgument::IS_ARRAY,
                $description,
            );
        if (Str\ends_with($token, '*'))
            return new InputArgument(
                Str\trim($token, '*'),
                InputArgument::IS_ARRAY | InputArgument::REQUIRED,
                $description,
            );
        if (Str\ends_with($token, '?'))
            return new InputArgument(
                Str\trim($token, '?'),
                InputArgument::OPTIONAL,
                $description,
            );
        $match = Regex\first_match($token, re'/(.+)\=\*(.+)/');
        if ($match is nonnull)
            return new InputArgument(
                $match[1],
                InputArgument::IS_ARRAY,
                $description,
                Regex\split($match[2], re'/,\s?/'),
            );
        $match = Regex\first_match($token, re'/(.+)\=(.+)/');
        if ($match is nonnull)
            return new InputArgument(
                $match[1],
                InputArgument::OPTIONAL,
                $description,
                $match[2],
            );
        return new InputArgument($token, InputArgument::REQUIRED, $description);
    }

    // Parse an option expression.
    protected static function parseOption(string $token): InputOption {
        list($token, $description) = self::extractDescription($token);

        $matches = Regex\split($token, re'/\s*\|\s*/', 2);

        $shortcut = null;

        if (C\count($matches) > 1) {
            $shortcut = $matches[0];
            $token = $matches[1];
        }

        if (Str\ends_with($token, '='))
            return new InputOption(
                Str\trim($token, '='),
                $shortcut,
                InputOption::VALUE_OPTIONAL,
                $description,
            );
        if (Str\ends_with($token, '=*'))
            return new InputOption(
                Str\trim($token, '=*'),
                $shortcut,
                InputOption::VALUE_OPTIONAL | InputOption::VALUE_IS_ARRAY,
                $description,
            );
        $match = Regex\first_match($token, re'/(.+)\=\*(.+)/');
        if ($match is nonnull)
            return new InputOption(
                $match[1],
                $shortcut,
                InputOption::VALUE_OPTIONAL | InputOption::VALUE_IS_ARRAY,
                $description,
                Regex\split($match[2], re'/,\s?/'),
            );
        $match = Regex\first_match($token, re'/(.+)\=(.+)/');
        if ($match is nonnull)
            return new InputOption(
                $match[1],
                $shortcut,
                InputOption::VALUE_OPTIONAL,
                $description,
                $match[2],
            );
        return new InputOption(
            $token,
            $shortcut,
            InputOption::VALUE_NONE,
            $description,
        );
    }

    // Parse the token into its token and description segments.
    protected static function extractDescription(
        string $token,
    ): (string, string) {
        $parts = Regex\split(Str\trim($token), re'/\s+:\s+/', 2);

        return C\count($parts) === 2
            ? tuple($parts[0], $parts[1])
            : tuple($token, '');
    }
}
