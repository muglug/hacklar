namespace Hacklar\Test;

use namespace Hacklar;

/**
 * Binds a database batch repository, the batch events and a bus dispatcher
 * for jobs queued on $queue on the global container, as Laravel's
 * BusServiceProvider registers them, and returns the dispatcher.
 */
function bind_test_batches(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $queue,
): \Illuminate\Bus\Dispatcher {
    $services = \Illuminate\Container\Container::getInstance();
    $resolver = $queue->resolver();
    $bus = new \Illuminate\Bus\Dispatcher($resolver, null, $services);
    $services->instance<\Illuminate\Bus\BatchRepository>(
        new \Illuminate\Bus\DatabaseBatchRepository(
            new \Illuminate\Bus\BatchFactory($resolver),
            $db,
            'job_batches',
        ),
    );
    $services->instance<\HackCompat\Bus\BatchEvents>(
        new \HackCompat\Bus\BatchEvents(),
    );
    $services->instance<\Illuminate\Contracts\Bus\Dispatcher>($bus);
    return $bus;
}

// A bus command for a registered job.
function test_command(
    string $name,
    string $payload = '',
): Hacklar\QueuedCommand {
    return new Hacklar\QueuedCommand(
        shape('name' => $name, 'payload' => $payload),
    );
}
