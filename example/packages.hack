namespace App;

use namespace Lara;

function packages(): Lara\Packages {
  $packages = new Lara\Packages();
  $packages->add('application', shape(
    'commands' => (Lara\Console $registry, Lara\Database $_db) ==>
      registerCommands($registry),
    'jobs' => (Lara\JobQueue $registry, Lara\Database $_db) ==>
      registerJobs($registry),
  ));
  $packages->add('accounts', shape(
    'routes' => (Lara\Router $router, Lara\Services $services) ==>
      accountRoutes(
        $router,
        $services->get<Lara\Database>(),
        $services->get<Lara\SessionGuard<BrowserUser>>(),
        $services->get<Lara\Sessions>(),
        () ==> $services->get<Lara\JobQueue>(),
        () ==> $services->get<Lara\MailDelivery>(),
      ),
    'jobs' => registerAccountMail<>,
    'commands' => accountCommands<>,
  ));
  $packages->add('search', shape(
    'commands' => searchCommands<>,
    'jobs' => (Lara\JobQueue $queue, Lara\Database $db) ==> $queue->register(
      'search.users',
      async $value ==> {
        $index = directoryIndex($db);
        if ($index is nonnull)
          await syncDirectory($db, $index, Lara\Value::integer($value));
      },
    ),
  ));
  return $packages;
}

function accountCommands(Lara\Console $console, Lara\Database $db): void {
  $console->interactive('token:issue PRINCIPAL TTL_SECONDS', 2, 2, async (
    $args,
    $io,
  ) ==> {
    invariant((string)(int)$args[1] === $args[1], 'Expected integer TTL');
    $issued = await (new Lara\ApiTokens($db))->issue($args[0], (int)$args[1]);
    await $io->out((\json_encode($issued) as string)."\n");
  });
  $console->command('token:revoke ID', 1, 1, async $args ==> {
    if (!await (new Lara\ApiTokens($db))->revoke($args[0]))
      throw new \InvalidArgumentException('Unknown token');
  });
}
