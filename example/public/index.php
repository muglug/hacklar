<?hh
<<__EntryPoint>>
async function serve_example(): Awaitable<void> {
    \Illuminate\Support\Env::load(__DIR__.'/../../.env');
    $maintenance = \App\maintenance()->response();
    if ($maintenance is nonnull) {
        $maintenance->send();
        return;
    }
    $db = await \App\connect();
    $reader = null;
    $workflow = null;
    try {
        $reader = await \App\readReplica();
        $workflow = await \App\openWorkflowStore($db);
        $request = \Illuminate\Http\Request::capture(
            ($method, $path) ==> (
                $method === 'PUT' &&
                \HH\Lib\Str\starts_with($path, '/storage/upload/')
            ) ||
                (
                    $method === 'POST' &&
                    \HH\Lib\Str\starts_with($path, '/workflow/webhook/')
                ),
        );
        $response =
            await \App\application($db, $reader, $workflow)->handle($request);
        await $response->sendAsync();
        await $request->deferred->run();
    } finally {
        try {
            $workflowDb = $workflow['database'] ?? null;
            if ($workflowDb is nonnull) await $workflowDb->close();
        } finally {
            try {
                if ($reader is nonnull) await $reader->close();
            } finally {
                await $db->close();
            }
        }
    }
}
