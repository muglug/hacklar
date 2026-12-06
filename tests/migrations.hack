namespace Lara\Test;

use namespace HH\Lib\{C, File};

use namespace Lara;

<<__EntryPoint>>
async function migration_tests(): Awaitable<void> {
  using $temporary = File\temporary_file('lara-test-');
  $file = $temporary->getHandle()->getPath();
  $left = await Lara\SqliteDriver::connect($file);
  try {
    $right = await Lara\SqliteDriver::connect($file);
    try {
      concurrent {
        $a = await Lara\Migrator::run($left, \App\migrations());
        $b = await Lara\Migrator::run($right, \App\migrations());
      }
      invariant(
        C\count($a) + C\count($b) === C\count(\App\migrations()),
        'Migration ledger must apply each ID once',
      );
      await $left->execute(
        Lara\Sql::raw('CREATE TABLE lock_test (id INTEGER PRIMARY KEY)'),
      );
      $waiting = await $left->transaction(
        async $tx ==> {
          await $tx->execute(Lara\Sql::raw('INSERT INTO lock_test VALUES (1)'));
          $insert = Lara\Sql::raw('INSERT INTO lock_test VALUES ')->then(
            Lara\Sql::value(2)->parens(),
          );
          $pending = $right->execute($insert);
          await \HH\Asio\usleep(30000);
          invariant(
            !\HH\Asio\has_finished($pending),
            'Contending writer must yield until commit',
          );
          return shape('insert' => $pending);
        },
        true,
      );
      $write = await $waiting['insert'];
      $rows = await $left->execute(
        Lara\Sql::raw('SELECT id FROM lock_test ORDER BY id'),
      );
      invariant(
        $write['affected'] === 1 && C\count($rows['rows']) === 2,
        'Both writers commit once',
      );
      $bad = shape(
        'id' => '003_test_retry',
        'statements' => vec[
          Lara\Sql::raw('CREATE TABLE pending_test (id INTEGER PRIMARY KEY)'),
          Lara\Sql::raw('INSERT INTO no_such_table (id) VALUES (1)'),
        ],
      );
      try {
        await Lara\Migrator::run($right, vec[$bad]);
        throw new \LogicException('Expected migration failure');
      } catch (\RuntimeException $_) {
      }
      $good =
        shape('id' => $bad['id'], 'statements' => vec[$bad['statements'][0]]);
      $retry = await Lara\Migrator::run($left, vec[$good]);
      invariant(
        $retry === vec[$good['id']],
        'Failed migration must roll back schema and ledger',
      );
      echo "Concurrent migrations and retry passed\n";
    } finally {
      await $right->close();
    }
  } finally {
    await $left->close();
  }
}
