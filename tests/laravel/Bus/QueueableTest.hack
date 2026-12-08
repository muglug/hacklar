namespace Hacklar\Test\Laravel\Bus;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;

final class QueueableTestFakeJob {
    use \Illuminate\Bus\Queueable;
}

enum QueueableTestConnectionEnum: string as string {
    SQS = 'sqs';
    REDIS = 'redis';
}

enum QueueableTestQueueEnum: string as string {
    HIGH = 'high';
    DEFAULT = 'default';
}

/**
 * Port of laravel/framework tests/Bus/QueueableTest.php.
 *
 * The backed enums are Hack enums declared `as string`, so they pass where
 * the connection and queue names are expected.
 */
final class QueueableTest extends TestCase {
    public function connectionDataProvider(): dict<string, (?string, ?string)> {
        return dict[
            'uses string' => tuple('redis', 'redis'),
            'uses BackedEnum #1' =>
                tuple(QueueableTestConnectionEnum::SQS, 'sqs'),
            'uses BackedEnum #2' =>
                tuple(QueueableTestConnectionEnum::REDIS, 'redis'),
            'uses null' => tuple(null, null),
        ];
    }

    <<DataProvider('connectionDataProvider')>>
    public function testOnConnection(
        ?string $connection,
        ?string $expected,
    ): void {
        $job = new QueueableTestFakeJob();
        $job->onConnection($connection);

        self::assertSame($job->connection, $expected);
    }

    <<DataProvider('connectionDataProvider')>>
    public function testAllOnConnection(
        ?string $connection,
        ?string $expected,
    ): void {
        $job = new QueueableTestFakeJob();
        $job->allOnConnection($connection);

        self::assertSame($job->connection, $expected);
        self::assertSame($job->chainConnection, $expected);
    }

    public function queuesDataProvider(): dict<string, (?string, ?string)> {
        return dict[
            'uses string' => tuple('high', 'high'),
            'uses BackedEnum #1' =>
                tuple(QueueableTestQueueEnum::DEFAULT, 'default'),
            'uses BackedEnum #2' => tuple(QueueableTestQueueEnum::HIGH, 'high'),
            'uses null' => tuple(null, null),
        ];
    }

    <<DataProvider('queuesDataProvider')>>
    public function testOnQueue(?string $queue, ?string $expected): void {
        $job = new QueueableTestFakeJob();
        $job->onQueue($queue);

        self::assertSame($job->queue, $expected);
    }

    <<DataProvider('queuesDataProvider')>>
    public function testAllOnQueue(?string $queue, ?string $expected): void {
        $job = new QueueableTestFakeJob();
        $job->allOnQueue($queue);

        self::assertSame($job->queue, $expected);
        self::assertSame($job->chainQueue, $expected);
    }
}

<<__EntryPoint>>
async function laravel_bus_queueable_test(): Awaitable<void> {
    await (new QueueableTest())->run();
}
