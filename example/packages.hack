namespace App;

use namespace Hacklar;

function packages(): Hacklar\Packages {
    $packages = new Hacklar\Packages();
    $packages->add('application', shape(
        'commands' => (
            \Hacklar\Console\Application $registry,
            \Hacklar\Database\Connection $_db,
        ) ==> registerCommands($registry),
        'jobs' => (
            Hacklar\JobQueue $registry,
            \Hacklar\Database\Connection $_db,
        ) ==> registerJobs($registry),
    ));
    $packages->add('accounts', shape(
        'routes' => (
            \Hacklar\Routing\Router $router,
            \Hacklar\Container\Container $services,
        ) ==> accountRoutes(
            $router,
            $services->get<\Hacklar\Database\Connection>(),
            $services->get<\Hacklar\Auth\SessionGuard<BrowserUser>>(),
            $services->get<\Hacklar\Session\Middleware\StartSession>(),
            () ==> $services->get<Hacklar\JobQueue>(),
            () ==> $services->get<Hacklar\MailDelivery>(),
        ),
        'jobs' => registerAccountMail<>,
        'commands' => accountCommands<>,
    ));
    $packages->add('search', shape(
        'commands' => searchCommands<>,
        'jobs' => (
            Hacklar\JobQueue $queue,
            \Hacklar\Database\Connection $db,
        ) ==> $queue->register(
            'search.users',
            async $value ==> {
                $index = directoryIndex($db);
                if ($index is nonnull)
                    await syncDirectory(
                        $db,
                        $index,
                        Hacklar\Value::integer($value),
                    );
            },
        ),
    ));
    return $packages;
}

function accountCommands(
    \Hacklar\Console\Application $console,
    \Hacklar\Database\Connection $db,
): void {
    $console->interactive('token:issue PRINCIPAL TTL_SECONDS', 2, 2, async (
        $args,
        $io,
    ) ==> {
        invariant((string)(int)$args[1] === $args[1], 'Expected integer TTL');
        $issued =
            await (new Hacklar\ApiTokens($db))->issue($args[0], (int)$args[1]);
        await $io->out((\json_encode($issued) as string)."\n");
    });
    $console->command('token:revoke ID', 1, 1, async $args ==> {
        if (!await (new Hacklar\ApiTokens($db))->revoke($args[0]))
            throw new \InvalidArgumentException('Unknown token');
    });
}
