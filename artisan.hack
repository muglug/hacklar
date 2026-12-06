use namespace HH\Lib\Vec;
use type Illuminate\Console\Application as ConsoleApplication;
use type Illuminate\Foundation\Console\Kernel;

<<__EntryPoint>>
async function artisan(): Awaitable<void> {
    $args = \HH\global_get('argv') as vec<_>;
    $settings = \Illuminate\Support\Env::load(__DIR__.'/.env');
    $arguments = Vec\map(Vec\drop($args, 1), $arg ==> $arg as string);
    $run = async ((function(): ConsoleApplication) $create) ==> {
        $kernel = new Kernel($create);
        $status = await $kernel->handle($arguments);
        await $kernel->terminate($arguments, $status);
        return $status;
    };
    $command = $arguments[0] ?? null;
    if ($command === 'reverb:start') {
        exit(await $run(() ==> {
            $console = new ConsoleApplication(\App\logger());
            \App\reverbCommands($console, $settings);
            return $console;
        }));
    }
    if ($command === 'up' || $command === 'down') {
        exit(await $run(() ==> {
            $console = new ConsoleApplication(\App\logger());
            \App\maintenance()->commands($console);
            return $console;
        }));
    }
    $db = await \App\connect();
    $workflow = null;
    try {
        $workflow = await \App\openWorkflowStore($db);
        $status = await $run(() ==> {
            $console = \App\commands($db, $workflow);
            \App\reverbCommands($console, $settings);
            return $console;
        });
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
