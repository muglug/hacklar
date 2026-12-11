namespace Illuminate\Console;

use namespace HH\Lib\{C, Dict, Str};
use type Illuminate\Support\Traits\DataKeys;
final class CommandInput {
    use \Illuminate\Support\Traits\Dumpable;
    use \Illuminate\Support\Traits\InteractsWithData;

    private function __construct(
        public vec<string> $arguments,
        private dict<string, string> $options,
        public \Illuminate\Console\OutputStyle $io,
    ) {}
    public function flag(string $name): bool {
        return C\contains_key($this->options, $name);
    }
    public function option(string $name): ?string {
        return $this->options[$name] ?? null;
    }
    // Laravel's InputInterface::setOption(), as a prompt fills in an option.
    public function setOption(string $name, string $value): void {
        $this->options[$name] = $value;
    }
    // Get all of the arguments passed to the command, by position.
    public function arguments(): vec<string> {
        return $this->arguments;
    }

    // Get the instance as an array: all() of the input.
    public function toArray(): dict<arraykey, mixed> {
        return $this->all();
    }

    // Every option given, with flags as '1'.
    public function options(): dict<string, string> {
        return $this->options;
    }
    // Options and positional arguments, as Laravel merges them; arguments
    // are keyed by position.
    public function all(
        ?DataKeys $keys = null,
        arraykey ...$more
    ): dict<arraykey, mixed> {
        $input = Dict\merge($this->options, dict($this->arguments));
        return $keys is null || $keys === vec[]
            ? $input
            : self::selectInputPaths($input, $keys, $more);
    }

    <<__Override>>
    protected function data(
        ?arraykey $key = null,
        mixed $default = null,
    ): mixed {
        $input = $this->all();
        return
            $key is null ? $input : self::readInputPath($input, $key, $default);
    }

    // An option that must be an integer within the bounds, or a usage error.
    public function integerBetween(
        string $name,
        int $default,
        int $minimum,
        int $maximum,
    ): int {
        $raw = $this->option($name);
        if ($raw is null) return $default;
        $value = (int)$raw;
        if ((string)$value !== $raw || $value < $minimum || $value > $maximum)
            throw new \Hacklar\CommandUsageError('Invalid --'.$name.' value');
        return $value;
    }
    public static function parse(
        vec<string> $tokens,
        dict<string, \Hacklar\OptionType> $spec,
        \Illuminate\Console\OutputStyle $io,
    ): \Illuminate\Console\CommandInput {
        $arguments = vec[];
        $values = dict[];
        $literal = false;
        for ($i = 0; $i < C\count($tokens); $i++) {
            $token = $tokens[$i];
            if (!$literal && $token === '--') {
                $literal = true;
                continue;
            }
            if ($literal || !Str\starts_with($token, '--')) {
                $arguments[] = $token;
                continue;
            }
            $pair = Str\split(Str\slice($token, 2), '=', 2);
            $name = $pair[0];
            $kind = $spec[$name] ?? null;
            if ($kind is null)
                throw new \Hacklar\CommandUsageError('Unknown option --'.$name);
            $value = $pair[1] ?? null;
            if ($kind === \Hacklar\OptionType::FLAG) {
                if ($value is nonnull)
                    throw new \Hacklar\CommandUsageError(
                        'Unexpected value for --'.$name,
                    );
                $value = '1';
            } else if ($value is null) {
                $i++;
                $value = $tokens[$i] ?? null;
                if ($value is null || Str\starts_with($value, '--'))
                    throw new \Hacklar\CommandUsageError(
                        'Expected a value for --'.$name,
                    );
            }
            $values[$name] = $value;
        }
        return new \Illuminate\Console\CommandInput($arguments, $values, $io);
    }
}
