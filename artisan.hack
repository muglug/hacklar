use namespace HH\Lib\Vec;

<<__EntryPoint>>
async function artisan(): Awaitable<void> {
    $args = \HH\global_get('argv') as vec<_>;
    $settings = \Illuminate\Support\Env::load(__DIR__.'/.env');
    $arguments = Vec\map(Vec\drop($args, 1), $arg ==> $arg as string);
    $command = $arguments[0] ?? null;
    if ($command === 'reverb:start') {
        $console = new \Illuminate\Console\Application(\App\logger());
        \App\reverbCommands($console, $settings);
        exit(await $console->run($arguments));
    }
    if ($command === 'up' || $command === 'down') {
        $console = new \Illuminate\Console\Application(\App\logger());
        \App\maintenance()->commands($console);
        exit(await $console->run($arguments));
    }
    $db = await \App\connect();
    $workflow = null;
    try {
        $workflow = await \App\openWorkflowStore($db);
        $console = \App\commands($db, $workflow);
        \App\reverbCommands($console, $settings);
        $status = await $console->run($arguments);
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
