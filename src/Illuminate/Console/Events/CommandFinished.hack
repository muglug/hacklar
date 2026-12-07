namespace Illuminate\Console\Events;

use type Illuminate\Console\OutputStyle;

final class CommandFinished {
    public function __construct(
        public string $command,
        public vec<string> $input,
        public OutputStyle $output,
        public int $exitCode,
    ) {}
}
