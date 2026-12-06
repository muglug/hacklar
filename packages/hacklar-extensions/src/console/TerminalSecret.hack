namespace Hacklar;

use namespace HH\Lib\OS;
final class ConsolePromptCancelled extends \RuntimeException {}

// The helper only controls echo. Its lifeline closes when the command exits,
// including when an interrupt prevents the command from running its finally.
abstract final class TerminalSecret {
    const string GUARD = <<<'SH'
trap '' HUP INT QUIT TERM TSTP TTOU
old=$(stty -g <&3) || exit 1
trap 'stty "$old" <&3 || exit 1' 0
stty -echo -echonl -ixon icanon isig susp undef <&3 || exit 1
printf R || exit 1
IFS= read -r ignored || :
SH;

    private static bool $active = false;

    public static async function read<T>(
        OS\FileDescriptor $terminal,
        (function(): Awaitable<T>) $read,
    ): Awaitable<T> {
        if (self::$active)
            throw new \Hacklar\CommandUsageError(
                'A secret prompt is already active',
            );
        self::$active = true;
        try {
            return await self::guard($terminal, $read);
        } finally {
            self::$active = false;
        }
    }

    private static async function guard<T>(
        OS\FileDescriptor $terminal,
        (function(): Awaitable<T>) $read,
    ): Awaitable<T> {
        if (!OS\isatty($terminal))
            throw new \Hacklar\CommandUsageError(
                'A terminal is required to enter a secret',
            );
        $pipes = null;
        // This descriptor is only for stty's ioctls. User input is read by HSL.
        $child = \proc_open(
            'exec /bin/sh -c '.\escapeshellarg(self::GUARD),
            dict[
                0 => vec['pipe', 'r'],
                1 => vec['pipe', 'w'],
                2 => vec['file', '/dev/null', 'w'],
                3 => vec['file', 'php://stdin', 'r'],
            ],
            inout $pipes,
            null,
            dict['PATH' => '/usr/bin:/bin', 'LC_ALL' => 'C'],
        );
        if (!($child is resource) || $pipes is null)
            throw new \Hacklar\CommandUsageError(
                'Cannot start terminal echo control',
            );
        $lifeline = ($pipes[0] ?? null) as resource;
        $status = ($pipes[1] ?? null) as resource;
        $hidden = false;
        try {
            $hidden = \fread($status, 1) === 'R';
            if (!$hidden)
                throw new \Hacklar\CommandUsageError(
                    'Cannot disable terminal echo for a secret prompt',
                );
            return await $read();
        } finally {
            \fclose($lifeline);
            \fclose($status);
            $exit = \proc_close($child);
            if ($hidden && $exit !== 0)
                throw new \RuntimeException('Cannot restore terminal settings');
        }
    }
}
