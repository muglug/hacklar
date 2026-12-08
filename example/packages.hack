namespace App;

use namespace Hacklar;

function packages(): Hacklar\Packages {
    $packages = new Hacklar\Packages();
    $packages->add('application', shape(
        'commands' => (
            \Illuminate\Console\Application $registry,
            \Illuminate\Database\Connection $_db,
        ) ==> registerCommands($registry),
        'jobs' => (
            Hacklar\JobQueue $registry,
            \Illuminate\Database\Connection $_db,
        ) ==> registerJobs($registry),
    ));
    $packages->add('accounts', shape(
        'routes' => (
            \Illuminate\Routing\Router $router,
            \Illuminate\Container\Container $services,
        ) ==> accountRoutes(
            $router,
            $services->get<\Illuminate\Database\Connection>(),
            $services->get<\Illuminate\Auth\SessionGuard<BrowserUser>>(),
            $services->get<\Illuminate\Session\Middleware\StartSession>(),
            () ==> $services->get<Hacklar\JobQueue>(),
            () ==> $services->get<Hacklar\MailDelivery>(),
            $services->get<\Illuminate\Cache\RateLimiter>(),
        ),
        'jobs' => registerAccountMail<>,
        'commands' => accountCommands<>,
    ));
    $packages->add('search', shape(
        'commands' => searchCommands<>,
        'jobs' => (
            Hacklar\JobQueue $queue,
            \Illuminate\Database\Connection $db,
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
    \Illuminate\Console\Application $console,
    \Illuminate\Database\Connection $db,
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
