namespace Illuminate\Console;

use namespace HH\Lib\{C, Str};
final class CommandInput {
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
    public function integer(
        string $name,
        int $default,
        int $minimum,
        int $maximum,
    ): int {
        $raw = $this->option($name);
        if ($raw is null) return $default;
        $value = (int)$raw;
        if ((string)$value !== $raw || $value < $minimum || $value > $maximum)
            throw new \Lara\CommandUsageError('Invalid --'.$name.' value');
        return $value;
    }
    public static function parse(
        vec<string> $tokens,
        dict<string, \Lara\OptionType> $spec,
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
                throw new \Lara\CommandUsageError('Unknown option --'.$name);
            $value = $pair[1] ?? null;
            if ($kind === \Lara\OptionType::FLAG) {
                if ($value is nonnull)
                    throw new \Lara\CommandUsageError(
                        'Unexpected value for --'.$name,
                    );
                $value = '1';
            } else if ($value is null) {
                $i++;
                $value = $tokens[$i] ?? null;
                if ($value is null || Str\starts_with($value, '--'))
                    throw new \Lara\CommandUsageError(
                        'Expected a value for --'.$name,
                    );
            }
            $values[$name] = $value;
        }
        return new \Illuminate\Console\CommandInput($arguments, $values, $io);
    }
}
