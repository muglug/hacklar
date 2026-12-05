namespace Lara\Test;

use namespace Lara;

<<__EntryPoint>>
async function migration_tests(): Awaitable<void> {
  require_once __DIR__.'/../example/bootstrap.hack';
  \App\load_app();
  $file = \tempnam(\sys_get_temp_dir() as string, 'lara-test-') as string;
  try {
    $left = await Lara\SqliteDriver::connect($file, \App\setting('HHVM_BIN', 'hhvm'));
    try {
      $right = await Lara\SqliteDriver::connect($file, \App\setting('HHVM_BIN', 'hhvm'));
      try {
        concurrent {
          $a = await Lara\Migrator::run($left, \App\migrations());
          $b = await Lara\Migrator::run($right, \App\migrations());
        }
        invariant(\count($a) + \count($b) === 2, 'Migration ledger must apply each ID once');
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
        $good = shape('id' => $bad['id'], 'statements' => vec[$bad['statements'][0]]);
        $retry = await Lara\Migrator::run($left, vec[$good]);
        invariant($retry === vec[$good['id']], 'Failed migration must roll back schema and ledger');
        echo "Concurrent migrations and retry passed\n";
      } finally {
        await $right->close();
      }
    } finally {
      await $left->close();
    }
  } finally {
    \unlink($file);
  }
}
