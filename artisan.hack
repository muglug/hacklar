use namespace HH\Lib\{C, Str};

<<__EntryPoint>>
async function artisan(): Awaitable<void> {
  $args = \HH\global_get('argv') as vec<_>;
  if (($args[1] ?? null) !== 'migrate') {
    echo "Usage: make migrate\n";
    exit(2);
  }
  $db = await \App\connect();
  try {
    $ids = await \Lara\Migrator::run($db, \App\migrations());
    echo C\is_empty($ids) ? "Already migrated\n" : Str\join($ids, "\n")."\n";
  } finally {
    await $db->close();
  }
}
