namespace Lara;

use namespace HH\Lib\C;

abstract final class Migrator {
  public static async function status(
    Database $db,
    vec<Migration> $migrations,
  ): Awaitable<dict<string, bool>> {
    $check = $db->dialect() === Dialect::MYSQL
      ? Sql::raw(
          'SELECT 1 FROM information_schema.tables WHERE table_schema=DATABASE() AND table_name = ',
        )
      : Sql::raw('SELECT 1 FROM sqlite_master WHERE type = ')
        ->then(Sql::value('table'))
        ->then(Sql::raw(' AND name = '));
    $exists = await $db->execute($check->then(Sql::value('lara_migrations')));
    $applied = keyset[];
    if (!C\is_empty($exists['rows'])) {
      $result = await $db->execute(Sql::raw('SELECT id FROM lara_migrations'));
      foreach ($result['rows'] as $row)
        $applied[] = ($row['id'] ?? null) as string;
    }
    $statuses = dict[];
    foreach ($migrations as $migration) {
      $id = $migration['id'];
      $statuses[$id] = C\contains($applied, $id);
    }
    return $statuses;
  }
  public static async function run(
    Database $db,
    vec<Migration> $migrations,
  ): Awaitable<vec<string>> {
    if ($db->dialect() === Dialect::SQLITE) {
      return
        await $db->transaction($tx ==> self::applyAll($tx, $migrations), true);
    }
    return await $db->withConnection(async $conn ==> {
      $lock = Sql::raw('CONCAT(')->then(Sql::value('lara:migrate:'))
        ->then(Sql::raw(', SHA1(DATABASE()))'));
      $locked = await $conn->execute(
        Sql::raw('SELECT GET_LOCK(')->then($lock)
          ->then(Sql::raw(', 30) AS acquired')),
      );
      invariant(
        Value::integer($locked['rows'][0]['acquired'] ?? null) === 1,
        'Migration lock timed out',
      );
      try {
        return await self::applyAll($conn, $migrations);
      } finally {
        await $conn->execute(
          Sql::raw('SELECT RELEASE_LOCK(')->then($lock)->then(Sql::raw(')')),
        );
      }
    });
  }

  private static async function applyAll(
    Executor $db,
    vec<Migration> $migrations,
  ): Awaitable<vec<string>> {
    await $db->execute(
      Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_migrations (id VARCHAR(190) PRIMARY KEY)',
      ),
    );
    $applied = vec[];
    foreach ($migrations as $migration) {
      if (await self::apply($db, $migration)) $applied[] = $migration['id'];
    }
    return $applied;
  }

  private static async function apply(
    Executor $db,
    Migration $migration,
  ): Awaitable<bool> {
    $id = Sql::value($migration['id']);
    $known = await $db->execute(
      Sql::raw('SELECT id FROM lara_migrations WHERE id = ')->then($id),
    );
    if (!C\is_empty($known['rows'])) return false;
    foreach ($migration['statements'] as $statement)
      await $db->execute($statement);
    await $db->execute(
      Sql::raw('INSERT INTO lara_migrations (id) VALUES ')->then($id->parens()),
    );
    return true;
  }
}
