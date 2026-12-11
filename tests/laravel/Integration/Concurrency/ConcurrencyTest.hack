namespace Hacklar\Test\Laravel\Integration\Concurrency;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Concurrency\{ConcurrencyManager, SyncDriver};
use type Illuminate\Container\Container;
use type Illuminate\Support\Defer\DeferredCallbackCollection;

/**
 * Port of laravel/framework tests/Integration/Concurrency/ConcurrencyTest.php.
 *
 * Tasks are async closures in a dict, and the manager is built on a bare
 * container instead of the Concurrency facade under Testbench. Only the
 * sync driver exists, so the default instance is "sync".
 * Left out: testWorkCanBeDistributed (cached route files),
 * testRunHandlerProcessErrorCode, testProcessDriverRunMayUseCustomTimeout,
 * the testRunHandlerProcessError* cases
 * (testRunHandlerProcessErrorWithDefaultExceptionWithoutParam,
 * testRunHandlerProcessErrorWithCustomExceptionWithoutParam,
 * testRunHandlerProcessErrorWithCustomExceptionWithParam,
 * testRunHandlerProcessErrorWithFalseyParam),
 * testContextIsPropagatedToConcurrentProcesses and
 * testContextIsPropagatedToDeferredConcurrentProcesses — the process driver is not
 * ported because Hack closures cannot be serialized; the process half of
 * testOutputIsMappedToArrayInput is replaced by a check that the process
 * driver throws. testDriverCanBeResolvedUsingBackedEnum resolves by
 * string: driver() takes a string.
 */
final class ConcurrencyTest extends TestCase {
    public async function testOutputIsMappedToArrayInput(): Awaitable<void> {
        $input = dict[
            'first' => async () ==> 1 + 1,
            'second' => async () ==> 2 + 2,
        ];

        $manager = new ConcurrencyManager(new Container());

        self::assertThrows(
            \RuntimeException::class,
            () ==> $manager->driver('process'),
        );

        $syncOutput = await $manager->driver('sync')->run($input);
        self::assertArrayHasKey('first', $syncOutput);
        self::assertArrayHasKey('second', $syncOutput);
        self::assertSame(2, $syncOutput['first'] ?? null);
        self::assertSame(4, $syncOutput['second'] ?? null);
    }

    // The sync driver only; the tasks sleep asynchronously, so the shortest
    // finishes first while the results keep the input order.
    public async function testRunPreservesCallbackOrder(): Awaitable<void> {
        $manager = new ConcurrencyManager(new Container());
        $output = await $manager->driver('sync')
            ->run(dict[
                0 => async () ==> {
                    await \HH\Asio\usleep(200000);
                    return 'first';
                },
                1 => async () ==> {
                    await \HH\Asio\usleep(100000);
                    return 'second';
                },
                2 => async () ==> {
                    await \HH\Asio\usleep(20000);
                    return 'third';
                },
            ]);
        self::assertSame(vec['first', 'second', 'third'], vec($output));
    }

    public function testDriverCanBeResolvedUsingBackedEnum(): void {
        $manager = new ConcurrencyManager(new Container());

        self::assertInstanceOf(SyncDriver::class, $manager->driver('sync'));
        self::assertInstanceOf(SyncDriver::class, $manager->driver());
    }

    public async function testDeferredTasksRunAfterTheResponse(
    ): Awaitable<void> {
        $ran = new \HH\Lib\Ref(vec[]);
        $deferred = new DeferredCallbackCollection();

        (new SyncDriver())->defer(
            dict[
                0 => async () ==> {
                    $ran->value[] = 'first';
                },
            ],
            $deferred,
        );

        self::assertSame(1, $deferred->count());
        self::assertSame(vec[], $ran->value);
        await $deferred->invoke();
        self::assertSame(vec['first'], $ran->value);
        self::assertSame(0, $deferred->count());
    }
}

<<__EntryPoint>>
async function laravel_integration_concurrency_test(): Awaitable<void> {
    await (new ConcurrencyTest())->run();
}
