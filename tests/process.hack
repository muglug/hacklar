namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\{C, Str};

async function process_fakes(): Awaitable<void> {
    $processes = new \Illuminate\Process\Factory();
    invariant(
        !$processes->isRecording() && !$processes->preventingStrayProcesses(),
        'A fresh factory runs real processes',
    );
    $processes = $processes->assertNothingRan();
    $versions = $processes->sequence(vec[
        $processes->result('1.0'),
        $processes->result('', 'broken', 2),
    ]);
    $processes
        ->fake(
            ($command, $_options) ==>
                $command[0] === 'git' ? $processes->result('main') : null,
        )
        ->fake(
            ($command, $options) ==>
                $command[0] === 'tool' ? $versions($command, $options) : null,
        )
        ->preventStrayProcesses();
    $branch = await $processes->run(vec['git', 'branch']);
    $first = await $processes->run(vec['tool', '--version']);
    $second = await $processes->run(vec['tool', '--version']);
    invariant(
        $branch['stdout'] === 'main' &&
            $first['stdout'] === '1.0' &&
            $second['code'] === 2 &&
            $second['stderr'] === 'broken' &&
            $processes->isRecording() &&
            $processes->preventingStrayProcesses() &&
            C\count($processes->recorded()) === 3,
        'Fakes answer in order and are recorded',
    );
    $processes = $processes
        ->assertRan(($command, $_) ==> $command === vec['git', 'branch'])
        ->assertRanTimes(($command, $_) ==> $command[0] === 'tool', 2)
        ->assertRanInOrder(vec[
            (vec<string> $command, Hacklar\ProcessResult $_) ==>
                $command[0] === 'git',
            (vec<string> $_, Hacklar\ProcessResult $result) ==>
                $result['code'] === 0,
            (vec<string> $_, Hacklar\ProcessResult $result) ==>
                $result['code'] === 2,
        ])
        ->assertNotRan(($command, $_) ==> $command[0] === 'rm')
        ->assertDidntRun(($command, $_) ==> $command[0] === 'curl');
    $stray = null;
    try {
        await $processes->run(vec['curl', 'example.test']);
    } catch (\RuntimeException $error) {
        $stray = $error->getMessage();
    }
    $exhausted = null;
    try {
        await $processes->run(vec['tool', 'again']);
    } catch (\OutOfBoundsException $error) {
        $exhausted = $error->getMessage();
    }
    invariant(
        $stray ===
            'Attempted process [curl example.test] without a matching fake.' &&
            $exhausted is nonnull,
        'Stray and exhausted processes fail',
    );
    $loose = (new \Illuminate\Process\Factory())->fake()
        ->preventStrayProcesses(false);
    $quiet = await $loose->run(vec['anything']);
    $loose = $loose->record(vec['manual'], shape(), $loose->result())
        ->recordIfRecording(vec['also'], shape(), $quiet);
    invariant(
        $quiet === $loose->result() && C\count($loose->recorded()) === 3,
        'A bare fake succeeds and manual records are kept',
    );
}

<<__EntryPoint>>
async function process_test(): Awaitable<void> {
    await process_fakes();
    $runner = new \Illuminate\Process\Factory();
    $expected = Str\repeat('test', 40000);
    $arg = "' multi word $;()";
    $observed = new \HH\Lib\Ref('');
    $result = await $runner->run(
        vec[
            'python3',
            '-c',
            'import os,sys;sys.stdout.buffer.write(sys.stdin.buffer.read());sys.stderr.write(os.environ["EXAMPLE"]+sys.argv[1]+os.getcwd());sys.exit(7)',
            $arg,
        ],
        shape(
            'cwd' => '/tmp',
            'env' => dict['EXAMPLE' => 'set'],
            'input' => $expected,
            'output' => ($error, $chunk) ==> {
                if ($error) $observed->value .= $chunk;
            },
        ),
    );
    invariant(
        $result['code'] === 7 &&
            $result['stdout'] === $expected &&
            $result['stderr'] === 'set'.$arg.'/tmp' &&
            $result['stderr'] === $observed->value,
        'Process pipes, cwd, env, argv, status',
    );
    $slow = $runner->start(vec['sleep', '10'], shape('timeout_ms' => 30));
    $stopped = $runner->start(vec['sleep', '10']);
    invariant($stopped->signal(15), 'Signal child');
    $ended = await $stopped->wait();
    $timeout = await $slow->wait();
    invariant(
        $timeout['timed_out'] &&
            $timeout['code'] === 124 &&
            $ended['code'] !== 0,
        'Timeout and signal',
    );
    $slowTimedOut = null;
    try {
        $slow->ensureNotTimedOut();
    } catch (\RuntimeException $error) {
        $slowTimedOut = $error->getMessage();
    }
    $stopped->ensureNotTimedOut();
    $echo = $runner->start(vec['sh', '-c', 'printf out; printf err >&2']);
    $pid = $echo->id();
    await $echo->wait();
    invariant(
        $slowTimedOut ===
            'The process "\'sleep\' \'10\'" exceeded the timeout.' &&
            $slow->command() === "'sleep' '10'" &&
            $pid is int &&
            $pid > 0 &&
            !$echo->running() &&
            $echo->output() === 'out' &&
            $echo->errorOutput() === 'err' &&
            $echo->latestOutput() === 'out' &&
            $echo->latestOutput() === '' &&
            $echo->latestErrorOutput() === 'err',
        'Invoked processes expose their command, id and output',
    );
    $graceful = $runner->start(
        vec[
            'python3',
            '-c',
            "import signal, sys, time\n".
            "def finish(*_):\n    print('stopped', flush=True)\n    sys.exit(0)\n".
            "signal.signal(signal.SIGTERM, finish)\n".
            "print('Re', end='', file=sys.stderr, flush=True)\n".
            "time.sleep(0.02)\n".
            "print('ady', file=sys.stderr, flush=True)\n".
            "time.sleep(10)",
        ],
        shape('timeout_ms' => 0),
    );
    invariant(
        await $graceful->waitUntil(
            ($error, $output) ==> $error && Str\contains($output, 'Ready'),
            2000,
        ),
        'Readiness can match text split across stderr reads',
    );
    $stopped = await $graceful->stop();
    invariant(
        $stopped['code'] === 0 &&
            !$stopped['timed_out'] &&
            $stopped['stdout'] === "stopped\n",
        'Graceful stop delivers TERM and drains final output',
    );

    $hard = $runner->start(
        vec[
            'python3',
            '-c',
            "import signal, time\n".
            "signal.signal(signal.SIGTERM, signal.SIG_IGN)\n".
            "print('ready', flush=True)\n".
            "time.sleep(10)",
        ],
        shape('timeout_ms' => 0),
    );
    invariant(
        await $hard->waitUntil(
            ($error, $out) ==> !$error && $out === "ready\n",
            2000,
        ),
        'Readiness can match stdout',
    );
    $never = await $hard->waitUntil(($_, $_output) ==> false, 10);
    invariant(!$never, 'A readiness timeout leaves the process running');
    $forced = await $hard->stop(25);
    invariant(
        $forced['code'] !== 0 && !$forced['timed_out'],
        'Stop escalates when the child ignores TERM',
    );
    $done = $runner->start(vec['printf', '%s', 'completed output']);
    await $done->wait();
    invariant(
        await $done->waitUntil(
            ($error, $out) ==> !$error && $out === 'completed output',
        ),
        'Output from before readiness monitoring can still match',
    );
    $missing = await $done->waitUntil(($_, $_output) ==> false);
    invariant(!$missing, 'An exited process cannot produce new output');
    $streamed = new \HH\Lib\Ref(vec[]);
    $piped = await $runner->pipe(
        vec[vec['printf', "b\na\n"], vec['sort']],
        ($error, $chunk) ==> {
            if (!$error) $streamed->value[] = $chunk;
        },
    );
    $keys = new \HH\Lib\Ref(keyset[]);
    $together = await $runner->concurrently(
        dict['one' => vec['printf', '1'], 'two' => vec['printf', '2']],
        ($key, $_, $_) ==> {
            $keys->value[] = $key;
        },
    );
    invariant(
        $piped['stdout'] === "a\nb\n" &&
            Str\join($streamed->value, '') === "b\na\na\nb\n" &&
            \HH\Lib\Dict\map($together, $result ==> $result['stdout']) ===
                dict['one' => '1', 'two' => '2'] &&
            \HH\Lib\Keyset\sort($keys->value) === keyset['one', 'two'],
        'Piped commands feed each other and concurrent commands keep their keys',
    );
    $chunks = new \HH\Lib\Ref('');
    $pending = await $runner->newPendingProcess()
        ->command(vec['sh', '-c', 'printf "%s:%s:" "$PENDING" "$(pwd)"; cat'])
        ->path('/tmp')
        ->env(dict['PENDING' => 'yes', 'DROPPED' => 'x'])
        ->env(dict['DROPPED' => null])
        ->input('in')
        ->timeout(30)
        ->run(null, ($_, $chunk) ==> {
            $chunks->value .= $chunk;
        });
    $override = await $runner->newPendingProcess()
        ->forever()
        ->run(vec['sh', '-c', 'printf "${DROPPED:-unset}"']);
    $background = $runner->newPendingProcess()
        ->start(vec['printf', 'started'], ($_, $_) ==> {});
    $started = await $background->wait();
    invariant(
        $pending['stdout'] === 'yes:/tmp:in' &&
            $chunks->value === 'yes:/tmp:in' &&
            $override['stdout'] === 'unset' &&
            $started['stdout'] === 'started',
        'Pending processes carry their command, path, environment and input',
    );
    $pooledKeys = new \HH\Lib\Ref<keyset<arraykey>>(keyset[]);
    $pool = $runner->pool($pool ==> {
        $pool->as('first', vec['printf', 'one'])
            ->command(vec['sh', '-c', 'printf two; exit 3']);
    });
    $invoked = $pool->start(($key, $_, $_) ==> {
        $pooledKeys->value[] = $key;
    });
    $count = $invoked->count();
    $pooled = await $invoked->wait();
    $first = $pooled->offsetGet('first');
    $second = $pooled->offsetGet(0);
    $collected = $pooled->collect();
    invariant(
        $count === 2 &&
            $first is nonnull &&
            $first['stdout'] === 'one' &&
            $second is nonnull &&
            $second['code'] === 3 &&
            $pooled->failed() &&
            !$pooled->successful() &&
            $collected->count() === 2 &&
            C\count($pooledKeys->value) === 2 &&
            C\contains($pooledKeys->value, 'first') &&
            C\contains($pooledKeys->value, 0) &&
            C\is_empty($invoked->running()),
        'Pooled processes run together and report results by key',
    );
    $again = await $runner->pool($pool ==> {
        invariant(
            $pool->command(vec['true'], shape('cwd' => '/tmp')) === $pool,
            'Pool commands chain',
        );
    })
        ->wait();
    invariant(
        $again->successful(),
        'A pool can be started and awaited at once',
    );
    $sleepers = $runner->pool($pool ==> {
        $pool->as('nap', vec['sleep', '10'], shape('timeout_ms' => 0))
            ->command(vec['sleep', '10'], shape('timeout_ms' => 0));
    })
        ->start();
    $names = vec[];
    foreach ($sleepers->getIterator() as $key => $_)
        $names[] = $key;
    $reached = $sleepers->signal(0);
    $stoppedPool = await $sleepers->stop(50);
    $nap = $stoppedPool->offsetGet('nap');
    $stoppedPool->offsetSet('extra', $runner->result('x'));
    $hadExtra = $stoppedPool->offsetExists('extra');
    $stoppedPool->offsetUnset('extra');
    $resultKeys = vec[];
    foreach ($stoppedPool->getIterator() as $key => $_)
        $resultKeys[] = $key;
    invariant(
        $names === vec['nap', 0] &&
            C\count($reached) === 2 &&
            $nap is nonnull &&
            $nap['code'] !== 0 &&
            $hadExtra &&
            $resultKeys === vec['nap', 0],
        'A pool can be signalled, stopped and its results edited',
    );
    $fake = new Hacklar\Testing\FakeProcesses(
        ($args, $opts) ==> shape(
            'code' => 0,
            'stdout' => $args[0].($opts['input'] ?? ''),
            'stderr' => '',
            'timed_out' => false,
        ),
    );
    invariant(
        (await $fake->run(vec['fake'], shape('input' => '!')))['stdout'] ===
            'fake!' &&
            $fake->calls() === vec[vec['fake']],
        'Fake execution',
    );
}
