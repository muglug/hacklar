namespace Hacklar;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Database\Connection;
use type Illuminate\Queue\QueuePauseDuration;

final class QueuePauseState {
    const string PERMANENT = 'system.queue.paused';
    const string TIMED = 'system.queue.paused_until';
    private Clock $clock;
    private \Laravel\Feature\SqlFeatureStore $store;

    public function __construct(private Connection $db, ?Clock $clock = null) {
        $this->clock = $clock ?? new Clock();
        $this->store = new \Laravel\Feature\SqlFeatureStore($db);
    }

    public function currentTransaction(): ?Transaction {
        return $this->db->currentTransaction();
    }

    public async function pause(
        ?string $scope,
        ?QueuePauseDuration $ttl = null,
    ): Awaitable<void> {
        $deadline = null;
        if ($ttl is nonnull) {
            invariant($scope is nonnull, 'Global queue pauses do not expire');
            $now = $this->clock->timestamp();
            $deadline = $this->expiresAt($ttl, $now);
            if ($deadline <= $now) {
                await $this->resume($scope);
                return;
            }
        }
        // Earlier workers can only read the permanent boolean. Update both
        // lane rows together so new workers never see a partial replacement.
        $rows = vec[dict[
            'id' => \Laravel\Feature\FeatureFlags::storageKey(
                self::PERMANENT,
                $scope,
            ),
            'enabled' => $deadline is null ? 1 : 0,
            'contents' => $deadline is null ? 'true' : 'false',
        ]];
        if ($scope is nonnull) {
            $rows[] = dict[
                'id' => \Laravel\Feature\FeatureFlags::storageKey(
                    self::TIMED,
                    $scope,
                ),
                'enabled' => $deadline is null ? 0 : 1,
                'contents' => $deadline is null ? 'false' : (string)$deadline,
            ];
        }
        await Writes::upsert(
            $this->db,
            'lara_features',
            $rows,
            vec['id'],
            vec['contents', 'enabled'],
        );
    }

    private function expiresAt(QueuePauseDuration $ttl, int $now): int {
        if ($ttl is \DateTime || $ttl is \DateTimeImmutable)
            return $ttl->getTimestamp();
        if ($ttl is \DateInterval)
            return $this->clock->now()->add($ttl)->getTimestamp();
        if ($ttl <= 0) return $now;
        invariant(
            $now <= \PHP_INT_MAX - $ttl,
            'Queue pause duration is too large',
        );
        return $now + $ttl;
    }

    public async function resume(?string $scope): Awaitable<void> {
        $keys = vec[
            \Laravel\Feature\FeatureFlags::storageKey(self::PERMANENT, $scope),
        ];
        if ($scope is nonnull)
            $keys[] =
                \Laravel\Feature\FeatureFlags::storageKey(self::TIMED, $scope);
        await $this->db->execute(
            Sql::raw('DELETE FROM lara_features WHERE ')
                ->then(Sql::inList('id', $keys)),
        );
    }

    public async function globallyPaused(): Awaitable<bool> {
        $global =
            \Laravel\Feature\FeatureFlags::storageKey(self::PERMANENT, null);
        return (await $this->store->read($global, $global)) === 'true';
    }

    public async function getPausedQueues(
        string $connection,
        vec<string> $queues,
    ): Awaitable<vec<string>> {
        $global =
            \Laravel\Feature\FeatureFlags::storageKey(self::PERMANENT, null);
        $now = $this->clock->timestamp();
        $paused = vec[];
        foreach (Vec\chunk($queues, 250) as $batch) {
            $ids = vec[$global];
            $keys = dict[];
            foreach ($batch as $queue) {
                $scope = $connection.':'.$queue;
                $permanent = \Laravel\Feature\FeatureFlags::storageKey(
                    self::PERMANENT,
                    $scope,
                );
                $timed = \Laravel\Feature\FeatureFlags::storageKey(
                    self::TIMED,
                    $scope,
                );
                $ids[] = $permanent;
                $ids[] = $timed;
                $keys[$queue] = tuple($permanent, $timed);
            }
            $values = await $this->store->readExact($ids);
            if (($values[$global] ?? null) === 'true') {
                $paused = Vec\concat($paused, $batch);
                continue;
            }

            foreach ($batch as $queue) {
                list($permanent, $timed) = $keys[$queue];
                $flag = $values[$permanent] ?? null;
                if (
                    $flag === 'true' ||
                    (
                        $flag === 'false' &&
                        self::isActiveDeadline($values[$timed] ?? null, $now)
                    )
                ) $paused[] = $queue;
            }
        }
        return $paused;
    }

    private static function isActiveDeadline(?string $json, int $now): bool {
        if ($json is null) return false;
        $value = \json_decode($json, true);
        return $value is int && $value > $now;
    }
}
