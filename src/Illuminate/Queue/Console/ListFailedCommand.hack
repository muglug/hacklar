namespace Illuminate\Queue\Console;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Hacklar\{OptionType, QueueFailedJobProvider};

// The failed jobs of a connection and queue (the defaults when null).
type FailedJobsResolver = (function(?string, ?string): QueueFailedJobProvider);

type FailedJobRow = shape(
    'id' => string,
    'connection' => string,
    'queue' => string,
    'class' => string,
    'failed_at' => ?string,
);

/**
 * Laravel's queue:failed. Failed jobs are kept with each queue, so
 * --connection and --queue select the store Laravel's single failer
 * holds; the class column is the job name (the inner job's for a job in
 * the bus envelope). Failure times print as UTC
 * Y-m-d H:i:s.
 */
final class ListFailedCommand extends \Illuminate\Console\Command {
    public function __construct(protected FailedJobsResolver $failed) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'queue:failed [--queue=NAME] [--connection=NAME] [--json]',
            0,
            0,
            dict[
                'queue' => OptionType::VALUE,
                'connection' => OptionType::VALUE,
                'json' => OptionType::FLAG,
            ],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $jobs = await $this->getFailedJobs();
        if ($input->flag('json')) {
            await $this->displayFailedJobsAsJson($jobs);
            return;
        }
        if (C\is_empty($jobs)) {
            await $this->components->info('No failed jobs found.');
            return;
        }
        await $this->newLine();
        await $this->displayFailedJobs($jobs);
        await $this->newLine();
    }

    // Compile the failed jobs into a displayable format.
    protected async function getFailedJobs(): Awaitable<vec<FailedJobRow>> {
        $failer = (
            $this->failed
        )($this->option('connection'), $this->option('queue'));
        return
            Vec\map(await $failer->all(), $job ==> $this->parseFailedJob($job));
    }

    // Parse the failed job row.
    protected function parseFailedJob(
        \Hacklar\FailedJob $failed,
    ): FailedJobRow {
        return shape(
            'id' => $failed->id,
            'connection' => $failed->connection,
            'queue' => $failed->queue,
            'class' => $this->matchJobName($failed),
            'failed_at' => $failed->failedAt is null
                ? null
                : \gmdate('Y-m-d H:i:s', $failed->failedAt) as string,
        );
    }

    /**
     * Match the job name from the payload. Laravel reads the command's class
     * from the serialized command; here a batched or chained job is queued
     * inside the bus envelope (Hacklar\QueuedCommand::JOB), whose payload
     * names the job that failed. Any other job is its registered name.
     */
    protected function matchJobName(\Hacklar\FailedJob $failed): string {
        $payload = $failed->payload;
        if ($failed->name !== \Hacklar\QueuedCommand::JOB || $payload is null)
            return $failed->name;
        try {
            return \Hacklar\QueuedCommand::unserialize($payload)->entry['name'];
        } catch (\Throwable $_) {
            return $failed->name;
        }
    }

    // Display the failed jobs in the console.
    protected async function displayFailedJobs(
        vec<FailedJobRow> $jobs,
    ): Awaitable<void> {
        foreach ($jobs as $job)
            await $this->components->twoColumnDetail(
                '<fg=gray>'.($job['failed_at'] ?? '').'</> '.$job['id'],
                '<fg=gray>'.
                $job['connection'].
                '@'.
                $job['queue'].
                '</> '.
                $job['class'],
            );
    }

    // Display the failed jobs as JSON.
    protected async function displayFailedJobsAsJson(
        vec<FailedJobRow> $jobs,
    ): Awaitable<void> {
        await $this->line(\json_encode($jobs) as string);
    }
}
