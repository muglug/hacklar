namespace Hacklar\Test\Laravel\Queue;

use type Hacklar\QueuedCommand;
use type Illuminate\Queue\QueueRoutes;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/QueueRoutesTest.php.
 *
 * Queued commands here are named entries rather than objects, so routes
 * are keyed by the entry's name, and a job's queue is the command's own
 * queue (Laravel's onQueue). A route stored as a queue name stays a string
 * and a (connection, queue) route a tuple, as Laravel keeps a string or a
 * two-element array. Backed enums are Hack enums declared `as string`.
 *
 * Left out:
 * - testGetQueue's and testGetConnection's parent-class, interface and
 *   trait matches: a route matches the entry's name only, so those cases
 *   use the job's own name.
 * - testForwardMatchesQueueAttribute: there are no queue attributes; the
 *   command's queue is what testForwardSetsConnectionByQueueName covers.
 */
final class QueueRoutesTest extends TestCase {
    public function testSet(): void {
        $defaults = new QueueRoutes();

        $defaults->set('queue-routes', 'some-queue');
        $defaults->set('base-notification', 'some-queue', 'some-connection');

        self::assertSame(
            dict[
                'queue-routes' => tuple(null, 'some-queue'),
                'base-notification' => tuple('some-connection', 'some-queue'),
            ],
            $defaults->all(),
        );

        // Ensure same class overrides
        $defaults->set(dict[
            'queue-routes' => 'queue-many',
            'some-job' => 'important',
        ]);

        self::assertSame(
            dict[
                'queue-routes' => 'queue-many',
                'base-notification' => tuple('some-connection', 'some-queue'),
                'some-job' => 'important',
            ],
            $defaults->all(),
        );
    }

    public function testGetQueue(): void {
        $defaults = new QueueRoutes();

        $defaults->set(dict[
            'finance-notification' => 'notifications',
            'some-job' => 'jobs',
            'payment' => 'payments',
        ]);

        // No queue set
        $defaults->set('payment', null, 'payment-connection');

        self::assertSame(
            'notifications',
            $defaults->getQueue(self::job('finance-notification')),
        );
        self::assertSame('jobs', $defaults->getQueue(self::job('some-job')));
        self::assertNull($defaults->getQueue(self::job('payment')));
    }

    public function testGetConnection(): void {
        $defaults = new QueueRoutes();

        $defaults->set(dict[
            'finance-notification' =>
                tuple('notification-connection', 'notifications'),
            'some-job' => tuple('job-connection', 'jobs'),
        ]);

        // No connection set
        $defaults->set('payment', 'payments');

        self::assertSame(
            'notification-connection',
            $defaults->getConnection(self::job('finance-notification')),
        );
        self::assertSame(
            'job-connection',
            $defaults->getConnection(self::job('some-job')),
        );
        self::assertNull($defaults->getConnection(self::job('payment')));
    }

    public function testStringRouteDefaultsToQueueNotConnection(): void {
        $defaults = new QueueRoutes();

        $defaults->set(dict['finance-notification' => 'notifications']);

        self::assertSame(
            'notifications',
            $defaults->getQueue(self::job('finance-notification')),
        );
        self::assertNull(
            $defaults->getConnection(self::job('finance-notification')),
        );
    }

    public function testForwardRewritesName(): void {
        $defaults = new QueueRoutes();

        $defaults->forward('reports', 'audit');

        self::assertSame('audit', $defaults->forwardedQueue('reports'));
        self::assertSame(
            'audit',
            $defaults->forwardedQueue('reports', 'cloud'),
        );
        self::assertSame('other', $defaults->forwardedQueue('other'));
    }

    public function testForwardIsScopedToConnection(): void {
        $defaults = new QueueRoutes();

        $defaults->forward('reports', 'audit', 'cloud');

        self::assertSame(
            'audit',
            $defaults->forwardedQueue('reports', 'cloud'),
        );
        self::assertSame(
            'reports',
            $defaults->forwardedQueue('reports', 'redis'),
        );
        self::assertSame('reports', $defaults->forwardedQueue('reports'));
    }

    public function testForwardWithJustConnectionKeepsName(): void {
        $defaults = new QueueRoutes();

        $defaults->forward('reports', null, 'cloud');

        self::assertSame(
            'reports',
            $defaults->forwardedQueue('reports', 'cloud'),
        );
    }

    public function testForwardSetsConnectionByQueueName(): void {
        $defaults = new QueueRoutes();

        $defaults->forward('reports', 'audit', 'cloud');

        self::assertSame(
            'cloud',
            $defaults->getConnection(self::job('some-job', 'reports')),
        );
        self::assertNull(
            $defaults->getConnection(self::job('some-job', 'other')),
        );
        self::assertNull($defaults->getConnection(self::job('some-job')));
    }

    public function testForwardAcceptsArray(): void {
        $defaults = new QueueRoutes();

        $defaults->forward(
            dict[
                'reports' => 'audit',
                'emails' => 'mail',
            ],
            null,
            'cloud',
        );

        self::assertSame(
            'audit',
            $defaults->forwardedQueue('reports', 'cloud'),
        );
        self::assertSame('mail', $defaults->forwardedQueue('emails', 'cloud'));
        self::assertSame(
            'reports',
            $defaults->forwardedQueue('reports', 'redis'),
        );
    }

    public function testForwardResolvesEnums(): void {
        $defaults = new QueueRoutes();

        $defaults->forward(
            RoutesQueueName::payments,
            'settlements',
            RoutesConnectionName::redis,
        );

        self::assertSame(
            'settlements',
            $defaults->forwardedQueue('payments', 'redis'),
        );
        self::assertSame(
            'payments',
            $defaults->forwardedQueue('payments', 'sqs'),
        );
    }

    public function testEnumsAreResolved(): void {
        $defaults = new QueueRoutes();

        $defaults->set(
            'some-job',
            RoutesQueueName::payments,
            RoutesConnectionName::redis,
        );

        self::assertSame(
            'payments',
            $defaults->getQueue(self::job('some-job')),
        );
        self::assertSame(
            'redis',
            $defaults->getConnection(self::job('some-job')),
        );

        $defaults->set(dict[
            'some-job' =>
                tuple(RoutesConnectionName::redis, RoutesQueueName::payments),
        ]);

        self::assertSame(
            'payments',
            $defaults->getQueue(self::job('some-job')),
        );
        self::assertSame(
            'redis',
            $defaults->getConnection(self::job('some-job')),
        );
    }

    private static function job(
        string $name,
        ?string $queue = null,
    ): QueuedCommand {
        return new QueuedCommand(
            shape('name' => $name, 'payload' => ''),
            null,
            $queue,
        );
    }
}

enum RoutesQueueName: string as string {
    payments = 'payments';
}

enum RoutesConnectionName: string as string {
    redis = 'redis';
}

<<__EntryPoint>>
async function laravel_queue_queue_routes_test(): Awaitable<void> {
    await (new QueueRoutesTest())->run();
}
