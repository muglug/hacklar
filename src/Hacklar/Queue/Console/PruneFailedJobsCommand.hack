namespace Hacklar\Queue\Console;

use type Hacklar\Queue\Failed\PrunableFailedJobProvider;

final class PruneFailedJobsCommand {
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
