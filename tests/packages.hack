namespace Hacklar\Test;

use namespace Hacklar;

final class LabelService {
    public function __construct(public string $name) {}
}

<<__EntryPoint>>
async function package_tests(): Awaitable<void> {
    $transcript = new \HH\Lib\IO\MemoryHandle();
    $errors = new \HH\Lib\IO\MemoryHandle();
    $io = new \Illuminate\Console\OutputStyle(
        new \HH\Lib\IO\MemoryHandle("invalid\r\ndeploy\nyes"),
        $transcript,
        $errors,
        true,
        0,
    );
    $cli = new \Illuminate\Console\Application(null, $io);
    $cli->interactive('select', 0, 0, async ($_, $terminal) ==> {
        $choice =
            await $terminal->choice('Mode', vec['deploy', 'test'], 'test');
        if (await $terminal->confirm('Proceed', true))
            await $terminal->line('mode='.$choice, 1);
    });
    invariant(
        await $cli->run(vec['select', '-v']) === 0 &&
            \HH\Lib\Str\contains($transcript->getBuffer(), 'mode=deploy'),
        'Interactive retry, confirmation and verbose output',
    );
    invariant(
        $errors->getBuffer() === "Select a listed value\n",
        'Validation writes to the error handle',
    );
    $transcript->reset();
    invariant(
        await $cli->run(vec['select', '-n', '-q']) === 0 &&
            $transcript->getBuffer() === '',
        'Unattended quiet defaults',
    );
    $errors->reset();
    $menu = new \Illuminate\Console\OutputStyle(
        new \HH\Lib\IO\MemoryHandle("7\n3,1\n\n"),
        $transcript,
        $errors,
        true,
    );
    $roles = vec[
        shape('value' => 10, 'label' => 'Manager'),
        shape('value' => 20, 'label' => 'Reviewer', 'hint' => 'Can approve'),
        shape('value' => 30, 'label' => 'Auditor'),
    ];
    $selected =
        await $menu->multiSelect('Assign roles', $roles, keyset[], true);
    $primary = await $menu->select('Primary role', $roles, 20);
    $defaults = await $menu->settings(true, 0)
        ->multiSelect('Queued roles', $roles, keyset[30, 10], false);
    invariant(
        $selected === vec[10, 30] &&
            $primary === 20 &&
            $defaults === vec[10, 30] &&
            $errors->getBuffer() === "Select a listed number\n" &&
            \HH\Lib\Str\contains(
                $transcript->getBuffer(),
                '2. Reviewer - Can approve',
            ),
        'Typed menu labels, validation, list order and unattended defaults',
    );
    $services = new \Illuminate\Container\Container();
    $services->bind<LabelService>($_ ==> new LabelService('fresh'));
    $services->get<LabelService>()->name = 'mutated';
    invariant(
        $services->get<LabelService>()->name === 'fresh',
        'Transient factory runs on each resolution',
    );
    $services->instance<LabelService>(new LabelService('replacement'));
    invariant(
        $services->get<LabelService>()->name === 'replacement',
        'An instance replaces the binding',
    );
    $packages = new Hacklar\Packages();
    $packages->add('vendor/route', shape(
        'routes' => (
            \Illuminate\Routing\Router $router,
            \Illuminate\Container\Container $services,
        ) ==> {
            $service = $services->get<LabelService>();
            $router->get(
                '/package',
                async $_ ==> new \Illuminate\Http\Response($service->name, 200),
            );
        },
        'middleware' => vec[async (
            \Illuminate\Http\Request $r,
            \HackCompat\Handler $next,
        ) ==> {
            $out = await $next($r);
            $out->headers['x-package'] = 'active';
            return $out;
        }],
        'migrations' => (Hacklar\Dialect $_) ==> vec[shape(
            'id' => '001',
            'statements' => vec[
                Hacklar\Sql::raw('CREATE TABLE notes (id INTEGER PRIMARY KEY)'),
            ],
        )],
        'seeders' => dict[
            'first' => async (Hacklar\Transaction $tx) ==> {
                await Hacklar\Writes::insert(
                    $tx,
                    'notes',
                    vec[dict['id' => 1]],
                );
            },
        ],
        'check' => () ==> invariant(\is_file(__FILE__), 'Missing package'),
        'assets' => dict[
            'theme/app.css' => shape(
                'file' => __DIR__.'/../resources/css/app.css',
                'type' => 'text/css',
            ),
        ],
        'resources' => dict['template' => __FILE__],
    ));
    $packages->add('vendor/service', shape(
        'services' => (\Illuminate\Container\Container $services) ==> $services
            ->singleton<LabelService>($_ ==> new LabelService('resolved')),
    ));
    $app = \Illuminate\Foundation\Application::configure()->create();
    $packages->web($app);
    $asset = await $app->handle(
        new \Illuminate\Http\Request(
            'HEAD',
            '/vendor/vendor/route/theme/app.css',
        ),
    );
    invariant(
        $asset->status === 200 &&
            ($asset->headers['Content-Type'] ?? '') ===
                'text/css; charset=utf-8',
        'Declared package asset',
    );
    $response =
        await $app->handle(new \Illuminate\Http\Request('GET', '/package'));
    invariant(
        $response->body === 'resolved' &&
            ($response->headers['x-package'] ?? '') === 'active',
        'Cross-package bindings and middleware',
    );
    $db =
        await \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:');
    try {
        $ids = await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            $packages->migrations(Hacklar\Dialect::SQLITE),
        );
        invariant($ids === vec['vendor/route::001'], 'Namespaced migration');
        $seed = $packages->seeders()['vendor/route::first'] ?? null;
        invariant($seed is nonnull, 'Namespaced seeder');
        await $db->transaction($seed);
        invariant(
            (
                await $db->execute(Hacklar\Sql::raw('SELECT id FROM notes'))
            )['rows'] !==
                vec[],
            'Package seed ran',
        );
        invariant(
            \HH\Lib\Str\contains(
                $packages->resource('vendor/route::template'),
                'package_tests',
            ),
            'Explicit resource lookup',
        );
    } finally {
        await $db->close();
    }
}
