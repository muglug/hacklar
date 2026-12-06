namespace Hacklar;

use namespace HH\Lib\{SecureRandom, Str};
abstract final class JobContinuation {
    private static function key(string $route, string $source): string {
        return \hash('sha256', (string)Str\length($route).':'.$route.$source)
            as string;
    }

    public static async function settled(
        \Hacklar\Executor $db,
        string $route,
        string $source,
    ): Awaitable<bool> {
        $query = \Hacklar\Sql::raw(
            'SELECT id FROM lara_job_continuations WHERE id = ',
        )
            ->then(\Hacklar\Sql::value(self::key($route, $source)));
        return (await $db->execute($query))['rows'] !== vec[];
    }

    public static async function stage(
        \Hacklar\Transaction $tx,
        string $route,
        string $source,
        \Hacklar\JobGroups $groups,
        vec<\Hacklar\GroupStep> $steps,
    ): Awaitable<void> {
        invariant($steps !== vec[], 'A continuation needs at least one step');
        $id = self::key($route, $source);
        // Keep the receipt and plan together even if the caller catches a staging
        // error and commits the outer transaction.
        await $tx->savepoint(async $scope ==> {
            $candidate = SecureRandom\string(48, '0123456789abcdef');
            await \Hacklar\Writes::insert(
                $scope,
                'lara_job_continuations',
                vec[dict['id' => $id, 'owner' => $candidate]],
                dict['id' => $id],
            );
            $query = \Hacklar\Sql::raw(
                'SELECT owner FROM lara_job_continuations WHERE id = ',
            )
                ->then(\Hacklar\Sql::value($id));
            $row = (
                await $scope->execute(
                    \Hacklar\JobGroupGraph::current($scope, $query),
                )
            )['rows'][0] ??
                null;
            $owner = ($row['owner'] ?? null) as string;
            if ($owner !== $candidate) return;
            await $groups->dispatchPlan(
                new \Hacklar\JobGroupPlan(\Hacklar\JobGroupMode::CHAIN, $steps),
                $scope,
            );
        });
    }
}
