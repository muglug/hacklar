namespace Hacklar;

use namespace HH\Lib\Vec;
abstract final class SqlTokenBuckets {
    public static async function evaluate(
        \Illuminate\Database\Connection $db,
        string $id,
        vec<\Hacklar\TokenBucketSpec> $specs,
        int $now,
        bool $consume,
    ): Awaitable<\Hacklar\TokenBucketDecision> {
        if (!$consume) {
            $state = await self::read($db, $id);
            return
                \Hacklar\TokenBucketMath::assess($specs, $now, $state, false);
        }

        return await $db->transaction(
            async $tx ==> {
                // Establish the row before locking it so unrelated new keys can proceed.
                $full = \Hacklar\TokenBucketMath::full($specs, $now);
                await \Hacklar\Writes::insert(
                    $tx,
                    'lara_token_buckets',
                    vec[dict[
                        'id' => $id,
                        'credits' => self::encode($full),
                        'updated_at' => self::timeBinding($tx, $now),
                        'expires_at' => self::timeBinding(
                            $tx,
                            \Hacklar\TokenBucketMath::expires($specs, $now),
                        ),
                    ]],
                    dict['id' => $id],
                );
                $state = await self::read($tx, $id);
                invariant($state is nonnull, 'Missing locked token bucket');
                $decision = \Hacklar\TokenBucketMath::assess(
                    $specs,
                    $now,
                    $state,
                    true,
                );
                $next = $decision['next'];
                if ($next is nonnull) {
                    $updated = $next['updated_at'];
                    await $tx->execute(
                        \Hacklar\Sql::raw('UPDATE lara_token_buckets SET ')
                            ->then(\Hacklar\Writes::assignments(dict[
                                'credits' => self::encode($next),
                                'updated_at' =>
                                    self::timeBinding($tx, $updated),
                                'expires_at' => self::timeBinding(
                                    $tx,
                                    \Hacklar\TokenBucketMath::expires(
                                        $specs,
                                        $updated,
                                    ),
                                ),
                            ]))
                            ->then(\Hacklar\Sql::raw(' WHERE id = '))
                            ->then(\Hacklar\Sql::value($id)),
                    );
                }
                return $decision;
            },
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    private static function encode(\Hacklar\TokenBucketState $state): string {
        return \json_encode($state['credits']) as string;
    }

    private static function timeBinding(
        \Hacklar\Executor $db,
        int $micros,
    ): arraykey {
        // SQLite's PDO integer binding narrows to 32 bits on pinned HHVM.
        // The column's integer affinity converts the decimal binding exactly.
        return $db->dialect() === \Hacklar\Dialect::SQLITE
            ? (string)$micros
            : $micros;
    }

    private static async function read(
        \Hacklar\Executor $db,
        string $id,
    ): Awaitable<?\Hacklar\TokenBucketState> {
        $sql = \Hacklar\Sql::raw(
            'SELECT credits, updated_at FROM lara_token_buckets WHERE id = ',
        )->then(\Hacklar\Sql::value($id));
        if (
            $db is \Hacklar\Transaction &&
            $db->dialect() === \Hacklar\Dialect::MYSQL
        )
            $sql = $sql->then(\Hacklar\Sql::raw(' FOR UPDATE'));
        $rows = (await $db->execute($sql))['rows'];
        $row = $rows[0] ?? null;
        if ($row is null) return null;
        $credits = \json_decode(
            ($row['credits'] ?? null) as string,
            true,
            512,
            \JSON_FB_HACK_ARRAYS,
        ) as vec<_>;
        return shape(
            'credits' => Vec\map($credits, $credit ==> $credit as int),
            'updated_at' => \Hacklar\Value::integer($row['updated_at'] ?? null),
        );
    }

    public static async function clear(
        \Illuminate\Database\Connection $db,
        string $id,
    ): Awaitable<void> {
        await $db->execute(
            \Hacklar\Sql::raw('DELETE FROM lara_token_buckets WHERE id = ')
                ->then(\Hacklar\Sql::value($id)),
        );
    }

    public static async function prune(
        \Illuminate\Database\Connection $db,
        int $now,
    ): Awaitable<int> {
        return (
            await $db->execute(
                \Hacklar\Sql::raw(
                    'DELETE FROM lara_token_buckets WHERE expires_at <= ',
                )
                    ->then(\Hacklar\Sql::value(self::timeBinding($db, $now))),
            )
        )['affected'];
    }
}
