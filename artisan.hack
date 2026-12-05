<<__EntryPoint>>
async function artisan(): Awaitable<void> {
  require_once __DIR__.'/example/bootstrap.hack';
  \App\load_app();
  $args = \HH\global_get('argv') as vec<_>;
  if (($args[1] ?? null) !== 'migrate') {
    echo "Usage: hhvm artisan.hack migrate\n";
    exit(2);
  }
  $db = await \App\connect();
  try {
    $ids = await \Lara\Migrator::run($db, \App\migrations());
    echo \count($ids) === 0 ? "Already migrated\n" : \implode("\n", $ids)."\n";
  } finally {
    await $db->close();
  }
}
