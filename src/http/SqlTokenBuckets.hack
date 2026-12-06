namespace Lara;

use namespace HH\Lib\Vec;

abstract final class SqlTokenBuckets {
  public static async function evaluate(
    Database $db,
    string $id,
    vec<TokenBucketSpec> $specs,
    int $now,
    bool $consume,
  ): Awaitable<TokenBucketDecision> {
    if (!$consume) {
      $state = await self::read($db, $id);
      return TokenBucketMath::assess($specs, $now, $state, false);
    }

    return await $db->transaction(
      async $tx ==> {
        // Establish the row before locking it so unrelated new keys can proceed.
        $full = TokenBucketMath::full($specs, $now);
        await Writes::insert(
          $tx,
          'lara_token_buckets',
          vec[dict[
            'id' => $id,
            'credits' => self::encode($full),
            'updated_at' => self::timeBinding($tx, $now),
            'expires_at' =>
              self::timeBinding($tx, TokenBucketMath::expires($specs, $now)),
          ]],
          dict['id' => $id],
        );
        $state = await self::read($tx, $id);
        invariant($state is nonnull, 'Missing locked token bucket');
        $decision = TokenBucketMath::assess($specs, $now, $state, true);
        $next = $decision['next'];
        if ($next is nonnull) {
          $updated = $next['updated_at'];
          await $tx->execute(
            Sql::raw('UPDATE lara_token_buckets SET ')
              ->then(Writes::assignments(dict[
                'credits' => self::encode($next),
                'updated_at' => self::timeBinding($tx, $updated),
                'expires_at' => self::timeBinding(
                  $tx,
                  TokenBucketMath::expires($specs, $updated),
                ),
              ]))
              ->then(Sql::raw(' WHERE id = '))
              ->then(Sql::value($id)),
          );
        }
        return $decision;
      },
      $db->dialect() === Dialect::SQLITE,
    );
  }

  private static function encode(TokenBucketState $state): string {
    return \json_encode($state['credits']) as string;
  }

  private static function timeBinding(Executor $db, int $micros): arraykey {
    // SQLite's PDO integer binding narrows to 32 bits on pinned HHVM.
    // The column's integer affinity converts the decimal binding exactly.
    return $db->dialect() === Dialect::SQLITE ? (string)$micros : $micros;
  }

  private static async function read(
    Executor $db,
    string $id,
  ): Awaitable<?TokenBucketState> {
    $sql = Sql::raw(
      'SELECT credits, updated_at FROM lara_token_buckets WHERE id = ',
    )->then(Sql::value($id));
    if ($db is Transaction && $db->dialect() === Dialect::MYSQL)
      $sql = $sql->then(Sql::raw(' FOR UPDATE'));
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
      'updated_at' => Value::integer($row['updated_at'] ?? null),
    );
  }

  public static async function clear(
    Database $db,
    string $id,
  ): Awaitable<void> {
    await $db->execute(
      Sql::raw('DELETE FROM lara_token_buckets WHERE id = ')
        ->then(Sql::value($id)),
    );
  }

  public static async function prune(Database $db, int $now): Awaitable<int> {
    return (
      await $db->execute(
        Sql::raw('DELETE FROM lara_token_buckets WHERE expires_at <= ')
          ->then(Sql::value(self::timeBinding($db, $now))),
      )
    )['affected'];
  }
}
