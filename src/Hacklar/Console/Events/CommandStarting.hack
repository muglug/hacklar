namespace Hacklar\Console\Events;

use type Hacklar\Console\OutputStyle;

final class CommandStarting {
    public function __construct(
        public string $command,
        public vec<string> $input,
        public OutputStyle $output,
    ) {}
}
