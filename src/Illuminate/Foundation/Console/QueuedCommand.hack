namespace Illuminate\Foundation\Console;

use namespace HH\Lib\Vec;
use type Illuminate\Contracts\Console\Kernel as KernelContract;

/**
 * Laravel's queued Artisan command, which Kernel::queue() dispatches.
 * Workers find jobs by name rather than by unserializing an object, so
 * the job is queued under JOB with the command line as its JSON payload;
 * register() adds the handler to a JobQueue, and the worker process must
 * call it.
 */
final class QueuedCommand implements \Illuminate\Contracts\Queue\ShouldQueue {
    use \Illuminate\Bus\Queueable;

    // The job name the command is queued under.
    const string JOB = 'illuminate.queued-command';

    // Create a new job instance; the data is the command name and its
    // arguments.
    public function __construct(protected vec<string> $data) {}

    // Execute the job.
    public function handle(KernelContract $kernel): Awaitable<int> {
        return $kernel->call($this->data[0] ?? '', Vec\drop($this->data, 1));
    }

    // Get the display name for the queued job.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function displayName(): string {
        return $this->data[0] ?? '';
    }

    // Hack-only: the bus command that pushes this job.
    public function toQueuedCommand(): \Hacklar\QueuedCommand {
        $entry = shape(
            'name' => self::JOB,
            'payload' => (string)\json_encode($this->data),
        );
        $delay = $this->delay;
        if ($delay is nonnull && $delay > 0) $entry['delay'] = $delay;
        return $this->withJobOptions(
            new \Hacklar\QueuedCommand($entry, $this->connection, $this->queue),
        );
    }

    // Hack-only: the job a queued payload describes.
    private static function fromPayload(string $payload): QueuedCommand {
        $data = \json_decode($payload, true, 512, \JSON_FB_HACK_ARRAYS);
        if (!($data is vec<_>))
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Malformed queued command',
            );
        return new QueuedCommand(Vec\map($data, $item ==> (string)$item));
    }

    // Hack-only: register the job's handler with a queue, so its worker
    // runs queued commands through the kernel.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Workers register the job. */
    public static function register(
        \Hacklar\JobQueue $jobs,
        KernelContract $kernel,
    ): void {
        $jobs->register(self::JOB, async (string $payload) ==> {
            $status = await self::fromPayload($payload)->handle($kernel);
            if ($status !== 0)
                throw new \Hacklar\CommandFailed(
                    'The queued command failed with status '.$status.'.',
                    $status,
                );
        });
    }
}
