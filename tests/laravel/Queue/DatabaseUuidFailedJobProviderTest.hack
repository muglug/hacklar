namespace Hacklar\Test\Laravel\Queue;

use namespace HH\Lib\Vec;
use type Hacklar\{Clock, Sql};
use type Illuminate\Database\ConnectionResolver;
use type Illuminate\Queue\Failed\DatabaseUuidFailedJobProvider;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/DatabaseUuidFailedJobProviderTest.php.
 *
 * Each test runs the provider against a failed_jobs table in an in-memory
 * SQLite database, reached through a ConnectionResolver as Laravel's
 * DatabaseManager. Carbon::setTestNow becomes a frozen Hacklar\Clock.
 * Records are Hacklar\FailedJob objects rather than stdClass rows, and
 * provider methods are async.
 *
 * Laravel's test table has only a uuid column, so its ORDER BY id falls
 * back to SQLite reading "id" as a string literal and the rows come back
 * in insertion order. Here the table has the auto-increment id that
 * Laravel's failed_jobs migration creates, so ids() and all() return the
 * newest failure first, as the provider's ORDER BY id DESC intends.
 */
final class DatabaseUuidFailedJobProviderTest extends TestCase {
    public async function testGettingIdsOfAllFailedJobs(): Awaitable<void> {
        $provider = await self::getFailedJobProvider();

        await self::log($provider, 'connection-1', 'queue-1', 'uuid-1');
        await self::log($provider, 'connection-1', 'queue-1', 'uuid-2');
        await self::log($provider, 'connection-2', 'queue-2', 'uuid-3');
        await self::log($provider, 'connection-2', 'queue-2', 'uuid-4');

        self::assertSame(
            vec['uuid-4', 'uuid-3', 'uuid-2', 'uuid-1'],
            await $provider->ids(),
        );
        self::assertSame(
            vec['uuid-2', 'uuid-1'],
            await $provider->ids('queue-1'),
        );
        self::assertSame(
            vec['uuid-4', 'uuid-3'],
            await $provider->ids('queue-2'),
        );
    }

    public async function testGettingAllFailedJobs(): Awaitable<void> {
        $provider = await self::getFailedJobProvider();

        self::assertEmpty(await $provider->all());

        await self::log($provider, 'connection-1', 'queue-1', 'uuid-1');
        await self::log($provider, 'connection-1', 'queue-1', 'uuid-2');
        await self::log($provider, 'connection-2', 'queue-2', 'uuid-3');
        await self::log($provider, 'connection-2', 'queue-2', 'uuid-4');

        self::assertCount(4, await $provider->all());
        self::assertSame(
            vec['uuid-4', 'uuid-3', 'uuid-2', 'uuid-1'],
            Vec\map(await $provider->all(), $job ==> $job->id),
        );
    }

    public async function testFindingFailedJobsById(): Awaitable<void> {
        $provider = await self::getFailedJobProvider();

        await self::log($provider, 'connection-1', 'queue-1', 'uuid-1');

        self::assertNull(await $provider->find('uuid-2'));
        self::assertSame('uuid-1', (await $provider->find('uuid-1'))?->id);
        self::assertSame('queue-1', (await $provider->find('uuid-1'))?->queue);
        self::assertSame(
            'connection-1',
            (await $provider->find('uuid-1'))?->connection,
        );
    }

    public async function testRemovingJobsById(): Awaitable<void> {
        $provider = await self::getFailedJobProvider();

        await self::log($provider, 'connection-1', 'queue-1', 'uuid-1');

        self::assertNotNull(await $provider->find('uuid-1'));

        await $provider->forget('uuid-1');

        self::assertNull(await $provider->find('uuid-1'));
    }

    public async function testRemovingAllFailedJobs(): Awaitable<void> {
        $provider = await self::getFailedJobProvider();

        await self::log($provider, 'connection-1', 'queue-1', 'uuid-1');
        await self::log($provider, 'connection-2', 'queue-2', 'uuid-2');

        self::assertCount(2, await $provider->all());

        await $provider->flush();

        self::assertEmpty(await $provider->all());
    }

    public async function testPruningFailedJobs(): Awaitable<void> {
        $provider =
            await self::getFailedJobProvider(self::at('2024-04-28 00:00:00'));

        await self::log($provider, 'connection-1', 'queue-1', 'uuid-1');
        await self::log($provider, 'connection-2', 'queue-2', 'uuid-2');

        await $provider->prune(self::date('2024-04-26 00:00:00'));

        self::assertCount(2, await $provider->all());

        await $provider->prune(self::date('2024-04-30 00:00:00'));

        self::assertEmpty(await $provider->all());
    }

    public async function testPruningFailedJobsWithRelativeHoursAndMinutes(
    ): Awaitable<void> {
        $provider =
            await self::getFailedJobProvider(self::at('2025-08-24 12:30:00'));

        await self::log($provider, 'connection-1', 'queue-1', 'uuid-1');
        await self::log($provider, 'connection-2', 'queue-2', 'uuid-2');

        await $provider->prune(self::date('2025-08-24 12:30:00'));

        self::assertCount(2, await $provider->all());

        await $provider->prune(self::date('2025-08-24 13:00:00'));

        self::assertEmpty(await $provider->all());
    }

    public async function testJobsCanBeCounted(): Awaitable<void> {
        $provider = await self::getFailedJobProvider();

        self::assertSame(0, await $provider->count());

        await self::log($provider, 'connection-1', 'queue-1');
        self::assertSame(1, await $provider->count());

        await self::log($provider, 'connection-1', 'queue-1');
        await self::log($provider, 'connection-2', 'queue-2');
        self::assertSame(3, await $provider->count());
    }

    public async function testJobsCanBeCountedByConnection(): Awaitable<void> {
        $provider = await self::getFailedJobProvider();

        await self::log($provider, 'connection-1', 'default');
        await self::log($provider, 'connection-2', 'default');
        self::assertSame(1, await $provider->count('connection-1'));
        self::assertSame(1, await $provider->count('connection-2'));

        await self::log($provider, 'connection-1', 'default');
        self::assertSame(2, await $provider->count('connection-1'));
        self::assertSame(1, await $provider->count('connection-2'));
    }

    public async function testJobsCanBeCountedByQueue(): Awaitable<void> {
        $provider = await self::getFailedJobProvider();

        await self::log($provider, 'database', 'queue-1');
        await self::log($provider, 'database', 'queue-2');
        self::assertSame(1, await $provider->count(null, 'queue-1'));
        self::assertSame(1, await $provider->count(null, 'queue-2'));

        await self::log($provider, 'database', 'queue-1');
        self::assertSame(2, await $provider->count(null, 'queue-1'));
        self::assertSame(1, await $provider->count(null, 'queue-2'));
    }

    public async function testJobsCanBeCountedByQueueAndConnection(
    ): Awaitable<void> {
        $provider = await self::getFailedJobProvider();

        await self::log($provider, 'connection-1', 'queue-99');
        await self::log($provider, 'connection-1', 'queue-99');
        await self::log($provider, 'connection-2', 'queue-99');
        await self::log($provider, 'connection-1', 'queue-1');
        await self::log($provider, 'connection-2', 'queue-1');
        await self::log($provider, 'connection-2', 'queue-1');

        self::assertSame(2, await $provider->count('connection-1', 'queue-99'));
        self::assertSame(1, await $provider->count('connection-2', 'queue-99'));
        self::assertSame(1, await $provider->count('connection-1', 'queue-1'));
        self::assertSame(2, await $provider->count('connection-2', 'queue-1'));
    }

    private static async function getFailedJobProvider(
        int $now = 1714305600,
    ): Awaitable<DatabaseUuidFailedJobProvider> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
            ':memory:',
        );
        await $db->execute(Sql::raw(
            'CREATE TABLE failed_jobs (id INTEGER PRIMARY KEY AUTOINCREMENT, uuid VARCHAR(255) NOT NULL UNIQUE, connection VARCHAR(255) NOT NULL, queue VARCHAR(255) NOT NULL, payload TEXT NOT NULL, exception TEXT NOT NULL, failed_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP)',
        ));
        return new DatabaseUuidFailedJobProvider(
            new ConnectionResolver(dict['default' => $db]),
            'default',
            'failed_jobs',
            new Clock('UTC', $now),
        );
    }

    private static async function log(
        DatabaseUuidFailedJobProvider $provider,
        string $connection,
        string $queue,
        ?string $uuid = null,
    ): Awaitable<void> {
        await $provider->log(
            $connection,
            $queue,
            (
                \json_encode(dict[
                    'uuid' => $uuid ?? (\bin2hex(\random_bytes(16)) as string),
                ]) as string
            ),
            new \RuntimeException(),
        );
    }

    private static function at(string $time): int {
        return self::date($time)->getTimestamp();
    }

    private static function date(string $time): \DateTimeImmutable {
        return new \DateTimeImmutable($time, new \DateTimeZone('UTC'));
    }
}

<<__EntryPoint>>
async function laravel_queue_database_uuid_failed_job_provider_test(
): Awaitable<void> {
    await (new DatabaseUuidFailedJobProviderTest())->run();
}
