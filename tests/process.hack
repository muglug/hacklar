namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\Str;

<<__EntryPoint>>
async function process_test(): Awaitable<void> {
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
