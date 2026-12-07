namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\{Clock, Sql};
use type Illuminate\Cache\DatabaseStore;
use type Illuminate\Database\Connection;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Cache/CacheDatabaseStoreTest.php.
 *
 * Laravel's test doubles the connection and query builder and checks the
 * calls; here each test runs the store against an in-memory SQLite
 * database and checks the rows it leaves. Rows are keyed by the SHA-256 of
 * the prefixed key in `id`, with `contents` and `expires`, where Laravel
 * uses `key`, `value` and `expiration`. The mocked getTime() becomes a
 * frozen Hacklar\Clock. Store methods are async, so each call is awaited.
 *
 * Left out:
 * - testValueIsReturnedOnPostgres, testValueIsUpsertedOnPostgres and
 *   testTouchExtendsTtlOnPostgres: there is no PostgreSQL driver.
 */
final class CacheDatabaseStoreTest extends TestCase {
    public async function testNullIsReturnedWhenItemNotFound(
    ): Awaitable<void> {
        list($store, $_db) = await $this->getStore();

        self::assertNull(await $store->get('foo'));
    }

    public async function testNullIsReturnedAndItemDeletedWhenItemIsExpired(
    ): Awaitable<void> {
        list($store, $db) = await $this->getStore();
        await self::insert($db, 'prefixfoo', \serialize('bar'), 1);
        await self::insert(
            $db,
            'prefixilluminate:cache:flexible:created:foo',
            \serialize(1),
            1,
        );

        self::assertNull(await $store->get('foo'));
        self::assertSame(0, await self::count($db));
    }

    public async function testDecryptedValueIsReturnedWhenItemIsValid(
    ): Awaitable<void> {
        list($store, $db) = await $this->getStore();
        await self::insert(
            $db,
            'prefixfoo',
            \serialize('bar'),
            999999999999999,
        );

        self::assertSame('bar', await $store->get('foo'));
    }

    public async function testValueIsReturnedOnSqlite(): Awaitable<void> {
        list($store, $db) = await $this->getStore();
        await self::insert(
            $db,
            'prefixfoo',
            \base64_encode(\serialize("\0bar\0")),
            999999999999999,
        );

        self::assertSame("\0bar\0", await $store->get('foo'));
    }

    public async function testValueIsUpserted(): Awaitable<void> {
        list($store, $db) = await $this->getStore(new Clock('UTC', 1));

        $result = await $store->put('foo', 'bar', 60);
        self::assertTrue($result);
        self::assertSame(
            vec[shape('contents' => \serialize('bar'), 'expires' => 61)],
            await self::rows($db, 'prefixfoo'),
        );

        self::assertTrue(await $store->put('foo', 'baz', 60));
        self::assertSame(
            vec[shape('contents' => \serialize('baz'), 'expires' => 61)],
            await self::rows($db, 'prefixfoo'),
        );
    }

    public async function testValueIsUpsertedOnSqlite(): Awaitable<void> {
        list($store, $db) = await $this->getStore(new Clock('UTC', 1));

        $result = await $store->put('foo', "\0", 60);
        self::assertTrue($result);
        self::assertSame(
            vec[shape(
                'contents' => \base64_encode(\serialize("\0")),
                'expires' => 61,
            )],
            await self::rows($db, 'prefixfoo'),
        );
        self::assertSame("\0", await $store->get('foo'));
    }

    public async function testForeverCallsStoreItemWithReallyLongTime(
    ): Awaitable<void> {
        list($store, $db) = await $this->getStore(new Clock('UTC', 1));

        $result = await $store->forever('foo', 'bar');
        self::assertTrue($result);
        self::assertSame(
            vec[shape('contents' => \serialize('bar'), 'expires' => 315360001)],
            await self::rows($db, 'prefixfoo'),
        );
    }

    public async function testItemsMayBeRemovedFromCache(): Awaitable<void> {
        list($store, $db) = await $this->getStore();
        await self::insert(
            $db,
            'prefixfoo',
            \serialize('bar'),
            999999999999999,
        );
        await self::insert(
            $db,
            'prefixilluminate:cache:flexible:created:foo',
            \serialize(1),
            999999999999999,
        );
        await self::insert(
            $db,
            'prefixbar',
            \serialize('baz'),
            999999999999999,
        );

        await $store->forget('foo');

        self::assertSame(1, await self::count($db));
        self::assertSame('baz', await $store->get('bar'));
    }

    public async function testItemsMayBeFlushedFromCache(): Awaitable<void> {
        list($store, $db) = await $this->getStore();
        await self::insert(
            $db,
            'prefixfoo',
            \serialize('bar'),
            999999999999999,
        );
        await self::insert(
            $db,
            'prefixbar',
            \serialize('baz'),
            999999999999999,
        );

        $result = await $store->flush();
        self::assertTrue($result);
        self::assertSame(0, await self::count($db));
    }

    public async function testLocksMayBeFlushedFromCache(): Awaitable<void> {
        list($store, $db) = await $this->getStore();
        $locks = await self::database();
        $store->setLockConnection($locks);
        self::assertTrue(await $store->lock('foo', 10)->acquire());
        self::assertTrue(await $store->lock('bar', 10)->acquire());

        $result = await $store->flushLocks();
        self::assertTrue($result);
        self::assertSame(0, await self::count($locks, 'cache_locks'));
        self::assertTrue(await $store->lock('foo', 10)->acquire());
        self::assertSame(0, await self::count($db, 'cache_locks'));
    }

    public async function testIncrementReturnsCorrectValues(): Awaitable<void> {
        list($store, $_db) = await $this->getStore();

        self::assertFalse(await $store->increment('foo'));

        await $store->put('foo', 'bar', 60);
        self::assertFalse(await $store->increment('foo'));

        await $store->put('foo', 2, 60);
        self::assertEquals(3, await $store->increment('foo'));
        self::assertSame(3, await $store->get('foo'));
    }

    public async function testDecrementReturnsCorrectValues(): Awaitable<void> {
        list($store, $_db) = await $this->getStore();

        self::assertFalse(await $store->decrement('foo'));

        await $store->put('foo', 'bar', 60);
        self::assertFalse(await $store->decrement('foo'));

        await $store->put('bar', 3, 60);
        self::assertEquals(2, await $store->decrement('bar'));
        self::assertSame(2, await $store->get('bar'));
    }

    public async function testTouchExtendsTtl(): Awaitable<void> {
        $ttl = 60;
        list($store, $db) = await $this->getStore(new Clock('UTC', 1));
        await $store->put('foo', 'bar', 10);

        self::assertTrue(await $store->touch('foo', $ttl));
        self::assertSame(
            vec[shape('contents' => \serialize('bar'), 'expires' => 1 + $ttl)],
            await self::rows($db, 'prefixfoo'),
        );
        self::assertFalse(await $store->touch('missing', $ttl));
    }

    private async function getStore(
        ?Clock $clock = null,
    ): Awaitable<(DatabaseStore, Connection)> {
        $db = await self::database();
        return tuple(
            new DatabaseStore(
                $db,
                'cache',
                'prefix',
                'cache_locks',
                null,
                86400,
                $clock,
            ),
            $db,
        );
    }

    // An in-memory SQLite database with the cache and lock tables.
    private static async function database(): Awaitable<Connection> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
            ':memory:',
        );
        await $db->execute(Sql::raw(
            'CREATE TABLE cache (id CHAR(64) PRIMARY KEY, contents TEXT NOT NULL, expires BIGINT NOT NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE cache_locks (id CHAR(64) PRIMARY KEY, owner CHAR(48), expires BIGINT NOT NULL)',
        ));
        return $db;
    }

    private static async function insert(
        Connection $db,
        string $key,
        string $contents,
        int $expires,
    ): Awaitable<void> {
        await $db->execute(
            Sql::raw('INSERT INTO cache (id, contents, expires) VALUES (')
                ->then(Sql::value(\hash('sha256', $key) as string))
                ->then(Sql::raw(', '))
                ->then(Sql::value($contents))
                ->then(Sql::raw(', '))
                ->then(Sql::value($expires))
                ->then(Sql::raw(')')),
        );
    }

    private static async function rows(
        Connection $db,
        string $key,
    ): Awaitable<vec<shape('contents' => string, 'expires' => int)>> {
        $rows = (
            await $db->execute(
                Sql::raw('SELECT contents, expires FROM cache WHERE id = ')
                    ->then(Sql::value(\hash('sha256', $key) as string)),
            )
        )['rows'];
        $result = vec[];
        foreach ($rows as $row) {
            $result[] = shape(
                'contents' => (string)($row['contents'] ?? ''),
                'expires' => \Hacklar\Value::integer($row['expires'] ?? 0),
            );
        }
        return $result;
    }

    private static async function count(
        Connection $db,
        string $table = 'cache',
    ): Awaitable<int> {
        $row = (
            await $db->execute(
                Sql::raw('SELECT COUNT(*) AS total FROM ')
                    ->then(Sql::identifier($table)),
            )
        )['rows'][0] ??
            dict[];
        return \Hacklar\Value::integer($row['total'] ?? 0);
    }
}

<<__EntryPoint>>
async function laravel_cache_cache_database_store_test(): Awaitable<void> {
    await (new CacheDatabaseStoreTest())->run();
}
