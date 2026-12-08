namespace Illuminate\Queue\Console\Concerns;

use namespace HH\Lib\Str;

/**
 * Parses a CONNECTION:QUEUE argument. A bare queue name uses the queue
 * manager's default connection, which the command passes in where
 * Laravel reads queue.default from its configuration.
 */
trait ParsesQueue {
    // Parse the queue argument into connection and queue name.
    protected function parseQueue(
        string $queue,
        \Illuminate\Queue\QueueManager $manager,
    ): (string, string) {
        $parts = Str\split($queue, ':', 2);
        $connection = \HH\Lib\C\count($parts) === 2
            ? $parts[0]
            : $manager->getDefaultDriver();
        $name = $parts[1] ?? $parts[0];
        return tuple($connection, $name === '' ? 'default' : $name);
    }
}
