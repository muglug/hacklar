namespace App;

use namespace Lara;

function packages(): Lara\Packages {
    $packages = new Lara\Packages();
    $packages->add('application', shape(
        'commands' => (
            \Illuminate\Console\Application $registry,
            \Illuminate\Database\Connection $_db,
        ) ==> registerCommands($registry),
        'jobs' => (
            Lara\JobQueue $registry,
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
            () ==> $services->get<Lara\JobQueue>(),
            () ==> $services->get<Lara\MailDelivery>(),
        ),
        'jobs' => registerAccountMail<>,
        'commands' => accountCommands<>,
    ));
    $packages->add('search', shape(
        'commands' => searchCommands<>,
        'jobs' => (
            Lara\JobQueue $queue,
            \Illuminate\Database\Connection $db,
        ) ==> $queue->register(
            'search.users',
            async $value ==> {
                $index = directoryIndex($db);
                if ($index is nonnull)
                    await syncDirectory(
                        $db,
                        $index,
                        Lara\Value::integer($value),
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
            await (new Lara\ApiTokens($db))->issue($args[0], (int)$args[1]);
        await $io->out((\json_encode($issued) as string)."\n");
    });
    $console->command('token:revoke ID', 1, 1, async $args ==> {
        if (!await (new Lara\ApiTokens($db))->revoke($args[0]))
            throw new \InvalidArgumentException('Unknown token');
    });
}
