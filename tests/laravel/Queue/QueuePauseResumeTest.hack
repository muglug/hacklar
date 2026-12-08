namespace Hacklar\Test\Laravel\Queue;

use type HH\Lib\Ref;
use type Hacklar\{Clock, QueuePauseState, Sql};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\{QueueManager, QueuePauseEvent};
use type Illuminate\Queue\Events\{QueuePaused, QueueResumed, QueuesPaused};
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/QueuePauseResumeTest.php.
 *
 * Laravel's manager keeps pause flags in the cache; here they are rows of
 * a Hacklar\QueuePauseState in an in-memory SQLite database, read through
 * a frozen Hacklar\Clock that stands in for Carbon::setTestNow. ParsesQueue
 * takes the queue manager, whose default connection stands in for the
 * queue.default configuration. Pause events go to the typed dispatcher
 * passed to usePauseState rather than the application's event dispatcher.
 * Manager methods are async.
 *
 * Left out:
 * - testPauseChecksDoNotBatchTheGlobalKeyWithQueueKeys: it guards Redis
 *   Cluster key slots in the cache store; pause state is SQL here.
 */
final class QueuePauseResumeTest extends TestCase {
    public async function testPauseQueueWithConnection(): Awaitable<void> {
        list($manager, $_clock, $_events) = await self::manager();

        await $manager->pause('redis', 'default');

        self::assertTrue(await $manager->isPaused('redis', 'default'));
    }

    public async function testPauseQueueWithTTL(): Awaitable<void> {
        list($manager, $clock, $_events) = await self::manager();

        await $manager->pauseFor('redis', 'default', 30);
        self::assertTrue(await $manager->isPaused('redis', 'default'));

        $clock->advance(60);
        self::assertFalse(await $manager->isPaused('redis', 'default'));
    }

    public async function testPauseQueueIndefinitely(): Awaitable<void> {
        list($manager, $clock, $_events) = await self::manager();

        await $manager->pause('redis', 'default');
        self::assertTrue(await $manager->isPaused('redis', 'default'));

        $clock->advance(365 * 86400);
        self::assertTrue(await $manager->isPaused('redis', 'default'));
    }

    public async function testResumeQueue(): Awaitable<void> {
        list($manager, $_clock, $_events) = await self::manager();

        await $manager->pause('redis', 'default');
        self::assertTrue(await $manager->isPaused('redis', 'default'));

        await $manager->resume('redis', 'default');
        self::assertFalse(await $manager->isPaused('redis', 'default'));
    }

    public async function testPausingQueueOnOneConnectionDoesNotAffectAnother(
    ): Awaitable<void> {
        list($manager, $_clock, $_events) = await self::manager();

        await $manager->pause('redis', 'default');

        self::assertTrue(await $manager->isPaused('redis', 'default'));
        self::assertFalse(await $manager->isPaused('database', 'default'));
    }

    public async function testPausingDifferentQueuesOnSameConnection(
    ): Awaitable<void> {
        list($manager, $_clock, $_events) = await self::manager();

        await $manager->pause('redis', 'emails');
        await $manager->pause('redis', 'notifications');

        self::assertTrue(await $manager->isPaused('redis', 'emails'));
        self::assertTrue(await $manager->isPaused('redis', 'notifications'));
        self::assertFalse(await $manager->isPaused('redis', 'default'));
    }

    public async function testResumingOnlyAffectsSpecificQueue(
    ): Awaitable<void> {
        list($manager, $_clock, $_events) = await self::manager();

        await $manager->pause('redis', 'emails');
        await $manager->pause('redis', 'notifications');
        await $manager->resume('redis', 'emails');

        self::assertFalse(await $manager->isPaused('redis', 'emails'));
        self::assertTrue(await $manager->isPaused('redis', 'notifications'));
    }

    public async function testPauseDispatchesQueuePausedEvent(
    ): Awaitable<void> {
        list($manager, $_clock, $events) = await self::manager();

        await $manager->pause('redis', 'default');

        $dispatchedEvent = $events->value[0] ?? null;
        self::assertInstanceOf(QueuePaused::class, $dispatchedEvent);
        $dispatchedEvent as QueuePaused;
        self::assertSame('redis', $dispatchedEvent->connection);
        self::assertSame('default', $dispatchedEvent->queue);
        self::assertNull($dispatchedEvent->ttl);
    }

    public async function testPauseForDispatchesQueuePausedEventWithTTL(
    ): Awaitable<void> {
        list($manager, $_clock, $events) = await self::manager();

        await $manager->pauseFor('redis', 'emails', 60);

        $dispatchedEvent = $events->value[0] ?? null;
        self::assertInstanceOf(QueuePaused::class, $dispatchedEvent);
        $dispatchedEvent as QueuePaused;
        self::assertSame('redis', $dispatchedEvent->connection);
        self::assertSame('emails', $dispatchedEvent->queue);
        self::assertSame(60, $dispatchedEvent->ttl);
    }

    public async function testResumeDispatchesQueueResumedEvent(
    ): Awaitable<void> {
        list($manager, $_clock, $events) = await self::manager();

        await $manager->resume('database', 'notifications');

        $dispatchedEvent = $events->value[0] ?? null;
        self::assertInstanceOf(QueueResumed::class, $dispatchedEvent);
        $dispatchedEvent as QueueResumed;
        self::assertSame('database', $dispatchedEvent->connection);
        self::assertSame('notifications', $dispatchedEvent->queue);
    }

    public async function testGetPausedQueues(): Awaitable<void> {
        list($manager, $_clock, $_events) = await self::manager();

        self::assertSame(
            vec[],
            await $manager->getPausedQueues('redis', vec['default', 'emails']),
        );

        await $manager->pause('redis', 'emails');
        await $manager->pause('redis', 'notifications');

        self::assertSame(
            vec['emails', 'notifications'],
            await $manager->getPausedQueues(
                'redis',
                vec['default', 'emails', 'notifications'],
            ),
        );
    }

    public async function testPauseAllPausesEveryQueueAndResumeAllResumesThem(
    ): Awaitable<void> {
        list($manager, $_clock, $_events) = await self::manager();

        await $manager->pauseAll();

        self::assertTrue(await $manager->isPaused('redis', 'default'));
        self::assertTrue(await $manager->isPaused('database', 'emails'));
        self::assertSame(
            vec['default', 'emails'],
            await $manager->getPausedQueues('redis', vec['default', 'emails']),
        );

        await $manager->resumeAll();

        self::assertFalse(await $manager->isPaused('redis', 'default'));
        self::assertSame(
            vec[],
            await $manager->getPausedQueues('redis', vec['default', 'emails']),
        );
    }

    public async function testPauseAllDispatchesQueuesPausedEvent(
    ): Awaitable<void> {
        list($manager, $_clock, $events) = await self::manager();

        await $manager->pauseAll();

        self::assertInstanceOf(QueuesPaused::class, $events->value[0] ?? null);
    }

    public async function testEnumsAreAccepted(): Awaitable<void> {
        list($manager, $_clock, $_events) = await self::manager();

        await $manager->pause(
            PauseQueueConnection::Redis,
            PauseQueueName::Emails,
        );
        self::assertTrue(await $manager->isPaused('redis', 'emails'));

        await $manager->resume(
            PauseQueueConnection::Redis,
            PauseQueueName::Emails,
        );
        self::assertFalse(await $manager->isPaused('redis', 'emails'));

        await $manager->pauseFor(
            PauseQueueConnection::Redis,
            PauseQueueName::Emails,
            30,
        );
        self::assertTrue(await $manager->isPaused('redis', 'emails'));
    }

    public async function testEnumsAreAcceptedWhenCheckingIfAQueueIsPaused(
    ): Awaitable<void> {
        list($manager, $_clock, $_events) = await self::manager();

        self::assertFalse(await $manager->isPaused(
            PauseQueueConnection::Redis,
            PauseQueueName::Emails,
        ));

        await $manager->pause('redis', 'emails');

        self::assertTrue(await $manager->isPaused(
            PauseQueueConnection::Redis,
            PauseQueueName::Emails,
        ));
    }

    // A manager whose pause state lives in an in-memory SQLite database
    // read through a frozen clock, with the pause events it dispatched.
    public function testParsingQueueString(): void {
        $parser = new PauseQueueParser();
        $manager = new QueueManager('redis');

        self::assertSame(
            tuple('redis', 'default'),
            $parser->parse('', $manager),
        );
        self::assertSame(
            tuple('redis', 'emails'),
            $parser->parse('emails', $manager),
        );
        self::assertSame(
            tuple('database', 'notifications'),
            $parser->parse('database:notifications', $manager),
        );
        self::assertSame(
            tuple('redis', 'foo:bar'),
            $parser->parse('redis:foo:bar', $manager),
        );
    }

    private static async function manager(
    ): Awaitable<(QueueManager, Clock, Ref<vec<QueuePauseEvent>>)> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
            ':memory:',
        );
        await $db->execute(Sql::raw(
            'CREATE TABLE lara_features (id CHAR(64) PRIMARY KEY, enabled INTEGER NOT NULL, contents TEXT)',
        ));
        $clock = new Clock('UTC', 1700000000);
        $events = new Dispatcher<QueuePauseEvent>();
        $observed = new Ref<vec<QueuePauseEvent>>(vec[]);
        $events->listen(async $event ==> {
            $observed->value[] = $event;
        });
        $manager = (new QueueManager('redis'))
            ->usePauseState(new QueuePauseState($db, $clock), $events);
        return tuple($manager, $clock, $observed);
    }
}

final class PauseQueueParser {
    use \Illuminate\Queue\Console\Concerns\ParsesQueue;

    public function parse(
        string $queue,
        QueueManager $manager,
    ): (string, string) {
        return $this->parseQueue($queue, $manager);
    }
}

enum PauseQueueConnection: string as string {
    Redis = 'redis';
}

enum PauseQueueName: string as string {
    Emails = 'emails';
}

<<__EntryPoint>>
async function laravel_queue_queue_pause_resume_test(): Awaitable<void> {
    await (new QueuePauseResumeTest())->run();
}
