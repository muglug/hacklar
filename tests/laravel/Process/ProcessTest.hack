namespace Hacklar\Test\Laravel\Process;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Process\ProcessResult;
use type Illuminate\Process\{Factory, Pipe, Pool};
use type Illuminate\Process\Exceptions\{
    ProcessFailedException,
    ProcessIdleTimedOutException,
    ProcessTimedOutException,
};

/**
 * Port of laravel/framework tests/Process/ProcessTest.php.
 *
 * Running and waiting are asynchronous here (see InvokedProcess), so the
 * tests await run(), wait(), waitUntil() and stop(), and a test that
 * expects an exception from them catches it with thrown(). Output
 * callbacks are typed (stream, chunk) callbacks, fake callbacks take the
 * pending process, and assertion callbacks take the pending process and
 * the result, so the zero- and one-argument PHP closures gain parameters.
 * Pool and pipe callbacks add their processes rather than returning them.
 * Pool results and iteration use offsetGet() and getIterator(), as Hack
 * does not call ArrayAccess for $results[$key]. Assertion failures are
 * invariant violations rather than PHPUnit's AssertionFailedError. The
 * listing commands use this file's name, ProcessTest.hack.
 *
 * testATimeoutCanBeSetWithACarbonInterval and the sub-second timeout tests
 * pass seconds as a float: there is no CarbonInterval.
 * testFakeInvokedProcessStopsInvokingOutputHandlerWhenStoppedFromWithinIt
 * keeps the stop() awaitable the handler starts and awaits it afterwards.
 *
 * Left out:
 * - testPendingProcessIsMacroable: Macroable relies on __call, which Hack
 *   does not have.
 */
final class ProcessTest extends TestCase {
    public async function testSuccessfulProcess(): Awaitable<void> {
        $factory = new Factory();
        $result = await $factory->path(__DIR__)->run($this->ls());

        self::assertInstanceOf(ProcessResult::class, $result);
        self::assertTrue($result->successful());
        self::assertFalse($result->failed());
        self::assertSame(0, $result->exitCode());
        self::assertStringContainsString('ProcessTest.hack', $result->output());
        self::assertSame('', $result->errorOutput());

        $result->throw();
        $result->throwIf(true);
    }

    public async function testProcessPool(): Awaitable<void> {
        $factory = new Factory();

        $pool = $factory->pool($pool ==> {
            $pool->path(__DIR__)->command($this->ls());
            $pool->path(__DIR__)->command($this->ls());
        });

        $results = await $pool->start()->wait();

        self::assertTrue($results->offsetGet(0)->successful());
        self::assertTrue($results->offsetGet(1)->successful());

        self::assertStringContainsString(
            'ProcessTest.hack',
            $results->offsetGet(0)->output(),
        );
        self::assertStringContainsString(
            'ProcessTest.hack',
            $results->offsetGet(1)->output(),
        );

        self::assertTrue($results->successful());
    }

    public async function testProcessPoolFailed(): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(dict[
            'cat *' => $factory->result('', '', 1),
        ]);

        $pool = $factory->pool($pool ==> {
            $pool->path(__DIR__)->command($this->ls());
            $pool->path(__DIR__)->command('cat test');
        });

        $results = await $pool->start()->wait();

        self::assertTrue($results->offsetGet(0)->successful());
        self::assertTrue($results->offsetGet(1)->failed());

        self::assertTrue($results->failed());
    }

    public async function testInvokedProcessPoolCount(): Awaitable<void> {
        $factory = new Factory();

        $pool = $factory->pool($pool ==> {
            $pool->path(__DIR__)->command($this->ls());
            $pool->path(__DIR__)->command($this->ls());
        })
            ->start();

        self::assertCount(2, $pool);
        await $pool->wait();
    }

    public async function testProcessPoolCanReceiveOutputForEachProcessViaStartMethod(
    ): Awaitable<void> {
        $factory = new Factory();

        $output =
            new \HH\Lib\Ref<dict<arraykey, dict<string, vec<string>>>>(dict[]);

        $pool = $factory->pool($pool ==> {
            $pool->path(__DIR__)->command($this->ls());
            $pool->path(__DIR__)->command($this->ls());
        })
            ->start(($type, $buffer, $key) ==> {
                $streams = $output->value[$key] ?? dict[];
                $buffers = $streams[$type] ?? vec[];
                $buffers[] = $buffer;
                $streams[$type] = $buffers;
                $output->value[$key] = $streams;
            });

        $poolResults = await $pool->wait();

        self::assertNotSame(vec[], $output->value[0]['out'] ?? vec[]);
        self::assertNotSame(vec[], $output->value[1]['out'] ?? vec[]);
        self::assertInstanceOf(
            ProcessResult::class,
            $poolResults->offsetGet(0),
        );
        self::assertInstanceOf(
            ProcessResult::class,
            $poolResults->offsetGet(1),
        );
        self::assertStringContainsString(
            'ProcessTest.hack',
            $poolResults->offsetGet(0)->output(),
        );
        self::assertStringContainsString(
            'ProcessTest.hack',
            $poolResults->offsetGet(1)->output(),
        );
    }

    public async function testInvokedProcessPoolCanBeIterated(
    ): Awaitable<void> {
        $factory = new Factory();

        $pool = $factory->pool($pool ==> {
            $pool->as('first')->path(__DIR__)->command($this->ls());
            $pool->as('second')->path(__DIR__)->command($this->ls());
        })
            ->start();

        $keys = vec[];

        foreach ($pool->getIterator() as $key => $_process) {
            $keys[] = $key;
        }

        await $pool->wait();

        self::assertSame(vec['first', 'second'], $keys);
    }

    public async function testProcessPoolResultsCanBeIterated(
    ): Awaitable<void> {
        $factory = new Factory();

        $results = await $factory->pool($pool ==> {
            $pool->as('first')->path(__DIR__)->command($this->ls());
            $pool->as('second')->path(__DIR__)->command($this->ls());
        })
            ->wait();

        $iterated = dict[];

        foreach ($results->getIterator() as $key => $result) {
            $iterated[$key] = $result->successful();
        }

        self::assertSame(dict['first' => true, 'second' => true], $iterated);
    }

    public async function testProcessPoolResultsCanBeEvaluatedByName(
    ): Awaitable<void> {
        $factory = new Factory();

        $pool = await $factory->pool($pool ==> {
            $pool->as('first')->path(__DIR__)->command($this->ls());
            $pool->as('second')->path(__DIR__)->command($this->ls());
        })
            ->wait();

        self::assertTrue($pool->offsetGet('first')->successful());
        self::assertTrue($pool->offsetGet('second')->successful());

        self::assertStringContainsString(
            'ProcessTest.hack',
            $pool->offsetGet('first')->output(),
        );
        self::assertStringContainsString(
            'ProcessTest.hack',
            $pool->offsetGet('second')->output(),
        );
    }

    public async function testOutputCanBeRetrievedViaStartCallback(
    ): Awaitable<void> {
        $factory = new Factory();

        $output = new \HH\Lib\Ref(vec[]);

        $process = $factory->path(__DIR__)
            ->start(
                $this->ls(),
                ($_type, $buffer) ==> {
                    $output->value[] = $buffer;
                },
            );

        await $process->wait();

        self::assertStringContainsString(
            'ProcessTest.hack',
            Str\join($output->value, ''),
        );
    }

    public async function testOutputCanBeRetrievedViaWaitCallback(
    ): Awaitable<void> {
        $factory = new Factory();

        $output = new \HH\Lib\Ref(vec[]);

        $process = $factory->path(__DIR__)->start($this->ls());

        await $process->wait(($_type, $buffer) ==> {
            $output->value[] = $buffer;
        });

        self::assertStringContainsString(
            'ProcessTest.hack',
            Str\join($output->value, ''),
        );
    }

    public async function testBasicProcessFake(): Awaitable<void> {
        $factory = new Factory();
        $factory->fake();

        $result = await $factory->run('ls -la');

        self::assertSame('', $result->output());
        self::assertSame('', $result->errorOutput());
        self::assertSame(0, $result->exitCode());
        self::assertTrue($result->successful());
    }

    public async function testBasicProcessFakeWithMultiLineCommand(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->preventStrayProcesses();

        $expectedOutput = 'The output';
        $factory->fake(dict[
            '*' => $expectedOutput,
        ]);

        $result = await $factory->run(
            "git clone --depth 1 \\\n".
            "      --single-branch \\\n".
            "      --branch main \\\n".
            '      git://some-url .',
        );

        self::assertSame(0, $result->exitCode());
        self::assertSame("$expectedOutput\n", $result->output());
    }

    public async function testProcessFakeWithMultiLineCommand(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->preventStrayProcesses();

        $expectedOutput = 'yes thank you';
        $factory->fake(dict[
            '*--branch main*' => 'not this one',
            '*--branch develop*' => $expectedOutput,
        ]);

        $result = await $factory->run(
            "git clone --depth 1 \\\n".
            "      --single-branch \\\n".
            "      --branch develop \\\n".
            '      git://some-url .',
        );

        self::assertSame(0, $result->exitCode());
        self::assertSame("$expectedOutput\n", $result->output());
    }

    public async function testProcessFakeExitCodes(): Awaitable<void> {
        $factory = new Factory();
        $factory->fake($_ ==> $factory->result('test output', '', 1));

        $result = await $factory->run('ls -la');
        self::assertFalse($result->successful());
    }

    public async function testProcessFakeExitCodeShorthand(): Awaitable<void> {
        $factory = new Factory();
        $factory->fake(dict['ls -la' => 1]);

        $result = await $factory->run('ls -la');
        self::assertSame(1, $result->exitCode());
        self::assertFalse($result->successful());
    }

    public async function testProcessFakeExitCodeShorthandWhenStartingProcesses(
    ): Awaitable<void> {
        $factory = new Factory();
        $factory->fake(dict['ls -la' => 1]);

        $result = await $factory->start('ls -la')->wait();
        self::assertSame(1, $result->exitCode());
        self::assertFalse($result->successful());
    }

    public async function testBasicProcessFakeWithCustomOutput(
    ): Awaitable<void> {
        $factory = new Factory();
        $factory->fake($_ ==> $factory->result('test output'));

        $result = await $factory->run('ls -la');
        self::assertSame("test output\n", $result->output());

        // Array of output...
        $factory = new Factory();
        $factory->fake($_ ==> $factory->result(vec['line 1', 'line 2']));

        $result = await $factory->run('ls -la');
        self::assertSame("line 1\nline 2\n", $result->output());

        // Array of output with empty line...
        $factory = new Factory();
        $factory->fake($_ ==> $factory->result(vec['line 1', '', 'line 2']));

        $result = await $factory->run('ls -la');
        self::assertSame("line 1\n\nline 2\n", $result->output());

        // Plain string...
        $factory = new Factory();
        $factory->fake($_ ==> 'test output');

        $result = await $factory->run('ls -la');
        self::assertSame("test output\n", $result->output());

        // Plain array...
        $factory = new Factory();
        $factory->fake($_ ==> vec['line 1', 'line 2']);

        $result = await $factory->run('ls -la');
        self::assertSame("line 1\nline 2\n", $result->output());

        // Plain array with empty line...
        $factory = new Factory();
        $factory->fake($_ ==> vec['line 1', '', 'line 2']);

        $result = await $factory->run('ls -la');
        self::assertSame("line 1\n\nline 2\n", $result->output());

        // Process description...
        $factory = new Factory();
        $factory->fake(
            $_ ==> $factory->describe()->output('line 1')->output('line 2'),
        );

        $result = await $factory->run('ls -la');
        self::assertSame("line 1\nline 2\n", $result->output());

        // Process description with empty line...
        $factory = new Factory();
        $factory->fake(
            $_ ==> $factory->describe()
                ->output('line 1')
                ->output('')
                ->output('line 2'),
        );

        $result = await $factory->run('ls -la');
        self::assertSame("line 1\n\nline 2\n", $result->output());
    }

    public async function testProcessFakeWithErrorOutput(): Awaitable<void> {
        $factory = new Factory();
        $factory->fake(
            $_ ==> $factory->result('standard output', 'error output'),
        );

        $result = await $factory->run('ls -la');
        self::assertSame("standard output\n", $result->output());
        self::assertSame("error output\n", $result->errorOutput());

        // Array of error output...
        $factory = new Factory();
        $factory->fake(
            $_ ==> $factory->result('standard output', vec['line 1', 'line 2']),
        );

        $result = await $factory->run('ls -la');
        self::assertSame("standard output\n", $result->output());
        self::assertSame("line 1\nline 2\n", $result->errorOutput());

        // Using process description...
        $factory = new Factory();
        $factory->fake(
            $_ ==> $factory->describe()
                ->output('standard output')
                ->errorOutput('error output'),
        );

        $result = await $factory->run('ls -la');
        self::assertSame("standard output\n", $result->output());
        self::assertSame("error output\n", $result->errorOutput());
    }

    public async function testCustomizedFakesPerCommand(): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(dict[
            'ls *' => 'ls command',
            'cat *' => 'cat command',
        ]);

        $result = await $factory->run('ls -la');
        self::assertSame("ls command\n", $result->output());

        $result = await $factory->run('cat composer.json');
        self::assertSame("cat command\n", $result->output());
    }

    public async function testProcessFakeSequences(): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(dict[
            'ls *' => $factory->sequence()
                ->push('ls command 1')
                ->push('ls command 2'),
            'cat *' => 'cat command',
        ]);

        $result = await $factory->run('ls -la');
        self::assertSame("ls command 1\n", $result->output());

        $result = await $factory->run('ls -la');
        self::assertSame("ls command 2\n", $result->output());

        $result = await $factory->run('cat composer.json');
        self::assertSame("cat command\n", $result->output());
    }

    public async function testProcessFakeSequencesCanReturnEmptyResultsWhenSequenceIsEmpty(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(dict[
            'ls *' => $factory->sequence()
                ->push('ls command 1')
                ->push('ls command 2')
                ->dontFailWhenEmpty(),
        ]);

        $result = await $factory->run('ls -la');
        self::assertSame("ls command 1\n", $result->output());

        $result = await $factory->run('ls -la');
        self::assertSame("ls command 2\n", $result->output());

        $result = await $factory->run('ls -la');
        self::assertSame('', $result->output());
    }

    public async function testProcessFakeSequencesCanThrowWhenSequenceIsEmpty(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(dict[
            'ls *' => $factory->sequence()
                ->push('ls command 1')
                ->push('ls command 2'),
        ]);

        $result = await $factory->run('ls -la');
        self::assertSame("ls command 1\n", $result->output());

        $result = await $factory->run('ls -la');
        self::assertSame("ls command 2\n", $result->output());

        await self::thrown(
            \OutOfBoundsException::class,
            () ==> $factory->run('ls -la'),
        );
    }

    public async function testStrayProcessesCanBePreventedWithStringCommand(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->preventStrayProcesses();

        $factory->fake(dict[
            'ls *' => 'ls command',
        ]);

        $error = await self::thrown(
            \RuntimeException::class,
            () ==> $factory->run('cat composer.json'),
        );
        self::assertStringContainsString(
            'Attempted process [',
            $error->getMessage(),
        );
        self::assertStringContainsString(
            'cat composer.json',
            $error->getMessage(),
        );
        self::assertStringContainsString(
            '] without a matching fake.',
            $error->getMessage(),
        );
    }

    public async function testStrayProcessesCanBePreventedWithArrayCommand(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->preventStrayProcesses();

        $factory->fake(dict[
            'ls *' => 'ls command',
        ]);

        $error = await self::thrown(
            \RuntimeException::class,
            () ==> $factory->run(vec['cat composer.json']),
        );
        self::assertStringContainsString(
            'Attempted process [',
            $error->getMessage(),
        );
        self::assertStringContainsString(
            'cat composer.json',
            $error->getMessage(),
        );
        self::assertStringContainsString(
            '] without a matching fake.',
            $error->getMessage(),
        );
    }

    public async function testStrayProcessesActuallyRunByDefault(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(dict[
            'cat *' => 'cat command',
        ]);

        $result = await $factory->path(__DIR__)->run($this->ls());
        self::assertStringContainsString('ProcessTest.hack', $result->output());
    }

    public async function testProcessFakeThrowShorthand(): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(dict[
            'cat me' => new \RuntimeException('fake exception message'),
        ]);

        $error = await self::thrown(
            \RuntimeException::class,
            () ==> $factory->run('cat me'),
        );
        self::assertSame('fake exception message', $error->getMessage());
    }

    public function testProcessFakeThrowShorthandWhenStartingProcesses(): void {
        $factory = new Factory();

        $factory->fake(dict[
            'cat me' => new \RuntimeException('fake exception message'),
        ]);

        self::assertThrows(
            \RuntimeException::class,
            () ==> $factory->start('cat me'),
            'fake exception message',
        );
    }

    public async function testFakeProcessesCanThrow(): Awaitable<void> {
        $factory = new Factory();

        $factory->fake($_ ==> $factory->result('', '', 1));

        $result = await $factory->path(__DIR__)->run($this->ls());
        self::assertThrows(
            ProcessFailedException::class,
            () ==> $result->throw(),
        );
    }

    public async function testFakeProcessesThrowIfTrue(): Awaitable<void> {
        $factory = new Factory();

        $factory->fake($_ ==> $factory->result('', '', 1));

        $result = await $factory->path(__DIR__)->run($this->ls());
        self::assertThrows(
            ProcessFailedException::class,
            () ==> $result->throwIf(true),
        );
    }

    public async function testFakeProcessesDontThrowIfFalse(): Awaitable<void> {
        $factory = new Factory();

        $factory->fake($_ ==> $factory->result('', '', 1));

        $result = await $factory->path(__DIR__)->run($this->ls());
        $result->throwIf(false);

        self::assertTrue(true);
    }

    public async function testRealProcessesCanHaveErrorOutput(
    ): Awaitable<void> {
        $factory = new Factory();
        $result = await $factory->path(__DIR__)
            ->run('echo "Hello World" >&2; exit 1;');

        self::assertFalse($result->successful());
        self::assertSame('', $result->output());
        self::assertSame("Hello World\n", $result->errorOutput());
    }

    public async function testQuietProcessesReturnEmptyOutput(
    ): Awaitable<void> {
        $factory = new Factory();
        $result = await $factory->quietly()
            ->path(__DIR__)
            ->run('echo "Hello World"; echo "Hello World" >&2; exit 1;');

        self::assertFalse($result->successful());
        self::assertSame(1, $result->exitCode());
        self::assertSame('', $result->output());
        self::assertSame('', $result->errorOutput());
        self::assertFalse($result->seeInOutput('Hello World'));
        self::assertFalse($result->seeInErrorOutput('Hello World'));
    }

    public async function testQuietProcessesCanThrow(): Awaitable<void> {
        $factory = new Factory();
        $result = await $factory->quietly()
            ->path(__DIR__)
            ->run('echo "Hello World" >&2; exit 1;');

        try {
            $result->throw();

            self::fail('A ProcessFailedException was not thrown.');
        } catch (ProcessFailedException $e) {
            self::assertSame(
                "The command \"echo \"Hello World\" >&2; exit 1;\" failed.\n\n".
                'Exit Code: 1',
                $e->getMessage(),
            );

            self::assertSame(1, $e->getCode());
            self::assertSame($result, $e->result);
        }
    }

    public async function testQuietProcessesInPoolsCanThrow(): Awaitable<void> {
        $factory = new Factory();

        $results = await $factory->concurrently($pool ==> {
            $pool->quietly()->path(__DIR__)->command('exit 1;');
        });

        self::assertTrue($results->failed());

        self::assertThrows(
            ProcessFailedException::class,
            () ==> $results->offsetGet(0)->throw(),
        );
    }

    public async function testFakeProcessesCanThrowWithoutOutput(
    ): Awaitable<void> {
        $factory = new Factory();
        $factory->fake($_ ==> $factory->result('', '', 1));
        $result = await $factory->path(__DIR__)->run('exit 1;');

        self::assertThrows(
            ProcessFailedException::class,
            () ==> $result->throw(),
            "The command \"exit 1;\" failed.\n\nExit Code: 1",
        );
    }

    public async function testRealProcessesCanThrowWithoutOutput(
    ): Awaitable<void> {
        $factory = new Factory();
        $result = await $factory->path(__DIR__)->run('exit 1;');

        self::assertThrows(
            ProcessFailedException::class,
            () ==> $result->throw(),
            "The command \"exit 1;\" failed.\n\nExit Code: 1",
        );
    }

    public async function testFakeProcessesCanThrowWithErrorOutput(
    ): Awaitable<void> {
        $factory = new Factory();
        $factory->fake($_ ==> $factory->result('', 'Hello World', 1));
        $result = await $factory->path(__DIR__)
            ->run('echo "Hello World" >&2; exit 1;');

        self::assertThrows(
            ProcessFailedException::class,
            () ==> $result->throw(),
            "The command \"echo \"Hello World\" >&2; exit 1;\" failed.\n\n".
            "Exit Code: 1\n\n".
            "Error Output:\n".
            "================\n".
            "Hello World\n",
        );
    }

    public async function testRealProcessesCanThrowWithErrorOutput(
    ): Awaitable<void> {
        $factory = new Factory();
        $result = await $factory->path(__DIR__)
            ->run('echo "Hello World" >&2; exit 1;');

        self::assertThrows(
            ProcessFailedException::class,
            () ==> $result->throw(),
            "The command \"echo \"Hello World\" >&2; exit 1;\" failed.\n\n".
            "Exit Code: 1\n\n".
            "Error Output:\n".
            "================\n".
            "Hello World\n",
        );
    }

    public async function testFakeProcessesCanThrowWithOutput(
    ): Awaitable<void> {
        $factory = new Factory();
        $factory->fake($_ ==> $factory->result('Hello World', '', 1));
        $result = await $factory->path(__DIR__)
            ->run('echo "Hello World" >&1; exit 1;');

        self::assertThrows(
            ProcessFailedException::class,
            () ==> $result->throw(),
            "The command \"echo \"Hello World\" >&1; exit 1;\" failed.\n\n".
            "Exit Code: 1\n\n".
            "Output:\n".
            "================\n".
            "Hello World\n",
        );
    }

    public async function testRealProcessesCanThrowWithOutput(
    ): Awaitable<void> {
        $factory = new Factory();
        $result = await $factory->path(__DIR__)
            ->run('echo "Hello World" >&1; exit 1;');

        self::assertThrows(
            ProcessFailedException::class,
            () ==> $result->throw(),
            "The command \"echo \"Hello World\" >&1; exit 1;\" failed.\n\n".
            "Exit Code: 1\n\n".
            "Output:\n".
            "================\n".
            "Hello World\n",
        );
    }

    public async function testRealProcessesCanTimeout(): Awaitable<void> {
        $factory = new Factory();

        $error = await self::thrown(
            ProcessTimedOutException::class,
            () ==> $factory->timeout(1)->path(__DIR__)->run('sleep 2; exit 1;'),
        );
        self::assertSame(
            'The process "sleep 2; exit 1;" exceeded the timeout of 1 seconds.',
            $error->getMessage(),
        );
    }

    public async function testATimeoutCanBeSetWithACarbonInterval(
    ): Awaitable<void> {
        $factory = new Factory();

        $error = await self::thrown(
            ProcessTimedOutException::class,
            () ==> $factory->timeout(1.0)
                ->path(__DIR__)
                ->run('sleep 2; exit 1;'),
        );
        self::assertSame(
            'The process "sleep 2; exit 1;" exceeded the timeout of 1 seconds.',
            $error->getMessage(),
        );
    }

    public async function testASubSecondTimeoutCanBeSetWithACarbonInterval(
    ): Awaitable<void> {
        $factory = new Factory();

        $e = await self::thrown(
            ProcessTimedOutException::class,
            () ==> $factory->timeout(0.5)->path(__DIR__)->run('sleep 2;'),
        );
        self::assertSame(
            0.5,
            ($e as ProcessTimedOutException)->exceededTimeout(),
        );
    }

    public async function testASubSecondIdleTimeoutCanBeSetWithACarbonInterval(
    ): Awaitable<void> {
        $factory = new Factory();

        $e = await self::thrown(
            ProcessIdleTimedOutException::class,
            () ==> $factory->idleTimeout(0.5)->path(__DIR__)->run('sleep 2;'),
        );
        self::assertSame(
            0.5,
            ($e as ProcessTimedOutException)->exceededTimeout(),
        );
    }

    public async function testGeneralTimeoutsThrowTheBaseException(
    ): Awaitable<void> {
        $factory = new Factory();

        $e = await self::thrown(
            ProcessTimedOutException::class,
            () ==> $factory->timeout(1)->path(__DIR__)->run('sleep 2;'),
        );
        self::assertFalse($e is ProcessIdleTimedOutException);
        self::assertSame(
            1.0,
            ($e as ProcessTimedOutException)->exceededTimeout(),
        );
    }

    public async function testIdleTimeoutsThrowTheIdleException(
    ): Awaitable<void> {
        $factory = new Factory();

        $e = await self::thrown(
            ProcessIdleTimedOutException::class,
            () ==> $factory->timeout(10)
                ->idleTimeout(1)
                ->path(__DIR__)
                ->run('sleep 5;'),
        );
        self::assertSame(
            1.0,
            ($e as ProcessTimedOutException)->exceededTimeout(),
        );
    }

    public async function testIdleTimeoutsAreStillCaughtByTheBaseException(
    ): Awaitable<void> {
        $factory = new Factory();

        await self::thrown(
            ProcessTimedOutException::class,
            () ==> $factory->timeout(10)
                ->idleTimeout(1)
                ->path(__DIR__)
                ->run('sleep 5;'),
        );
    }

    public async function testTimedOutProcessesStillExposeTheirResult(
    ): Awaitable<void> {
        $factory = new Factory();

        $e = await self::thrown(
            ProcessTimedOutException::class,
            () ==> $factory->timeout(1)
                ->path(__DIR__)
                ->run('echo "Hello World"; sleep 2;'),
        );
        self::assertStringContainsString(
            'Hello World',
            ($e as ProcessTimedOutException)->result->output(),
        );
    }

    public async function testRealProcessesCanThrowIfTrue(): Awaitable<void> {
        $factory = new Factory();
        $result = await $factory->path(__DIR__)
            ->run('echo "Hello World" >&2; exit 1;');

        self::assertThrows(
            ProcessFailedException::class,
            () ==> $result->throwIf(true),
        );
    }

    public async function testRealProcessesDoesntThrowIfFalse(
    ): Awaitable<void> {
        $factory = new Factory();
        $result = await $factory->path(__DIR__)
            ->run('echo "Hello World" >&2; exit 1;');

        $result->throwIf(false);

        self::assertTrue(true);
    }

    public async function testRealProcessesCanUseStandardInput(
    ): Awaitable<void> {
        $factory = new Factory();
        $result = await $factory->input('foobar')->run('cat');

        self::assertSame('foobar', $result->output());
    }

    public async function testProcessPipe(): Awaitable<void> {
        $factory = new Factory();
        $factory->fake(dict[
            'cat *' => "Hello, world\nfoo\nbar",
        ]);

        $pipe = await $factory->pipe((Pipe $pipe) ==> {
            $pipe->command('cat test');
            $pipe->command('grep -i "foo"');
        });

        self::assertSame("foo\n", $pipe->output());
    }

    public async function testProcessPipeFailed(): Awaitable<void> {
        $factory = new Factory();
        $factory->fake(dict[
            'cat *' => $factory->result('', '', 1),
        ]);

        $pipe = await $factory->pipe((Pipe $pipe) ==> {
            $pipe->command('cat test');
            $pipe->command('grep -i "foo"');
        });

        self::assertTrue($pipe->failed());
    }

    public async function testProcessSimplePipe(): Awaitable<void> {
        $factory = new Factory();
        $factory->fake(dict[
            'cat *' => "Hello, world\nfoo\nbar",
        ]);

        $pipe = await $factory->pipe(vec[
            'cat test',
            'grep -i "foo"',
        ]);

        self::assertSame("foo\n", $pipe->output());
    }

    public async function testProcessSimplePipeFailed(): Awaitable<void> {
        $factory = new Factory();
        $factory->fake(dict[
            'cat *' => $factory->result('', '', 1),
        ]);

        $pipe = await $factory->pipe(vec[
            'cat test',
            'grep -i "foo"',
        ]);

        self::assertTrue($pipe->failed());
    }

    public function testFakeInvokedProcessOutputWithLatestOutput(): void {
        $factory = new Factory();

        $factory->fake(
            $_ ==> $factory->describe()
                ->output('ONE')
                ->output('TWO')
                ->output('THREE')
                ->runsFor(3),
        );

        $process = $factory->start(
            'echo "ONE"; sleep 1; echo "TWO"; sleep 1; echo "THREE"; sleep 1;',
        );

        $latestOutput = vec[];
        $output = vec[];

        while ($process->running()) {
            $latestOutput[] = $process->latestOutput();
            $output[] = $process->output();
        }

        self::assertSame("ONE\n", $latestOutput[0]);
        self::assertSame("ONE\nTWO\n", $output[0]);

        self::assertSame("THREE\n", $latestOutput[1]);
        self::assertSame("ONE\nTWO\nTHREE\n", $output[1]);

        self::assertSame('', $latestOutput[2]);
        self::assertSame("ONE\nTWO\nTHREE\n", $output[2]);
    }

    public async function testFakeInvokedProcessWaitUntil(): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(
            $_ ==> $factory->describe()
                ->output('WAITING')
                ->output('READY')
                ->output('DONE')
                ->runsFor(3),
        );

        $process = $factory->start(
            'echo "WAITING"; sleep 1; echo "READY"; sleep 1; echo "DONE";',
        );

        $callbackInvoked = new \HH\Lib\Ref(vec[]);

        $result = await $process->waitUntil(($_type, $buffer) ==> {
            $callbackInvoked->value[] = $buffer;

            return Str\contains($buffer, 'READY');
        });

        self::assertInstanceOf(ProcessResult::class, $result);
        self::assertTrue($result->successful());
        self::assertContains("WAITING\n", $callbackInvoked->value);
        self::assertContains("READY\n", $callbackInvoked->value);
    }

    public async function testFakeInvokedProcessWaitUntilWithNoCallback(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake($_ ==> $factory->describe()->output('OUTPUT'));

        $process = $factory->start('echo "OUTPUT"');

        $result = await $process->waitUntil();

        self::assertInstanceOf(ProcessResult::class, $result);
        self::assertTrue($result->successful());
        self::assertSame("OUTPUT\n", $result->output());
    }

    public async function testFakeInvokedProcessWaitUntilWithErrorOutput(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(
            $_ ==> $factory->describe()
                ->output('STDOUT')
                ->errorOutput('ERROR1')
                ->errorOutput('TARGET_ERROR')
                ->output('MORE_STDOUT')
                ->runsFor(4),
        );

        $process = $factory->start(
            'echo "STDOUT"; echo "ERROR1" >&2; echo "TARGET_ERROR" >&2; echo "MORE_STDOUT";',
        );

        $callbackInvoked = new \HH\Lib\Ref(vec[]);

        $result = await $process->waitUntil(($type, $buffer) ==> {
            $callbackInvoked->value[] = vec[$type, $buffer];

            return Str\contains($buffer, 'TARGET_ERROR');
        });

        self::assertInstanceOf(ProcessResult::class, $result);
        self::assertTrue($result->successful());
        self::assertContains(vec['out', "STDOUT\n"], $callbackInvoked->value);
        self::assertContains(vec['err', "ERROR1\n"], $callbackInvoked->value);
        self::assertContains(
            vec['err', "TARGET_ERROR\n"],
            $callbackInvoked->value,
        );
    }

    public async function testFakeInvokedProcessWaitUntilCalledTwice(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(
            $_ ==> $factory->describe()
                ->output('FIRST')
                ->output('SECOND')
                ->output('THIRD')
                ->output('FOURTH')
                ->runsFor(4),
        );

        $process = $factory->start(
            'echo "FIRST"; echo "SECOND"; echo "THIRD"; echo "FOURTH";',
        );

        $firstCallbackInvoked = new \HH\Lib\Ref(vec[]);
        $secondCallbackInvoked = new \HH\Lib\Ref(vec[]);

        $firstResult = await $process->waitUntil(($_type, $buffer) ==> {
            $firstCallbackInvoked->value[] = $buffer;

            return Str\contains($buffer, 'SECOND');
        });

        self::assertInstanceOf(ProcessResult::class, $firstResult);
        self::assertTrue($firstResult->successful());
        self::assertContains("FIRST\n", $firstCallbackInvoked->value);
        self::assertContains("SECOND\n", $firstCallbackInvoked->value);
        self::assertCount(2, $firstCallbackInvoked->value);

        $secondResult = await $process->waitUntil(($_type, $buffer) ==> {
            $secondCallbackInvoked->value[] = $buffer;

            return Str\contains($buffer, 'FOURTH');
        });

        self::assertInstanceOf(ProcessResult::class, $secondResult);
        self::assertTrue($secondResult->successful());
        self::assertContains("THIRD\n", $secondCallbackInvoked->value);
        self::assertContains("FOURTH\n", $secondCallbackInvoked->value);
        self::assertCount(2, $secondCallbackInvoked->value);
    }

    public async function testFakeInvokedProcessWaitUntilThatNeverMatches(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(
            $_ ==> $factory->describe()
                ->output('LINE1')
                ->output('LINE2')
                ->output('LINE3')
                ->runsFor(3),
        );

        $process = $factory->start('echo "LINE1"; echo "LINE2"; echo "LINE3";');

        $callbackInvoked = new \HH\Lib\Ref(vec[]);

        $result = await $process->waitUntil(($_type, $buffer) ==> {
            $callbackInvoked->value[] = $buffer;

            return Str\contains($buffer, 'NEVER_MATCHES');
        });

        self::assertInstanceOf(ProcessResult::class, $result);
        self::assertTrue($result->successful());
        self::assertCount(3, $callbackInvoked->value);
        self::assertContains("LINE1\n", $callbackInvoked->value);
        self::assertContains("LINE2\n", $callbackInvoked->value);
        self::assertContains("LINE3\n", $callbackInvoked->value);
    }

    public async function testFakeInvokedProcessWaitUntilFollowedByWait(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(
            $_ ==> $factory->describe()
                ->output('FIRST')
                ->output('SECOND')
                ->output('THIRD')
                ->runsFor(3),
        );

        $process =
            $factory->start('echo "FIRST"; echo "SECOND"; echo "THIRD";');

        $waitUntilCallbacks = new \HH\Lib\Ref(vec[]);
        $waitCallbacks = new \HH\Lib\Ref(vec[]);

        await $process->waitUntil(($_type, $buffer) ==> {
            $waitUntilCallbacks->value[] = $buffer;

            return Str\contains($buffer, 'FIRST');
        });

        $result = await $process->wait(($_type, $buffer) ==> {
            $waitCallbacks->value[] = $buffer;
        });

        self::assertInstanceOf(ProcessResult::class, $result);
        self::assertTrue($result->successful());
        self::assertCount(1, $waitUntilCallbacks->value);
        self::assertSame("FIRST\n", $waitUntilCallbacks->value[0]);
        self::assertCount(2, $waitCallbacks->value);
        self::assertContains("SECOND\n", $waitCallbacks->value);
        self::assertContains("THIRD\n", $waitCallbacks->value);
    }

    public async function testFakeInvokedProcessWaitCalledTwice(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(
            $_ ==> $factory->describe()
                ->output('FIRST')
                ->output('SECOND')
                ->output('THIRD')
                ->runsFor(3),
        );

        $process =
            $factory->start('echo "FIRST"; echo "SECOND"; echo "THIRD";');

        $firstCallbackInvoked = new \HH\Lib\Ref(vec[]);
        $secondCallbackInvoked = new \HH\Lib\Ref(vec[]);

        $firstResult = await $process->wait(($_type, $buffer) ==> {
            $firstCallbackInvoked->value[] = $buffer;
        });

        self::assertInstanceOf(ProcessResult::class, $firstResult);
        self::assertTrue($firstResult->successful());
        self::assertCount(3, $firstCallbackInvoked->value);
        self::assertContains("FIRST\n", $firstCallbackInvoked->value);
        self::assertContains("SECOND\n", $firstCallbackInvoked->value);
        self::assertContains("THIRD\n", $firstCallbackInvoked->value);

        $secondResult = await $process->wait(($_type, $buffer) ==> {
            $secondCallbackInvoked->value[] = $buffer;
        });

        self::assertInstanceOf(ProcessResult::class, $secondResult);
        self::assertTrue($secondResult->successful());
        self::assertEmpty($secondCallbackInvoked->value);
    }

    public async function testFakeInvokedProcessWaitFollowedByWaitUntil(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(
            $_ ==> $factory->describe()
                ->output('FIRST')
                ->output('SECOND')
                ->output('THIRD')
                ->runsFor(3),
        );

        $process =
            $factory->start('echo "FIRST"; echo "SECOND"; echo "THIRD";');

        $waitCallbacks = new \HH\Lib\Ref(vec[]);
        $waitUntilCallbacks = new \HH\Lib\Ref(vec[]);

        await $process->wait(($_type, $buffer) ==> {
            $waitCallbacks->value[] = $buffer;
        });

        $result = await $process->waitUntil(($_type, $buffer) ==> {
            $waitUntilCallbacks->value[] = $buffer;

            return Str\contains($buffer, 'THIRD');
        });

        self::assertInstanceOf(ProcessResult::class, $result);
        self::assertTrue($result->successful());
        self::assertCount(3, $waitCallbacks->value);
        self::assertEmpty($waitUntilCallbacks->value);
    }

    public async function testFakeInvokedProcessCanBeStopped(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(
            $_ ==> $factory->describe()
                ->output('STARTED')
                ->exitCode(143)
                ->runsFor(10),
        );

        $process = $factory->start('sleep 100');

        self::assertTrue($process->running());
        self::assertSame(143, await $process->stop());
        self::assertFalse($process->running());
    }

    public async function testFakeInvokedProcessStopsInvokingOutputHandlerOnceStopped(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(
            $_ ==> $factory->describe()
                ->output('FIRST')
                ->output('SECOND')
                ->output('THIRD')
                ->runsFor(10),
        );

        $output = new \HH\Lib\Ref(vec[]);

        $process = $factory->start('sleep 100', ($_type, $buffer) ==> {
            $output->value[] = $buffer;
        });

        while ($process->running()) {
            await $process->stop();
        }

        self::assertSame(vec["FIRST\n"], $output->value);
    }

    public async function testFakeInvokedProcessStopsInvokingOutputHandlerWhenStoppedFromWithinIt(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(
            $_ ==> $factory->describe()
                ->output('FIRST')
                ->output('SECOND')
                ->output('THIRD')
                ->runsFor(10),
        );

        $output = new \HH\Lib\Ref(vec[]);
        $stopped = new \HH\Lib\Ref(vec[]);

        $process = $factory->start('sleep 100');

        await $process->waitUntil(($_type, $buffer) ==> {
            $output->value[] = $buffer;

            $stopped->value[] = $process->stop();

            return false;
        });
        foreach ($stopped->value as $stop)
            await $stop;

        self::assertSame(vec["FIRST\n"], $output->value);
    }

    public async function testFakeInvokedProcessPoolCanBeStopped(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake($_ ==> $factory->describe()->runsFor(10));

        $pool = $factory->pool((Pool $pool) ==> {
            $pool->command('sleep 100');
            $pool->command('sleep 100');
        })
            ->start();

        self::assertCount(2, $pool->running());

        await $pool->stop();

        self::assertCount(0, $pool->running());
    }

    public function testFakeInvokedProcessNeverTimesOut(): void {
        $factory = new Factory();

        $factory->fake($_ ==> $factory->describe()->runsFor(10));

        $process = $factory->timeout(1)->start('sleep 100');

        $process->ensureNotTimedOut();
        self::assertTrue($process->running());
    }

    public async function testBasicFakeAssertions(): Awaitable<void> {
        $factory = new Factory();

        $factory->fake();

        await $factory->run('ls -la');

        $factory->assertRan(($process, $_result) ==> {
            return $process->command === 'ls -la';
        });

        $factory->assertRanTimes(
            ($process, $_result) ==> {
                return $process->command === 'ls -la';
            },
            1,
        );

        $factory->assertNotRan(($process, $_result) ==> {
            return $process->command === 'cat foo';
        });
    }

    public async function testAssertRanWithFalsyCommandString(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake();

        await $factory->run('0');

        $factory->assertRan('0');
        $factory->assertRanTimes('0', 1);
        $factory->assertNotRan('ls -la');
    }

    public async function testAssertRanWithFalsyStartedCommandString(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake();

        await $factory->start('0')->wait();

        $factory->assertRan('0');
    }

    public async function testAssertingProcessesRanInOrder(): Awaitable<void> {
        $factory = new Factory();
        $factory->fake();

        await $factory->run('git fetch');
        await $factory->run('git reset --hard origin/main');
        await $factory->run('composer install --no-dev');

        $factory->assertRanInOrder(vec[
            'git fetch',
            'git reset --hard origin/main',
            ($process, $_result) ==> {
                $command = $process->command;
                return $command is string &&
                    Str\starts_with($command, 'composer install');
            },
        ]);
    }

    public async function testAssertingProcessesRanInOrderFailsWhenOutOfOrder(
    ): Awaitable<void> {
        $factory = new Factory();
        $factory->fake();

        await $factory->run('composer install');
        await $factory->run('git fetch');

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $factory->assertRanInOrder(
                vec['git fetch', 'composer install'],
            ),
        );
    }

    public async function testAssertingProcessesRanInOrderFailsWhenCountDiffers(
    ): Awaitable<void> {
        $factory = new Factory();
        $factory->fake();

        await $factory->run('git fetch');

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $factory->assertRanInOrder(
                vec['git fetch', 'composer install'],
            ),
        );
    }

    public async function testFakeAssertionsWithArrayCommands(
    ): Awaitable<void> {
        $factory = new Factory();
        $factory->fake();

        await $factory->run(vec['php', 'artisan', 'migrate']);

        $factory->assertRan(vec['php', 'artisan', 'migrate']);
        $factory->assertRanTimes(vec['php', 'artisan', 'migrate'], 1);
        $factory->assertNotRan(vec['php', 'artisan', 'migrate:rollback']);
        $factory->assertDidntRun(vec['php', 'artisan', 'migrate:rollback']);
        $factory->assertRanInOrder(vec[vec['php', 'artisan', 'migrate']]);
    }

    public function testAssertingThatNothingRan(): void {
        $factory = new Factory();

        $factory->fake();

        $factory->assertNothingRan();
    }

    public async function testProcessWithMultipleEnvironmentVariablesAndSequences(
    ): Awaitable<void> {
        $factory = new Factory();

        $factory->fake(dict[
            'printenv TEST_VAR OTHER_VAR' => $factory->sequence()
                ->push("test_value\nother_value")
                ->push("new_test_value\nnew_other_value"),
        ]);

        $result = await $factory->env(dict[
            'TEST_VAR' => 'test_value',
            'OTHER_VAR' => 'other_value',
        ])
            ->run('printenv TEST_VAR OTHER_VAR');

        self::assertTrue($result->successful());
        self::assertSame("test_value\nother_value\n", $result->output());

        $result = await $factory->env(dict[
            'TEST_VAR' => 'new_test_value',
            'OTHER_VAR' => 'new_other_value',
        ])
            ->run('printenv TEST_VAR OTHER_VAR');

        self::assertTrue($result->successful());
        self::assertSame(
            "new_test_value\nnew_other_value\n",
            $result->output(),
        );

        $factory->assertRanTimes(
            ($process, $_result) ==> {
                $command = $process->command;
                return $command is string &&
                    Str\contains($command, 'printenv TEST_VAR OTHER_VAR');
            },
            2,
        );
    }

    private function ls(): string {
        return 'ls';
    }

    // PHPUnit's expectException for an awaited call: the exception thrown,
    // which must be an instance of the class.
    private static async function thrown<T as \Throwable>(
        classname<T> $class,
        (function(): Awaitable<mixed>) $callback,
    ): Awaitable<\Throwable> {
        try {
            await $callback();
        } catch (\Throwable $error) {
            if (\is_a($error, $class)) return $error;
            self::fail(
                'Expected '.
                $class.
                ', got '.
                \get_class($error).
                ': '.
                $error->getMessage(),
            );
        }
        self::fail(
            'Failed asserting that exception of type '.$class.' is thrown.',
        );
    }
}

<<__EntryPoint>>
async function laravel_process_process_test(): Awaitable<void> {
    await (new ProcessTest())->run();
}
