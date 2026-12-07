use namespace HH\Lib\Vec;
use type Illuminate\Console\Application as ConsoleApplication;
use type Illuminate\Contracts\Console\Kernel as KernelContract;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Console\Kernel;
use type Hacklar\WorkerEvents;

<<__EntryPoint>>
async function artisan(): Awaitable<void> {
    $args = \HH\global_get('argv') as vec<_>;
    $settings = \Illuminate\Support\Env::load(__DIR__.'/.env');
    $arguments = Vec\map(Vec\drop($args, 1), $arg ==> $arg as string);
    $run = async (KernelContract $kernel) ==> {
        $status = await $kernel->handle($arguments);
        await $kernel->terminate($arguments, $status);
        return $status;
    };
    $command = $arguments[0] ?? null;
    if ($command === 'reverb:start') {
        exit(await $run(new Kernel(() ==> {
            $console = new ConsoleApplication(\App\logger());
            \App\reverbCommands($console, $settings);
            return $console;
        })));
    }
    if ($command === 'up' || $command === 'down') {
        exit(await $run(new Kernel(() ==> {
            $console = new ConsoleApplication(\App\logger());
            \App\maintenance()->commands($console);
            return $console;
        })));
    }
    $db = await \App\connect();
    $workflow = null;
    try {
        $workflow = await \App\openWorkflowStore($db);
        $app = Application::configure(__DIR__)
            ->withPackageManifest(\App\packages()->providerManifest())
            ->withServices($services ==> {
                $services->singleton<WorkerEvents>($_ ==> new WorkerEvents());
                $services->singleton<ConsoleApplication>($s ==> {
                    $console = \App\commands(
                        $db,
                        $workflow,
                        false,
                        $s->get<WorkerEvents>(),
                    );
                    \App\reverbCommands($console, $settings);
                    return $console;
                });
            })
            ->withRouting(null, shape('commands' => \App\Routes\console<>))
            ->create();
        $status = await $run($app->service<KernelContract>());
    } finally {
        try {
            $workflowDb = $workflow['database'] ?? null;
            if ($workflowDb is nonnull) await $workflowDb->close();
        } finally {
            await $db->close();
        }
    }
    if ($status !== 0) exit($status);
}
