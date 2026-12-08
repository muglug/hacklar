namespace Illuminate\Queue\Console;

use type Illuminate\Bus\{
    BatchRepository,
    DatabaseBatchRepository,
    PrunableBatchRepository,
};
use type Illuminate\Console\Application as Artisan;

/**
 * Laravel's queue:prune-batches command. The repository is given to the
 * constructor where Laravel resolves it from the container, and the hours
 * options are validated integers.
 */
final class PruneBatchesCommand extends \Illuminate\Console\Command {
    public function __construct(protected BatchRepository $repository) {}

    public function register(Artisan $artisan): void {
        $artisan->options(
            'queue:prune-batches [--hours=N] [--unfinished=N] [--cancelled=N]',
            0,
            0,
            dict[
                'hours' => \Hacklar\OptionType::VALUE,
                'unfinished' => \Hacklar\OptionType::VALUE,
                'cancelled' => \Hacklar\OptionType::VALUE,
            ],
            $input ==> {
                $this->setInput($input);
                return $this->handle(
                    $input->integerBetween('hours', 24, 0, 2147483647),
                    $input->option('unfinished') is null
                        ? null
                        : $input->integerBetween(
                            'unfinished',
                            0,
                            0,
                            2147483647,
                        ),
                    $input->option('cancelled') is null
                        ? null
                        : $input->integerBetween('cancelled', 0, 0, 2147483647),
                );
            },
        );
    }

    // Execute the console command.
    public async function handle(
        int $hours = 24,
        ?int $unfinished = null,
        ?int $cancelled = null,
    ): Awaitable<void> {
        $repository = $this->repository;

        $count = 0;

        if ($repository is PrunableBatchRepository) {
            $count = await $repository->prune(self::hoursAgo($hours));
        }

        await $this->info($count.' entries deleted.');

        if ($unfinished is nonnull) {
            $count = 0;

            if ($repository is DatabaseBatchRepository) {
                $count = await $repository->pruneUnfinished(
                    self::hoursAgo($unfinished),
                );
            }

            await $this->info($count.' unfinished entries deleted.');
        }

        if ($cancelled is nonnull) {
            $count = 0;

            if ($repository is DatabaseBatchRepository) {
                $count = await $repository->pruneCancelled(
                    self::hoursAgo($cancelled),
                );
            }

            await $this->info($count.' cancelled entries deleted.');
        }
    }

    private static function hoursAgo(int $hours): \DateTimeImmutable {
        return
            (new \DateTimeImmutable())->setTimestamp(\time() - $hours * 3600);
    }
}
