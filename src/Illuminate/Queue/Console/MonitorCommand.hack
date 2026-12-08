namespace Illuminate\Queue\Console;

use namespace HH\Lib\{C, Str};
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\Events\QueueBusy;
use type Hacklar\OptionType;

type MonitoredQueue = shape(
    'connection' => string,
    'queue' => string,
    'size' => int,
    'pending' => int,
    'delayed' => int,
    'reserved' => int,
    'oldest_pending' => ?int,
    'status' => string,
);

/**
 * Laravel's queue:monitor: reports the size of each CONNECTION:QUEUE (a
 * bare queue name uses the default connection) and dispatches QueueBusy
 * for each queue holding at least --max jobs. The queues come from the
 * resolver, as Laravel's queue manager opens a connection. The oldest
 * pending job prints as seconds ago where Laravel prints Carbon's
 * diffForHumans.
 */
final class MonitorCommand extends \Illuminate\Console\Command {
    public function __construct(
        protected \Illuminate\Queue\QueueManager $manager,
        protected \Illuminate\Bus\QueueResolver $queues,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected ?Dispatcher<QueueBusy> $events = null,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'queue:monitor QUEUES [--max=N] [--json]',
            1,
            1,
            dict['max' => OptionType::VALUE, 'json' => OptionType::FLAG],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $max = $input->integerBetween('max', 1000, 0, \PHP_INT_MAX);
        $queues = await $this->parseQueues($this->argument(0) ?? '', $max);
        if ($input->flag('json'))
            await $this->line(\json_encode($queues) as string);
        else await $this->displaySizes($queues);
        await $this->dispatchEvents($queues);
    }

    // Parse the queues into an array of connections and queues.
    protected async function parseQueues(
        string $queues,
        int $max,
    ): Awaitable<vec<MonitoredQueue>> {
        $parsed = vec[];
        foreach (Str\split($queues, ',') as $entry) {
            $parts = Str\split($entry, ':', 2);
            if (C\count($parts) === 2) {
                list($connection, $name) = tuple($parts[0], $parts[1]);
            } else {
                list($connection, $name) =
                    tuple($this->manager->getDefaultDriver(), $parts[0]);
            }
            $queue = ($this->queues)($connection, $name);
            $status = await $queue->status();
            $size = $status['ready'] + $status['delayed'] + $status['reserved'];
            $parsed[] = shape(
                'connection' => $connection,
                'queue' => $name,
                'size' => $size,
                'pending' => $status['ready'],
                'delayed' => $status['delayed'],
                'reserved' => $status['reserved'],
                'oldest_pending' =>
                    await $queue->creationTimeOfOldestPendingJob(),
                'status' => $size >= $max ? 'ALERT' : 'OK',
            );
        }
        return $parsed;
    }

    // Display the queue sizes in the console.
    protected async function displaySizes(
        vec<MonitoredQueue> $queues,
    ): Awaitable<void> {
        await $this->newLine();
        await $this->components
            ->twoColumnDetail(
                '<fg=gray>Queue name</>',
                '<fg=gray>Size / Status</>',
            );
        foreach ($queues as $queue) {
            $status = $queue['status'] === 'ALERT'
                ? '<fg=yellow;options=bold>ALERT</>'
                : '<fg=green;options=bold>OK</>';
            await $this->components->twoColumnDetail(
                '['.$queue['connection'].'] '.$queue['queue'],
                '['.(string)$queue['size'].'] '.$status,
            );
            await $this->components
                ->twoColumnDetail('Pending jobs', (string)$queue['pending']);
            await $this->components
                ->twoColumnDetail('Delayed jobs', (string)$queue['delayed']);
            await $this->components
                ->twoColumnDetail('Reserved jobs', (string)$queue['reserved']);
            $oldest = $queue['oldest_pending'];
            await $this->components->twoColumnDetail(
                'Oldest pending job',
                $oldest is null
                    ? 'N/A'
                    : (string)(\time() - $oldest).' seconds ago',
            );
            await $this->line('');
        }
        await $this->newLine();
    }

    // Fire the monitoring events.
    protected async function dispatchEvents(
        vec<MonitoredQueue> $queues,
    ): Awaitable<void> {
        $events = $this->events;
        if ($events is null) return;
        foreach ($queues as $queue) {
            if ($queue['status'] === 'OK') continue;
            await $events->dispatch(
                new QueueBusy(
                    $queue['connection'],
                    $queue['queue'],
                    $queue['size'],
                ),
            );
        }
    }
}
