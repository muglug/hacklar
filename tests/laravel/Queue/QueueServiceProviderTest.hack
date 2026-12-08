namespace Hacklar\Test\Laravel\Queue;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Config\Repository as Config;
use type Illuminate\Container\Container;
use type Illuminate\Queue\{QueueManager, QueueServiceProvider};

/**
 * Hack-only cases for Illuminate\Queue\QueueServiceProvider, which upstream
 * has no unit test for: registerConnectors() adds each configured queue
 * connection with its driver's connector (sqs included), and leaves the manager's
 * built-in connections alone.
 */
final class QueueServiceProviderTest extends TestCase {
    public function testConfiguredConnectionsAreRegistered(): void {
        $container = new Container();
        $container->instance<Config>(new Config(dict[
            'queue' => dict[
                'connections' => dict[
                    'silent' => dict['driver' => 'null'],
                    'now' => dict['driver' => 'sync'],
                    'jobs' => dict['driver' => 'database', 'queue' => 'low'],
                    'database' => dict['driver' => 'database'],
                    'aws' => dict[
                        'driver' => 'sqs',
                        'key' => 'key',
                        'secret' => 'secret',
                        'prefix' => 'https://sqs.us-east-1.amazonaws.com/1',
                        'queue' => 'emails',
                    ],
                ],
            ],
        ]));
        $manager = new QueueManager();
        (
            new QueueServiceProvider(
                new \Illuminate\Foundation\Application(__DIR__),
            )
        )
            ->registerConnectors($manager, $container);

        self::assertSame(
            \Hacklar\ImmediateQueue::DISCARD,
            $manager->immediateMode('silent'),
        );
        self::assertSame(
            \Hacklar\ImmediateQueue::SYNC,
            $manager->immediateMode('now'),
        );
        self::assertSame(tuple('jobs', 'low'), $manager->select('jobs'));
        self::assertSame(
            tuple('database', 'default'),
            $manager->select('database'),
        );
        self::assertSame(tuple('aws', 'emails'), $manager->select('aws'));
    }
}

<<__EntryPoint>>
async function laravel_queue_queue_service_provider_test(): Awaitable<void> {
    await (new QueueServiceProviderTest())->run();
}
