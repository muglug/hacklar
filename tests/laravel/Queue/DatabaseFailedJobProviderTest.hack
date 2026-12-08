namespace Hacklar\Test\Laravel\Queue;

use namespace HH\Lib\Vec;
use type Hacklar\{Clock, Sql};
use type Illuminate\Database\{Connection, ConnectionResolver};
use type Illuminate\Queue\Failed\DatabaseFailedJobProvider;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/DatabaseFailedJobProviderTest.php.
 *
 * Each test runs the provider against a failed_jobs table in an in-memory
 * SQLite database, reached through a ConnectionResolver as Laravel's
 * DatabaseManager. Carbon::setTestNow becomes a frozen Hacklar\Clock and
 * failed_at is a UTC "Y-m-d H:i:s" string. Records are Hacklar\FailedJob
 * objects rather than stdClass rows, and ids are strings, as every
 * FailedJobProviderInterface implementation returns them. Provider
 * methods are async.
 *
 * Left out:
 * - testNonIntegerFailedJobIdsAreCastToStrings: it mocks the query builder
 *   to return a Stringable id; ids are always strings here.
 */
final class DatabaseFailedJobProviderTest extends TestCase {
    public async function testCanGetAllFailedJobIds(): Awaitable<void> {
        list($provider, $db, $_clock) = await self::provider();

        self::assertEmpty(await $provider->ids());

        for ($i = 0; $i < 4; $i++)
            await self::createFailedJobsRecord($db);

        self::assertCount(4, await $provider->ids());
        self::assertSame(vec['4', '3', '2', '1'], await $provider->ids());
    }

    public async function testCanGetAllFailedJobs(): Awaitable<void> {
        list($provider, $db, $_clock) = await self::provider();

        self::assertEmpty(await $provider->all());

        for ($i = 0; $i < 4; $i++)
            await self::createFailedJobsRecord($db);

        self::assertCount(4, await $provider->all());
        self::assertSame('3', (await $provider->all())[1]->id);
        self::assertSame('default', (await $provider->all())[1]->queue);
    }

    public async function testCanRetrieveFailedJobsById(): Awaitable<void> {
        list($provider, $db, $_clock) = await self::provider();

        await self::createFailedJobsRecord($db);
        await self::createFailedJobsRecord($db);

        self::assertNotNull(await $provider->find('1'));
        self::assertNotNull(await $provider->find('2'));
        self::assertNull(await $provider->find('3'));
    }

    public async function testCanRemoveFailedJobsById(): Awaitable<void> {
        list($provider, $db, $_clock) = await self::provider();

        await self::createFailedJobsRecord($db);

        self::assertFalse(await $provider->forget('2'));
        self::assertSame(1, await self::count($db));
        self::assertTrue(await $provider->forget('1'));
        self::assertSame(0, await self::count($db));
    }

    public async function testCanPruneFailedJobs(): Awaitable<void> {
        list($provider, $db, $_clock) =
            await self::provider(self::at('2024-04-28 00:00:00'));

        await self::createFailedJobsRecord(
            $db,
            shape('failed_at' => '2024-04-24 00:00:00'),
        );
        await self::createFailedJobsRecord(
            $db,
            shape('failed_at' => '2024-04-26 00:00:00'),
        );

        await $provider->prune(self::date('2024-04-23 00:00:00'));
        self::assertSame(2, await self::count($db));

        await $provider->prune(self::date('2024-04-25 00:00:00'));
        self::assertSame(1, await self::count($db));

        await $provider->prune(self::date('2024-04-30 00:00:00'));
        self::assertSame(0, await self::count($db));
    }

    public async function testCanPruneFailedJobsWithRelativeHoursAndMinutes(
    ): Awaitable<void> {
        list($provider, $db, $_clock) =
            await self::provider(self::at('2025-08-24 12:00:00'));

        await self::createFailedJobsRecord(
            $db,
            shape('failed_at' => '2025-08-24 11:45:00'),
        );
        await self::createFailedJobsRecord(
            $db,
            shape('failed_at' => '2025-08-24 13:00:00'),
        );

        await $provider->prune(self::date('2025-08-24 11:45:00'));
        self::assertSame(2, await self::count($db));

        await $provider->prune(self::date('2025-08-24 14:00:00'));
        self::assertSame(0, await self::count($db));
    }

    public async function testCanFlushFailedJobs(): Awaitable<void> {
        $now = self::at('2024-04-28 12:00:00');
        list($provider, $db, $_clock) = await self::provider($now);
        $tenDaysAgo = self::format($now - 10 * 86400);

        await self::createFailedJobsRecord(
            $db,
            shape('failed_at' => $tenDaysAgo),
        );
        await $provider->flush();
        self::assertSame(0, await self::count($db));

        await self::createFailedJobsRecord(
            $db,
            shape('failed_at' => $tenDaysAgo),
        );
        await $provider->flush(15 * 24);
        self::assertSame(1, await self::count($db));

        await self::createFailedJobsRecord(
            $db,
            shape('failed_at' => $tenDaysAgo),
        );
        await $provider->flush(10 * 24);
        self::assertSame(0, await self::count($db));
    }

    public async function testCanFlushFailedJobsForASingleQueue(
    ): Awaitable<void> {
        list($provider, $db, $_clock) = await self::provider();

        await self::createFailedJobsRecord($db, shape('queue' => 'emails'));
        await self::createFailedJobsRecord($db, shape('queue' => 'emails'));
        await self::createFailedJobsRecord($db, shape('queue' => 'default'));

        await $provider->flush(null, 'emails');

        self::assertSame(1, await self::count($db));
        self::assertSame(vec['default'], await self::queues($db));
    }

    public async function testCanFlushFailedJobsForASingleQueueByHours(
    ): Awaitable<void> {
        $now = self::at('2024-04-28 12:00:00');
        list($provider, $db, $_clock) = await self::provider($now);

        await self::createFailedJobsRecord(
            $db,
            shape(
                'queue' => 'emails',
                'failed_at' => self::format($now - 10 * 86400),
            ),
        );
        await self::createFailedJobsRecord(
            $db,
            shape(
                'queue' => 'emails',
                'failed_at' => self::format($now - 86400),
            ),
        );
        await self::createFailedJobsRecord(
            $db,
            shape(
                'queue' => 'default',
                'failed_at' => self::format($now - 10 * 86400),
            ),
        );

        await $provider->flush(5 * 24, 'emails');

        self::assertSame(2, await self::count($db));
        self::assertSame(1, await self::count($db, 'emails'));
        self::assertSame(1, await self::count($db, 'default'));
    }

    public async function testCanProperlyLogFailedJob(): Awaitable<void> {
        list($provider, $db, $_clock) = await self::provider();
        $uuid = (\bin2hex(\random_bytes(16)) as string);
        $exception = new \Exception(
            (string)\mb_convert_encoding(
                "\xC3\x90\xC3\x91\xC3\x990E\xE2\x98World\xEF\xBF\xBD7B\xC2\xB9!\xC3\xBE\xC3\xBF",
                'ISO-8859-1',
                'UTF-8',
            ),
        );

        await $provider->log(
            'database',
            'default',
            (\json_encode(dict['uuid' => $uuid]) as string),
            $exception,
        );

        $expected =
            (string)\mb_convert_encoding($exception->__toString(), 'UTF-8');
        self::assertSame(1, await self::count($db));
        $row = (
            await $db->execute(Sql::raw('SELECT exception FROM failed_jobs'))
        )['rows'][0];
        self::assertSame($expected, $row['exception'] ?? null);
    }

    public async function testJobsCanBeCounted(): Awaitable<void> {
        list($provider, $_db, $_clock) = await self::provider();

        self::assertSame(0, await $provider->count());

        await self::log($provider, 'database', 'default');
        self::assertSame(1, await $provider->count());

        await self::log($provider, 'database', 'default');
        await self::log($provider, 'another-connection', 'another-queue');
        self::assertSame(3, await $provider->count());
    }

    public async function testJobsCanBeCountedByConnection(): Awaitable<void> {
        list($provider, $_db, $_clock) = await self::provider();

        await self::log($provider, 'connection-1', 'default');
        await self::log($provider, 'connection-2', 'default');
        self::assertSame(1, await $provider->count('connection-1'));
        self::assertSame(1, await $provider->count('connection-2'));

        await self::log($provider, 'connection-1', 'default');
        self::assertSame(2, await $provider->count('connection-1'));
        self::assertSame(1, await $provider->count('connection-2'));
    }

    public async function testJobsCanBeCountedByQueue(): Awaitable<void> {
        list($provider, $_db, $_clock) = await self::provider();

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
        list($provider, $_db, $_clock) = await self::provider();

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

    private static async function provider(
        int $now = 1714305600,
    ): Awaitable<(DatabaseFailedJobProvider, Connection, Clock)> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
            ':memory:',
        );
        await $db->execute(Sql::raw(
            'CREATE TABLE failed_jobs (id INTEGER PRIMARY KEY AUTOINCREMENT, connection VARCHAR(255) NOT NULL, queue VARCHAR(255) NOT NULL, payload TEXT NOT NULL, exception TEXT NOT NULL, failed_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP)',
        ));
        $clock = new Clock('UTC', $now);
        return tuple(
            new DatabaseFailedJobProvider(
                new ConnectionResolver(dict['default' => $db]),
                'default',
                'failed_jobs',
                $clock,
            ),
            $db,
            $clock,
        );
    }

    private static async function createFailedJobsRecord(
        Connection $db,
        shape(?'queue' => string, ?'failed_at' => string) $overrides = shape(),
    ): Awaitable<void> {
        $values = vec[
            'database',
            $overrides['queue'] ?? 'default',
            (
                \json_encode(
                    dict['uuid' => (\bin2hex(\random_bytes(16)) as string)],
                ) as string
            ),
            (new \Exception('Whoops!'))->__toString(),
            $overrides['failed_at'] ?? self::format(1714305600 - 10 * 86400),
        ];
        await $db->execute(
            Sql::raw(
                'INSERT INTO failed_jobs (connection, queue, payload, exception, failed_at) VALUES (',
            )
                ->then(Sql::join(
                    Vec\map($values, $value ==> Sql::value($value)),
                    Sql::raw(', '),
                ))
                ->then(Sql::raw(')')),
        );
    }

    private static async function log(
        DatabaseFailedJobProvider $provider,
        string $connection,
        string $queue,
    ): Awaitable<void> {
        await $provider->log(
            $connection,
            $queue,
            (
                \json_encode(
                    dict['uuid' => (\bin2hex(\random_bytes(16)) as string)],
                ) as string
            ),
            new \RuntimeException(),
        );
    }

    private static async function count(
        Connection $db,
        ?string $queue = null,
    ): Awaitable<int> {
        $sql = Sql::raw('SELECT COUNT(*) AS total FROM failed_jobs');
        if ($queue is nonnull)
            $sql = $sql->then(Sql::raw(' WHERE '))
                ->then(Sql::compare('queue', \Hacklar\Comparison::EQ, $queue));
        $row = (await $db->execute($sql))['rows'][0] ?? dict[];
        return \Hacklar\Value::integer($row['total'] ?? 0);
    }

    private static async function queues(
        Connection $db,
    ): Awaitable<vec<mixed>> {
        return Vec\map(
            (
                await $db->execute(Sql::raw('SELECT queue FROM failed_jobs'))
            )['rows'],
            $row ==> $row['queue'] ?? null,
        );
    }

    private static function at(string $time): int {
        return self::date($time)->getTimestamp();
    }

    private static function date(string $time): \DateTimeImmutable {
        return new \DateTimeImmutable($time, new \DateTimeZone('UTC'));
    }

    private static function format(int $timestamp): string {
        return \gmdate('Y-m-d H:i:s', $timestamp) as string;
    }
}

<<__EntryPoint>>
async function laravel_queue_database_failed_job_provider_test(
): Awaitable<void> {
    await (new DatabaseFailedJobProviderTest())->run();
}
