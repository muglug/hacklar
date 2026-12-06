namespace Illuminate\Process;

use namespace HH\Lib\{C, Math, Regex, Str, Vec};
final class Factory implements \Hacklar\ProcessRunner {
    public function run(
        vec<string> $argv,
        \Hacklar\ProcessOptions $options = shape(),
    ): Awaitable<\Hacklar\ProcessResult> {
        return $this->start($argv, $options)->wait();
    }

    public function start(
        vec<string> $argv,
        \Hacklar\ProcessOptions $options = shape(),
    ): \Illuminate\Process\InvokedProcess {
        invariant(
            !C\is_empty($argv) &&
                $argv[0] !== '' &&
                !Str\starts_with($argv[0], '-'),
            'Expected an executable',
        );
        $parts = vec[];
        foreach ($options['env'] ?? dict[] as $name => $value) {
            invariant(
                Regex\matches($name, re'/^[A-Za-z_][A-Za-z0-9_]*$/D'),
                'Invalid environment name',
            );
            $parts[] = $value is null
                ? 'unset '.$name
                : 'export '.$name.'='.self::quote($value);
        }
        $parts[] =
            'exec '.Str\join(Vec\map($argv, $arg ==> self::quote($arg)), ' ');
        $timeout = $options['timeout_ms'] ?? 60000;
        invariant($timeout >= 0, 'Invalid process timeout');
        $pipes = null;
        $process = \proc_open(
            Str\join($parts, '; '),
            dict[
                0 => vec['pipe', 'r'],
                1 => vec['pipe', 'w'],
                2 => vec['pipe', 'w'],
            ],
            inout $pipes,
            $options['cwd'] ?? null,
        );
        invariant(
            $process is resource && $pipes is nonnull,
            'Cannot start process',
        );
        return new \Illuminate\Process\InvokedProcess(
            $process,
            ($pipes[0] ?? null) as resource,
            ($pipes[1] ?? null) as resource,
            ($pipes[2] ?? null) as resource,
            $options,
            $timeout,
        );
    }
    private static function quote(string $arg): string {
        invariant(
            !Str\contains($arg, "\0"),
            'Process argument contains a null byte',
        );
        return \escapeshellarg($arg);
    }
}
