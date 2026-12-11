namespace Illuminate\Queue\Console;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Hacklar\OptionType;

/**
 * Laravel's queue:retry. Failed jobs are kept with each queue, so
 * --connection and --queue select the store, and the queue's own retry
 * puts the stored delivery back with its attempts reset (dispatching
 * JobRetryRequested) where Laravel pushes the raw payload again. "all", or
 * --queue without IDs, retries every failed job of the store. --range
 * takes a comma-separated list of numeric ranges, since a console option
 * here holds one value; job IDs are hex, so it only matches numeric IDs.
 *
 * Laravel's payload helpers are ported for callers that hold a raw
 * payload: resetAttempts zeroes its attempts, getInstanceFromPayload
 * unserializes its QueuedCommand, and refreshRetryUntil and
 * getQueueableOptions leave it as it is, since a Hack job's policy
 * computes its retry window, and its queue its options, when it runs.
 */
final class RetryCommand extends \Illuminate\Console\Command {
    use \Illuminate\Support\InteractsWithTime;
    use \Illuminate\Queue\Attributes\ReadsQueueAttributes;

    public function __construct(protected FailedJobsResolver $failed) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'queue:retry [ID...] [--queue=NAME] [--connection=NAME] [--range=FROM-TO,...]',
            0,
            \PHP_INT_MAX,
            dict[
                'queue' => OptionType::VALUE,
                'connection' => OptionType::VALUE,
                'range' => OptionType::VALUE,
            ],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $failer = (
            $this->failed
        )($this->option('connection'), $this->option('queue'));
        $ids = await $this->getJobIds($failer);
        $jobsFound = C\count($ids) > 0;
        if ($jobsFound)
            await $this->components
                ->info('Pushing failed queue jobs back onto the queue.');
        foreach ($ids as $id) {
            if (await $failer->find($id) is null) {
                await $this->components
                    ->error('Unable to find failed job with ID ['.$id.'].');
                continue;
            }
            await $this->components
                ->task($id, () ==> $this->retryJob($failer, $id));
        }
        if ($jobsFound) await $this->newLine();
        else await $this->components->info('No retryable jobs found.');
    }

    // Get the job IDs to be retried.
    protected async function getJobIds(
        \Hacklar\QueueFailedJobProvider $failer,
    ): Awaitable<vec<string>> {
        $ids = $this->arguments();
        if ($ids === vec['all']) return await $failer->ids();
        $queue = $this->option('queue');
        if ($ids === vec[] && $queue is nonnull)
            return await $this->getJobIdsByQueue($failer, $queue);
        $ranges = $this->option('range');
        if ($ranges is nonnull)
            $ids = Vec\concat(
                $ids,
                $this->getJobIdsByRanges(Str\split($ranges, ',')),
            );
        return Vec\filter(Vec\unique($ids), $id ==> $id !== '');
    }

    // Get the job IDs of the failed jobs on the queue: the store the
    // --queue option selected.
    protected async function getJobIdsByQueue(
        \Hacklar\QueueFailedJobProvider $failer,
        string $queue,
    ): Awaitable<vec<string>> {
        $ids = await $failer->ids();
        if ($ids === vec[])
            await $this->components
                ->error('Unable to find failed jobs for queue ['.$queue.'].');
        return $ids;
    }

    // Get the job IDs the numeric ranges cover.
    protected function getJobIdsByRanges(vec<string> $ranges): vec<string> {
        $ids = vec[];
        foreach ($ranges as $range) {
            $match = Regex\first_match($range, re'/^([0-9]+)-([0-9]+)$/D');
            if ($match is null) continue;
            $from = (int)$match[1];
            $to = (int)$match[2];
            for ($id = $from; $id <= $to; $id++)
                $ids[] = (string)$id;
        }
        return $ids;
    }

    // Retry the queue job: the store puts it back with its attempts reset.
    protected function retryJob(
        \Hacklar\QueueFailedJobProvider $failer,
        string $id,
    ): Awaitable<bool> {
        return $failer->retry($id);
    }

    // Reset the payload attempts.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function resetAttempts(string $payload): string {
        $decoded = self::decodePayload($payload);
        if (C\contains_key($decoded, 'attempts')) $decoded['attempts'] = 0;
        return \json_encode($decoded) as string;
    }

    // Refresh the retryUntil timestamp of the payload: a Hack job's policy
    // computes its retry window when it runs, so the payload is kept.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function refreshRetryUntil(string $payload): string {
        return \json_encode(self::decodePayload($payload)) as string;
    }

    // Get the queueable options of the job: the retried delivery keeps
    // its own, so there are none to pass.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function getQueueableOptions(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        ?\Illuminate\Queue\Queue $queue,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $job,
    ): dict<string, mixed> {
        return dict[];
    }

    // Get the job instance from the payload: its serialized
    // QueuedCommand.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function getInstanceFromPayload(
        dict<arraykey, mixed> $payload,
    ): \Hacklar\QueuedCommand {
        $data = $payload['data'] ?? null;
        $command =
            $data is KeyedContainer<_, _> ? ($data['command'] ?? null) : null;
        if (!($command is string))
            throw new \RuntimeException('Unable to extract job payload.');
        return \Hacklar\QueuedCommand::unserialize($command);
    }

    private static function decodePayload(
        string $payload,
    ): dict<arraykey, mixed> {
        $decoded = \json_decode($payload, true, 512, \JSON_FB_HACK_ARRAYS);
        return $decoded is dict<_, _> ? $decoded : dict[];
    }
}
