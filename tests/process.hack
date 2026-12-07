namespace Hacklar\Test;

use namespace HH\Lib\Str;
use type Illuminate\Process\Exceptions\ProcessTimedOutException;

// Real-process behaviour beyond the ported ProcessTest: large stdin, argv
// quoting, environment, signals, graceful and forced stops, and pools.
<<__EntryPoint>>
async function process_test(): Awaitable<void> {
    $runner = new \Illuminate\Process\Factory();
    $expected = Str\repeat('test', 40000);
    $arg = "' multi word $;()";
    $observed = new \HH\Lib\Ref('');
    $result = await $runner
        ->path('/tmp')
        ->env(dict['EXAMPLE' => 'set'])
        ->input($expected)
        ->run(
            vec[
                'python3',
                '-c',
                'import os,sys;sys.stdout.buffer.write(sys.stdin.buffer.read());sys.stderr.write(os.environ["EXAMPLE"]+sys.argv[1]+os.getcwd());sys.exit(7)',
                $arg,
            ],
            ($type, $chunk) ==> {
                if ($type === 'err') $observed->value .= $chunk;
            },
        );
    invariant(
        $result->exitCode() === 7 &&
            $result->output() === $expected &&
            $result->errorOutput() === 'set'.$arg.'/tmp' &&
            $result->errorOutput() === $observed->value,
        'Process pipes, cwd, env, argv, status',
    );

    $slow = $runner->timeout(0.03)->start(vec['sleep', '10']);
    $stopped = $runner->start(vec['sleep', '10']);
    invariant($stopped->signal(15) === $stopped, 'Signal child');
    $ended = await $stopped->wait();
    $timedOut = null;
    try {
        await $slow->wait();
    } catch (ProcessTimedOutException $error) {
        $timedOut = $error;
    }
    invariant(
        $timedOut is nonnull &&
            $timedOut->getMessage() ===
                'The process "\'sleep\' \'10\'" exceeded the timeout of 0.03 seconds.' &&
            $ended->exitCode() === 143,
        'Timeout and signal',
    );
    $slowTimedOut = null;
    try {
        $slow->ensureNotTimedOut();
    } catch (ProcessTimedOutException $error) {
        $slowTimedOut = $error->getMessage();
    }
    $stopped->ensureNotTimedOut();
    $echo = $runner->start('printf out; printf err >&2');
    $pid = $echo->id();
    await $echo->wait();
    invariant(
        $slowTimedOut is nonnull &&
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

    $graceful = $runner->forever()->start(vec[
        'python3',
        '-c',
        "import signal, sys, time\n".
        "def finish(*_):\n    print('stopped', flush=True)\n    sys.exit(0)\n".
        "signal.signal(signal.SIGTERM, finish)\n".
        "print('Ready', file=sys.stderr, flush=True)\n".
        "time.sleep(10)",
    ]);
    $ready = await $graceful->waitUntil(
        ($type, $output) ==> $type === 'err' && Str\contains($output, 'Ready'),
    );
    invariant(
        $graceful->running() && $ready->errorOutput() === "Ready\n",
        'waitUntil returns once the callback matches, leaving it running',
    );
    $code = await $graceful->stop();
    invariant(
        $code === 0 && $graceful->output() === "stopped\n",
        'Graceful stop delivers TERM and drains final output',
    );

    $hard = $runner->forever()->start(vec[
        'python3',
        '-c',
        "import signal, time\n".
        "signal.signal(signal.SIGTERM, signal.SIG_IGN)\n".
        "print('ready', flush=True)\n".
        "time.sleep(10)",
    ]);
    await $hard->waitUntil(
        ($type, $out) ==> $type === 'out' && $out === "ready\n",
    );
    $forced = await $hard->stop(0.025);
    invariant($forced === 137, 'Stop escalates when the child ignores TERM');
    $idle = null;
    try {
        await $runner->idleTimeout(0.05)->run('sleep 5');
    } catch (
        \Illuminate\Process\Exceptions\ProcessIdleTimedOutException $error
    ) {
        $idle = $error->exceededTimeout();
    }
    invariant($idle === 0.05, 'Idle timeouts stop silent processes');

    $streamed = new \HH\Lib\Ref(vec[]);
    $piped = await $runner->pipe(
        vec[vec['printf', "b\na\n"], 'sort'],
        ($type, $chunk, $_) ==> {
            if ($type === 'out') $streamed->value[] = $chunk;
        },
    );
    $keys = new \HH\Lib\Ref(keyset[]);
    $together = await $runner->concurrently(
        $pool ==> {
            $pool->as('one')->command(vec['printf', '1']);
            $pool->as('two')->command(vec['printf', '2']);
        },
        ($_, $_, $key) ==> {
            $keys->value[] = $key;
        },
    );
    invariant(
        $piped->output() === "a\nb\n" &&
            Str\join($streamed->value, '') === "b\na\na\nb\n" &&
            $together->offsetGet('one')->output() === '1' &&
            $together->offsetGet('two')->output() === '2' &&
            \HH\Lib\Keyset\sort($keys->value) === keyset['one', 'two'],
        'Piped commands feed each other and concurrent commands keep their keys',
    );
    $chunks = new \HH\Lib\Ref('');
    $pending = await $runner->newPendingProcess()
        ->command(vec['sh', '-c', 'printf "%s:%s:" "$PENDING" "$(pwd)"; cat'])
        ->path('/tmp')
        ->env(dict['PENDING' => 'yes', 'HOME' => null])
        ->input('in')
        ->timeout(30)
        ->run(null, ($_, $chunk) ==> {
            $chunks->value .= $chunk;
        });
    $unset = await $runner->env(dict['HOME' => null])
        ->run('printf "${HOME:-unset}"');
    invariant(
        $pending->output() === 'yes:/tmp:in' &&
            $chunks->value === 'yes:/tmp:in' &&
            $unset->output() === 'unset',
        'Pending processes carry their command, path, environment and input',
    );
    $sleepers = $runner->pool($pool ==> {
        $pool->as('nap')->forever()->command(vec['sleep', '10']);
        $pool->command(vec['sleep', '10']);
    })
        ->start();
    $names = vec[];
    foreach ($sleepers->getIterator() as $key => $_)
        $names[] = $key;
    $reached = $sleepers->signal(0);
    $stoppedPool = await $sleepers->stop(0.05);
    $results = await $sleepers->wait();
    $results->offsetSet('extra', $runner->result('x'));
    $hadExtra = $results->offsetExists('extra');
    $results->offsetUnset('extra');
    invariant(
        $names === vec['nap', 0] &&
            $reached->count() === 2 &&
            $stoppedPool->count() === 2 &&
            $results->offsetGet('nap')->exitCode() === 143 &&
            $hadExtra &&
            !$results->offsetExists('extra') &&
            $sleepers->running()->count() === 0,
        'A pool can be signalled, stopped and its results edited',
    );
}
