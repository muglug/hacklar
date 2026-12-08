namespace Illuminate\Queue\Console;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Support\Str as Strings;
use type Hacklar\OptionType;

/**
 * Laravel's queue:clear: deletes the pending and delayed jobs of the
 * comma-separated --queue names (the connection's default queue without
 * it) on the named connection. The queues come from the resolver, as
 * Laravel's queue manager opens a connection. An SQS queue only requests
 * a purge and cannot count it, which the message says. In production it
 * asks for confirmation unless --force is given (ConfirmableTrait), and a
 * prohibited command (Prohibitable) warns; either stops with status 1.
 */
final class ClearCommand extends \Illuminate\Console\Command {
    use \Illuminate\Console\ConfirmableTrait;
    use \Illuminate\Console\Prohibitable;

    public function __construct(
        protected \Illuminate\Queue\QueueManager $manager,
        protected \Illuminate\Bus\QueueResolver $queues,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'queue:clear [CONNECTION] [--queue=NAMES] [--force]',
            0,
            1,
            dict['queue' => OptionType::VALUE, 'force' => OptionType::FLAG],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        if (await $this->isProhibited())
            throw new \Hacklar\CommandFailed('', 1);
        $confirmed = await $this->confirmToProceed();
        if (!$confirmed) throw new \Hacklar\CommandFailed('', 1);
        $connection = $this->argument(0) ?? $this->manager->getDefaultDriver();
        $names = Vec\unique(Vec\filter(
            Vec\map(
                Str\split($this->getQueue($connection), ','),
                $queue ==> Str\trim($queue),
            ),
            $queue ==> $queue !== '',
        ));
        $count = 0;
        $purged = false;
        foreach ($names as $name) {
            $cleared = await ($this->queues)($connection, $name)->clear();
            if ($cleared is null) $purged = true;
            else $count += $cleared;
        }
        $list = Str\join($names, ', ');
        $queues = Strings::plural('queue', C\count($names));
        await $this->components->info(
            $purged
                ? 'Requested a purge of the ['.$list.'] '.$queues
                : 'Cleared '.
                (string)$count.
                ' '.
                Strings::plural('job', $count).
                ' from the ['.
                $list.
                '] '.
                $queues,
        );
    }

    // Get the queue name to clear.
    protected function getQueue(string $connection): string {
        return $this->option('queue') ?? $this->manager->select($connection)[1];
    }
}
