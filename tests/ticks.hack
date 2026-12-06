namespace Hacklar\Test;

use namespace HH\Lib\{C, Str};
use namespace Hacklar;

final class TickProbe {
    public vec<int> $started = vec[];
    public vec<int> $finished = vec[];
    public bool $mainFinished = false;
    public bool $drained = false;
    public int $workerTicks = 0;
}

<<__EntryPoint>>
async function tick_tests(): Awaitable<void> {
    $args = \HH\global_get('argv') as vec<_>;
    if (($args[1] ?? null) === 'signal') {
        await tick_signal_fixture();
        return;
    }
    $logs = new \HH\Lib\Ref<vec<string>>(vec[]);
    $logger = new \Illuminate\Log\Logger(Hacklar\LogLevel::ERROR, $line ==> {
        $logs->value[] = $line;
    });
    $services = new \Illuminate\Container\Container();
    $ticks = new Hacklar\Ticks($services, $logger);
    $probe = new TickProbe();
    $packages = new Hacklar\Packages();
    $packages->add('probe', shape(
        'services' => (\Illuminate\Container\Container $registry) ==>
            $registry->instance<TickProbe>($probe),
        'ticks' => (Hacklar\Ticks $registry) ==> {
            $registry->register(
                'flush',
                30,
                async $context ==> {
                    $state = $context->services->get<TickProbe>();
                    invariant(
                        $context->work->get('last') is null,
                        'Tick context is fresh per invocation',
                    );
                    $context->work->set('last', 'used');
                    if ($context->shuttingDown) {
                        $state->drained = $state->mainFinished &&
                            C\count($state->started) ===
                                C\count($state->finished);
                        return;
                    }
                    $state->started[] = \clock_gettime_ns(\CLOCK_MONOTONIC);
                    if (C\count($state->started) === 2)
                        while (!$state->mainFinished)
                            await \HH\Asio\usleep(1000);
                    await \HH\Asio\usleep(15000);
                    $state->finished[] = \clock_gettime_ns(\CLOCK_MONOTONIC);
                    if (C\count($state->finished) === 1)
                        throw new \DomainException('Fixture failure');
                },
                shape(
                    'immediately' => true,
                    'jitter_ms' => 5,
                    'run_on_shutdown' => true,
                    'when' => $host ==> $host->commandName === 'watch',
                ),
            );
            $registry->register(
                'worker-only',
                1000,
                async $context ==> {
                    $context->services->get<TickProbe>()->workerTicks++;
                },
                shape(
                    'immediately' => true,
                    'when' => $host ==> $host->connection === 'redis' &&
                        C\contains($host->queues, 'high'),
                ),
            );
        },
    ));
    $packages->ticks($ticks);
    $console = (new \Illuminate\Console\Application())->withTicks($ticks);
    $console->command('once', 0, 0, async $_ ==> {});
    $console->longRunning('watch', 0, 0, async ($_, $_io, $scope) ==> {
        $state = $scope->services->get<TickProbe>();
        invariant($scope->host->commandName === 'watch', 'Command host name');
        $deadline = \clock_gettime_ns(\CLOCK_MONOTONIC) + 3000000000;
        while (C\count($state->started) < 2) {
            invariant(
                \clock_gettime_ns(\CLOCK_MONOTONIC) < $deadline,
                'Tick did not resume after its first failure',
            );
            await $scope->pause(5);
        }
        // The second callback has started and must be drained after this returns.
        $state->mainFinished = true;
    });
    await $console->run(vec['once']);
    invariant(
        C\is_empty($probe->started),
        'One-shot commands leave ticks idle',
    );
    $exit = await $console->run(vec['watch']);
    invariant(
        $exit === 0 &&
            C\count($probe->started) === 2 &&
            $probe->started[1] - $probe->finished[0] >= 23000000 &&
            $probe->drained &&
            $probe->workerTicks === 0 &&
            C\count($logs->value) === 1 &&
            Str\contains($logs->value[0], 'DomainException'),
        'Ticks repeat after completion, report errors, and drain before final flush',
    );
    await $ticks->run(
        Hacklar\TickHost::worker('redis', vec['high']),
        async $_ ==> {},
    );
    await $ticks->runOnce('worker-only');
    invariant(
        $probe->workerTicks === 2,
        'Worker filters and named manual ticks',
    );
    try {
        $ticks->register(
            'invalid',
            10,
            async $_ ==> {},
            shape('jitter_ms' => 10),
        );
        invariant_violation('Invalid jitter accepted');
    } catch (\HH\InvariantException $invalid) {
        invariant(
            Str\contains($invalid->getMessage(), 'jitter'),
            'Jitter validation',
        );
    }
    echo "Process tick scopes passed\n";
}

async function tick_signal_fixture(): Awaitable<void> {
    $ticks = new Hacklar\Ticks(
        new \Illuminate\Container\Container(),
        new \Illuminate\Log\Logger(Hacklar\LogLevel::ERROR, $_ ==> {}),
    );
    $ticks->register(
        'flush',
        60000,
        async $context ==> {
            invariant(
                $context->shuttingDown,
                'Expected only the final callback',
            );
            echo "flushed\n";
        },
        shape('run_on_shutdown' => true),
    );
    await $ticks->run(
        Hacklar\TickHost::worker('database', vec['default']),
        async $scope ==> {
            echo "ready\n";
            await $scope->pause(60000);
        },
    );
}
