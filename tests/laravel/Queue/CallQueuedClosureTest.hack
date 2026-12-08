namespace Hacklar\Test\Laravel\Queue;

use type HH\Lib\Ref;
use type Hacklar\JobQueue;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Migrations\Migrator;
use type Illuminate\Queue\CallQueuedClosure;

/**
 * Hack-only cases for Illuminate\Queue\CallQueuedClosure, which upstream
 * covers only through dispatch(Closure) in the integration suite: the
 * closure is registered on a JobQueue under its job name (see the class),
 * dispatched, and run by the worker with its queue job set; a closure
 * that fails its job runs the failure callbacks.
 */
final class CallQueuedClosureTest extends TestCase {
    private static async function queue(): Awaitable<JobQueue> {
        $db = await \App\connect(null, ':memory:');
        await Migrator::run($db, \App\migrations($db->dialect()));
        return new JobQueue($db);
    }

    public async function testClosureRunsOnTheQueue(): Awaitable<void> {
        $jobs = await self::queue();
        $ran = new Ref(vec[]);
        $closure = CallQueuedClosure::create(
            'record',
            async $job ==> {
                $ran->value[] =
                    $job->displayName().'#'.(string)$job->attempts();
            },
        )->name('recorder');
        $closure->register($jobs);

        self::assertSame('queue.closure.record', $closure->jobName());
        await $closure->dispatch($jobs);
        self::assertTrue(await $jobs->workOne());
        self::assertSame(vec['recorder - Closure (record)#1'], $ran->value);
    }

    public async function testFailureCallbacksRunWhenTheJobFails(
    ): Awaitable<void> {
        $jobs = await self::queue();
        $failures = new Ref(vec[]);
        $closure = CallQueuedClosure::create(
            'failing',
            async $job ==> {
                $job->fail('Closure failed.');
            },
        )->onFailure(async $e ==> {
            $failures->value[] = $e->getMessage();
        });
        $closure->register($jobs);

        await $closure->dispatch($jobs);
        // The worker reports the final failure after the callbacks run.
        await self::assertThrowsAsync(
            \Illuminate\Queue\ManuallyFailedException::class,
            () ==> $jobs->workOne(),
        );
        self::assertSame(vec['Closure failed.'], $failures->value);
    }
}

<<__EntryPoint>>
async function laravel_queue_call_queued_closure_test(): Awaitable<void> {
    await (new CallQueuedClosureTest())->run();
}
