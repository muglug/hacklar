namespace Hacklar;

use namespace HH\Lib\{C, Math, Regex, Str, Vec};
type ProcessOptions = shape(
    ?'cwd' => string,
    ?'env' => dict<string, ?string>,
    ?'input' => string,
    ?'timeout_ms' => int,
    ?'output' => (function(bool, string): void),
);
type ProcessResult = shape(
    'code' => int,
    'stdout' => string,
    'stderr' => string,
    'timed_out' => bool,
);

interface ProcessRunner {
    public function run(
        vec<string> $argv,
        \Hacklar\ProcessOptions $options = shape(),
    ): Awaitable<\Hacklar\ProcessResult>;
}
