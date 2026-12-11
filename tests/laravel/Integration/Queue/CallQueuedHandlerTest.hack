namespace Hacklar\Test\Laravel\Integration\Queue;

use type Hacklar\{JobQueue, QueuedCommand};
use type HackCompat\Queue\{Middleware, QueueableMiddleware, QueuedMiddleware};
use type Illuminate\Bus\Dispatcher;
use type Illuminate\Container\Container;
use type Illuminate\Queue\InvalidPayloadException;
use type Illuminate\Queue\Jobs\Job;
use type Illuminate\Queue\Middleware\{Skip, WithoutOverlapping};
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of the dispatch and middleware cases of laravel/framework
 * tests/Integration/Queue/CallQueuedHandlerTest.php.
 *
 * Laravel serializes a job object and runs it through CallQueuedHandler
 * with a FakeJob. A Hack job is a registered job name and its payload, so
 * each case registers the job on a database JobQueue over an in-memory
 * SQLite database, dispatches a Hacklar\QueuedCommand through the bus and
 * works the queue. The job's middleware() method is the middleware given
 * when the job is registered; through() takes middleware objects that
 * implement HackCompat\Queue\QueueableMiddleware, which travel in the
 * queued payload and are rebuilt by the decoder registered with
 * HackCompat\Queue\QueuedMiddleware.
 *
 * Added: the order of registered and through() middleware, a built-in
 * middleware given to through(), the refusal to queue a middleware without
 * a decoder, and the deduplicator's result travelling in the envelope.
 *
 * Left out: the missing-model, delete-when-missing-models and batch cases
 * (JobQueue's own tests cover them).
 *
 * Left out by name:
 * - Missing-model, delete-when-missing-models and batch cases (JobQueue's
 *   own tests cover them):
 *   testJobIsMarkedAsFailedIfModelNotFoundExceptionIsThrown,
 *   testJobIsDeletedIfHasDeleteProperty,
 *   testJobIsDeletedIfHasDeleteAttribute,
 *   testBatchJobIsRecordedWhenDeletedDueToMissingModel,
 *   testBatchJobIsRecordedAsFailedWhenModelIsMissing.
 */
final class CallQueuedHandlerTest extends TestCase {
    public static vec<string> $log = vec[];

    <<__Override>>
    protected function setUp(): void {
        self::$log = vec[];
        QueuedMiddleware::register(
            CallQueuedHandlerTestMiddleware::class,
            $settings ==> new CallQueuedHandlerTestMiddleware(
                QueuedMiddleware::string($settings, 'label'),
            ),
        );
    }

    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
    }

    public async function testJobCanBeDispatched(): Awaitable<void> {
        list($queue, $bus) = await self::bus();
        await $bus->dispatch(self::job());
        await self::work($queue);

        self::assertSame(vec['handled'], self::$log);
    }

    public async function testJobCanBeDispatchedThroughMiddleware(
    ): Awaitable<void> {
        list($queue, $bus) = await self::bus(vec[
            new CallQueuedHandlerTestMiddleware('registered'),
        ]);
        await $bus->dispatch(self::job());
        await self::work($queue);

        self::assertSame(vec['registered', 'handled'], self::$log);
    }

    public async function testJobCanBeDispatchedThroughMiddlewareOnDispatch(
    ): Awaitable<void> {
        list($queue, $bus) = await self::bus(vec[
            new CallQueuedHandlerTestMiddleware('registered'),
        ]);
        await $bus->dispatch(
            self::job()->through(vec[
                new CallQueuedHandlerTestMiddleware('dispatch'),
            ]),
        );
        await self::work($queue);

        self::assertSame(vec['registered', 'dispatch', 'handled'], self::$log);
    }

    public function testThroughAcceptsOneMiddleware(): void {
        $command = self::job()
            ->through(new CallQueuedHandlerTestMiddleware('single'));
        self::assertCount(1, $command->middleware);
    }

    public async function testThroughMiddlewareCanSkipTheJob(
    ): Awaitable<void> {
        list($queue, $bus) = await self::bus();
        await $bus->dispatch(self::job()->through(vec[Skip::when(true)]));
        await self::work($queue);

        self::assertSame(vec[], self::$log);
    }

    public function testThroughMiddlewareSurvivesTheEnvelope(): void {
        $command = self::job()->through(vec[
            (new WithoutOverlapping('key', 5, 30))->withPrefix('p:')->shared(),
        ]);
        self::assertTrue($command->needsEnvelope());

        $restored = QueuedCommand::unserialize($command->serialize());
        $middleware = $restored->middleware[0] as WithoutOverlapping;
        self::assertSame('key', $middleware->key);
        self::assertSame(5, $middleware->releaseAfter);
        self::assertSame(30, $middleware->expiresAfter);
        self::assertSame('p:', $middleware->prefix);
        self::assertTrue($middleware->shareKey);
    }

    public function testMiddlewareWithoutDecoderCannotBeQueued(): void {
        $command =
            self::job()->through(vec[new CallQueuedHandlerTestClosure()]);
        self::assertThrows(
            InvalidPayloadException::class,
            () ==> $command->serialize(),
        );
    }

    public function testDeduplicatorResultTravelsInTheEnvelope(): void {
        $command = self::job()
            ->onQueue('jobs.fifo')
            ->withDeduplicator(
                ($payload, $queue) ==> ($queue ?? '').':'.$payload,
            );
        self::assertTrue($command->needsEnvelope());

        $restored = QueuedCommand::unserialize($command->serialize());
        self::assertSame('jobs.fifo:payload', $restored->deduplicationId());
    }

    private static async function bus(
        vec<\HackCompat\Queue\JobMiddleware> $middleware = vec[],
    ): Awaitable<(JobQueue, Dispatcher)> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations($db->dialect()),
        );
        $queue = new JobQueue($db);
        $container = new Container();
        Container::setInstance($container);
        $bus = new Dispatcher($queue->resolver(), null, $container);
        $queue->manage(
            'call-queued-handler.job',
            async ($_attempt, $_payload) ==> {
                self::$log[] = 'handled';
            },
            $_ ==> shape('tries' => 1),
            null,
            Middleware::wrap(...$middleware),
        );
        return tuple($queue, $bus);
    }

    private static async function work(JobQueue $queue): Awaitable<void> {
        while (true) {
            $worked = await $queue->workOne();
            if (!$worked) return;
        }
    }

    private static function job(): QueuedCommand {
        return new QueuedCommand(
            shape('name' => 'call-queued-handler.job', 'payload' => 'payload'),
        );
    }
}

final class CallQueuedHandlerTestMiddleware implements QueueableMiddleware {
    public function __construct(private string $label) {}

    public function toQueuePayload(): dict<string, mixed> {
        return dict['label' => $this->label];
    }

    public async function handle(
        Job $job,
        string $payload,
        \Hacklar\ManagedJobHandler $next,
    ): Awaitable<void> {
        CallQueuedHandlerTest::$log[] = $this->label;
        await $next($job, $payload);
    }
}

// A middleware holding a closure, which cannot travel in a payload.
final class CallQueuedHandlerTestClosure
    implements \HackCompat\Queue\JobMiddleware {
    public async function handle(
        Job $job,
        string $payload,
        \Hacklar\ManagedJobHandler $next,
    ): Awaitable<void> {
        await $next($job, $payload);
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_call_queued_handler_test(
): Awaitable<void> {
    await (new CallQueuedHandlerTest())->run();
}
