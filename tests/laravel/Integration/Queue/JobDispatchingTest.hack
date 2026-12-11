namespace Hacklar\Test\Laravel\Integration\Queue;

use type HH\Lib\Ref;
use type Hacklar\{AfterResponseContext, QueuedCommand};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Bus\Dispatcher;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Queue\ShouldQueue;
use type Illuminate\Support\Defer\DeferredCallbackCollection;
use type Illuminate\Support\Facades\{Bus, Facade};

/**
 * Port of laravel/framework tests/Integration/Queue/JobDispatchingTest.php.
 *
 * A Dispatchable job is sent as a bus command built from the job's state,
 * so the conditional cases fake the bus and assert on the command (Laravel
 * runs the queue worker), and Laravel's replaceValue() after dispatch,
 * which PendingDispatch forwards to the job through __call, is called on
 * the job before dispatching it. dispatchIf()/dispatchUnless() return null
 * where Laravel returns an empty Fluent. testCanDisableDispatchingAfterResponse
 * runs the bus dispatcher's after-response dispatch of a command inside an
 * after-response context, and invoking the deferred callbacks stands in for
 * $app->terminate(). A Hack case dispatches the queued Artisan command
 * (Kernel::queue()'s job), which is Dispatchable as in Laravel.
 *
 * Left out:
 * - testJobCanUseCustomMethodsAfterDispatch: PendingDispatch forwarding to
 *   the job through __call is magic.
 * - testDispatchesConditionallyWithClosure and
 *   testDoesNotDispatchConditionallyWithClosure: dispatchIf()/dispatchUnless()
 *   take a bool, as the job is built before they are called.
 * - testUniqueJobLockIsReleasedForJobDispatchedAfterResponse: reflects on
 *   the application's terminating callbacks; the unique lock around
 *   dispatch is covered by UniqueJobTest.hack.
 * - testQueueMayBeNullForJobQueueingAndJobQueuedEvent and
 *   testQueuedClosureCanBeNamed: closures are not queued (jobs use
 *   generated codecs).
 * - testQueueAttributeWithEnumNormalizesToStringInJobQueuedEvent,
 *   testQueueAttributeOnTraitIsResolved and
 *   testClassQueueAttributeTakesPrecedenceOverTrait: #[Queue] attributes
 *   read by reflection; a job names its queue on its bus command.
 */
final class JobDispatchingTest extends TestCase {
    <<__Override>>
    protected function setUp(): void {
        Container::setInstance(new Container());
    }

    <<__Override>>
    protected function tearDown(): void {
        Facade::clearResolvedInstances();
        Container::setInstance(new Container());
    }

    private static function job(): JobDispatchingTestJob {
        $job = new JobDispatchingTestJob('test');
        $job->replaceValue('new-test');
        return $job;
    }

    public async function testDispatchesConditionallyWithBoolean(
    ): Awaitable<void> {
        $bus = Bus::fake();

        self::assertNull(self::job()->dispatchIf(false));
        $bus->assertNotDispatched(JobDispatchingTestJob::NAME);

        await self::job()->dispatchIf(true)?->dispatch();
        $bus->assertDispatched(
            JobDispatchingTestJob::NAME,
            $command ==>
                ($command as QueuedCommand)->toQueueEntry()['payload'] ===
                    'new-test',
        );
    }

    public async function testDoesNotDispatchConditionallyWithBoolean(
    ): Awaitable<void> {
        $bus = Bus::fake();

        self::assertNull(self::job()->dispatchUnless(true));
        $bus->assertNotDispatched(JobDispatchingTestJob::NAME);

        await self::job()->dispatchUnless(false)?->dispatch();
        $bus->assertDispatched(
            JobDispatchingTestJob::NAME,
            $command ==>
                ($command as QueuedCommand)->toQueueEntry()['payload'] ===
                    'new-test',
        );
    }

    public async function testQueuedArtisanCommandIsDispatchable(
    ): Awaitable<void> {
        $bus = Bus::fake();
        $command = new \Illuminate\Foundation\Console\QueuedCommand(
            vec['mail:send', '--queue=high'],
        );

        self::assertNull($command->dispatchIf(false));
        await $command->dispatch()->dispatch();

        $bus->assertDispatched(
            \Illuminate\Foundation\Console\QueuedCommand::JOB,
        );
    }

    public async function testCanDisableDispatchingAfterResponse(
    ): Awaitable<void> {
        $bus = new Dispatcher();
        $ran = new Ref(false);
        $job = async () ==> {
            $ran->value = true;
        };
        $terminating = new DeferredCallbackCollection();
        await AfterResponseContext::withCallbacks(
            $terminating,
            $e ==> {
                throw $e;
            },
            async () ==> {
                await $bus->dispatchAfterResponse($job);
                self::assertFalse($ran->value);
                await $terminating->invoke();
                self::assertTrue($ran->value);

                $bus->withoutDispatchingAfterResponses();
                $ran->value = false;
                await $bus->dispatchAfterResponse($job);
                self::assertTrue($ran->value);
                await $terminating->invoke();

                $bus->withDispatchingAfterResponses();
                $ran->value = false;
                await $bus->dispatchAfterResponse($job);
                self::assertFalse($ran->value);
                await $terminating->invoke();
                self::assertTrue($ran->value);
            },
        );
    }
}

final class JobDispatchingTestJob implements ShouldQueue {
    use \Illuminate\Foundation\Bus\Dispatchable;

    const string NAME = 'job-dispatching.job';

    public function __construct(private string $value) {}

    public function replaceValue(string $value): void {
        $this->value = $value;
    }

    public function toQueuedCommand(): QueuedCommand {
        return new QueuedCommand(
            shape('name' => self::NAME, 'payload' => $this->value),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_job_dispatching_test(
): Awaitable<void> {
    await (new JobDispatchingTest())->run();
}
