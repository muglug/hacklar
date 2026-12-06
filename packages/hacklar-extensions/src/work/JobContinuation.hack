namespace Lara;

use namespace HH\Lib\{SecureRandom, Str};
abstract final class JobContinuation {
    private static function key(string $route, string $source): string {
        return \hash('sha256', (string)Str\length($route).':'.$route.$source)
            as string;
    }

    public static async function settled(
        \Lara\Executor $db,
        string $route,
        string $source,
    ): Awaitable<bool> {
        $query =
            \Lara\Sql::raw('SELECT id FROM lara_job_continuations WHERE id = ')
                ->then(\Lara\Sql::value(self::key($route, $source)));
        return (await $db->execute($query))['rows'] !== vec[];
    }

    public static async function stage(
        \Lara\Transaction $tx,
        string $route,
        string $source,
        \Lara\JobGroups $groups,
        vec<\Lara\GroupStep> $steps,
    ): Awaitable<void> {
        invariant($steps !== vec[], 'A continuation needs at least one step');
        $id = self::key($route, $source);
        // Keep the receipt and plan together even if the caller catches a staging
        // error and commits the outer transaction.
        await $tx->savepoint(async $scope ==> {
            $candidate = SecureRandom\string(48, '0123456789abcdef');
            await \Lara\Writes::insert(
                $scope,
                'lara_job_continuations',
                vec[dict['id' => $id, 'owner' => $candidate]],
                dict['id' => $id],
            );
            $query = \Lara\Sql::raw(
                'SELECT owner FROM lara_job_continuations WHERE id = ',
            )
                ->then(\Lara\Sql::value($id));
            $row = (
                await $scope->execute(
                    \Lara\JobGroupGraph::current($scope, $query),
                )
            )['rows'][0] ??
                null;
            $owner = ($row['owner'] ?? null) as string;
            if ($owner !== $candidate) return;
            await $groups->dispatchPlan(
                new \Lara\JobGroupPlan(\Lara\JobGroupMode::CHAIN, $steps),
                $scope,
            );
        });
    }
}
