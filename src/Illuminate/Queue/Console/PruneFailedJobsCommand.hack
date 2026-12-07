namespace Illuminate\Queue\Console;

use type Illuminate\Queue\Failed\PrunableFailedJobProvider;

final class PruneFailedJobsCommand extends \Illuminate\Console\Command {
    public function handle(
        PrunableFailedJobProvider $provider,
        int $hours = 24,
    ): Awaitable<int> {
        invariant(
            $hours >= 0 && $hours <= 2147483647,
            'Invalid failed-job age',
        );
        $before =
            (new \DateTimeImmutable())->setTimestamp(\time() - $hours * 3600);
        return $provider->prune($before);
    }
}
