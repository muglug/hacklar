namespace Illuminate\Foundation\Console;

use namespace HH\Lib\Vec;
use type Illuminate\Contracts\Console\Kernel as KernelContract;

/**
 * Laravel's queued Artisan command, which Kernel::queue() dispatches.
 * Workers find jobs by name rather than by unserializing an object, so
 * the job is queued under JOB with its generated codec (bin/job-codecs)
 * storing the command line as typed JSON; register() adds the handler to
 * a JobQueue, and the worker process must call it.
 */
final class QueuedCommand
    implements
        \Illuminate\Contracts\Queue\ShouldQueue,
        \HackCompat\Queue\Codable {
    use \Illuminate\Bus\Queueable;
    use \Illuminate\Foundation\Bus\Dispatchable;
    use \HackCompat\Queue\Codecs\Illuminate\Foundation\Console\QueuedCommandCodec;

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

    // Hack-only: register the job's handler with a queue, so its worker
    // runs queued commands through the kernel.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Workers register the job. */
    public static function register(
        \Hacklar\JobQueue $jobs,
        KernelContract $kernel,
    ): void {
        $jobs->manageTyped(self::jobCodec(), async ($_attempt, $job) ==> {
            $status = await $job->handle($kernel);
            if ($status !== 0)
                throw new \Hacklar\CommandFailed(
                    'The queued command failed with status '.$status.'.',
                    $status,
                );
        });
    }
}
