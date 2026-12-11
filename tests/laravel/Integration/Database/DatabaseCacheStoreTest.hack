namespace Hacklar\Test\Laravel\Integration\Database;

use namespace HH\Lib\{C, Dict, Vec};
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{DatabaseStore, Repository};
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/DatabaseCacheStoreTest.php.
 *
 * Cache::store('database') becomes a Repository over a DatabaseStore on
 * an in-memory SQLite database with Laravel's cache and cache_locks
 * tables, the prefix laravel_cache_; rows are inserted and read with raw
 * SQL since the query builder takes a model class.
 *
 * Hack-forced differences:
 * - testMany reads several keys through many() (get() takes one key).
 * - testManyAsAssociativeArray: a PHP array mixing defaults and bare keys
 *   becomes a dict of defaults, with null for the bare key.
 *
 * Left out:
 * - testResolvingSQLiteConnectionDoesNotThrowExceptions: the store is
 *   given an open connection; there is no lazy connection from config.
 */
final class DatabaseCacheStoreTest extends TestCase {
    const string PREFIX = 'laravel_cache_';

    private ?Connection $db = null;

    private async function db(): Awaitable<Connection> {
        $db = $this->db;
        if ($db is nonnull) return $db;
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(
            Sql::raw('CREATE TABLE cache (')->then(Sql::identifier('key'))
                ->then(Sql::raw(
                    ' VARCHAR(255) NOT NULL PRIMARY KEY, value MEDIUMTEXT NOT NULL, expiration BIGINT NOT NULL)',
                )),
        );
        await $db->execute(
            Sql::raw('CREATE TABLE cache_locks (')->then(Sql::identifier('key'))
                ->then(Sql::raw(
                    ' VARCHAR(255) NOT NULL PRIMARY KEY, owner VARCHAR(255) NOT NULL, expiration BIGINT NOT NULL)',
                )),
        );
        $this->db = $db;
        return $db;
    }

    <<__Override>>
    protected function tearDown(): void {
        $this->db = null;
    }

    private async function getStore(): Awaitable<Repository> {
        return new Repository(
            new DatabaseStore(await $this->db(), 'cache', self::PREFIX),
        );
    }

    private async function insertToCacheTable(
        string $key,
        mixed $value,
        int $ttl = 60,
    ): Awaitable<void> {
        await self::insertRow(
            await $this->db(),
            'cache',
            'value',
            self::PREFIX.$key,
            \serialize($value),
            \time() + $ttl,
        );
    }

    private async function insertToLocksTable(
        string $key,
        string $owner,
        int $ttl = 60,
    ): Awaitable<void> {
        await self::insertRow(
            await $this->db(),
            'cache_locks',
            'owner',
            self::PREFIX.$key,
            $owner,
            \time() + $ttl,
        );
    }

    private static async function insertRow(
        Connection $db,
        string $table,
        string $column,
        string $key,
        string $value,
        int $expiration,
    ): Awaitable<void> {
        await $db->execute(
            Sql::raw('INSERT INTO ')
                ->then(Sql::identifier($table))
                ->then(Sql::raw(' ('))
                ->then(Sql::identifier('key'))
                ->then(Sql::raw(', '))
                ->then(Sql::identifier($column))
                ->then(Sql::raw(', expiration) VALUES ('))
                ->then(Sql::join(
                    vec[
                        Sql::value($key),
                        Sql::value($value),
                        Sql::value($expiration),
                    ],
                    Sql::raw(', '),
                ))
                ->then(Sql::raw(')')),
        );
    }

    // The rows of $table, key => value column.
    private async function rows(
        string $table = 'cache',
    ): Awaitable<dict<string, mixed>> {
        $rows = (
            await (await $this->db())->execute(
                Sql::raw('SELECT * FROM ')->then(Sql::identifier($table)),
            )
        )['rows'];
        return Dict\pull(
            $rows,
            $row ==> $row['value'] ?? $row['owner'] ?? null,
            $row ==> (string)($row['key'] ?? ''),
        );
    }

    private async function assertCacheHas(string $key): Awaitable<void> {
        self::assertTrue(
            C\contains_key(await $this->rows(), self::PREFIX.$key),
        );
    }

    private async function assertCacheMissing(
        string $key,
        string $table = 'cache',
    ): Awaitable<void> {
        self::assertFalse(
            C\contains_key(await $this->rows($table), self::PREFIX.$key),
        );
    }

    private async function countQueries(
        (function(): Awaitable<void>) $callback,
    ): Awaitable<int> {
        $connection = await $this->db();
        $connection->flushQueryLog();
        $connection->enableQueryLog();
        try {
            await $callback();
            return C\count($connection->getQueryLog());
        } finally {
            $connection->disableQueryLog();
        }
    }

    public async function testValueCanStoreNewCache(): Awaitable<void> {
        $store = await $this->getStore();
        await $store->put('foo', 'bar', 60);
        self::assertSame('bar', await $store->get('foo'));
    }

    public async function testPutOperationShouldNotStoreExpired(
    ): Awaitable<void> {
        $store = await $this->getStore();
        await $store->put('foo', 'bar', 0);
        await $this->assertCacheMissing('foo');
    }

    public async function testValueCanUpdateExistCache(): Awaitable<void> {
        $store = await $this->getStore();
        await $store->put('foo', 'bar', 60);
        await $store->put('foo', 'new-bar', 60);
        self::assertSame('new-bar', await $store->get('foo'));
    }

    public async function testValueCanUpdateExistCacheInTransaction(
    ): Awaitable<void> {
        $store = await $this->getStore();
        await $store->put('foo', 'bar', 60);
        $db = await $this->db();
        await $db->beginTransaction();
        await $store->put('foo', 'new-bar', 60);
        await $db->commit();
        self::assertSame('new-bar', await $store->get('foo'));
    }

    public async function testAddOperationShouldNotStoreExpired(
    ): Awaitable<void> {
        $store = await $this->getStore();
        self::assertFalse(await $store->add('foo', 'bar', 0));
        await $this->assertCacheMissing('foo');
    }

    public async function testAddOperationCanStoreNewCache(): Awaitable<void> {
        $store = await $this->getStore();
        self::assertTrue(await $store->add('foo', 'bar', 60));
        self::assertSame('bar', await $store->get('foo'));
    }

    public async function testAddOperationShouldNotUpdateExistCache(
    ): Awaitable<void> {
        $store = await $this->getStore();
        await $store->add('foo', 'bar', 60);
        self::assertFalse(await $store->add('foo', 'new-bar', 60));
        self::assertSame('bar', await $store->get('foo'));
    }

    public async function testAddOperationShouldNotUpdateExistCacheInTransaction(
    ): Awaitable<void> {
        $store = await $this->getStore();
        await $store->add('foo', 'bar', 60);
        $db = await $this->db();
        await $db->beginTransaction();
        $result = await $store->add('foo', 'new-bar', 60);
        await $db->commit();
        self::assertFalse($result);
        self::assertSame('bar', await $store->get('foo'));
    }

    public async function testAddOperationCanUpdateIfCacheExpired(
    ): Awaitable<void> {
        $store = await $this->getStore();
        await $this->insertToCacheTable('foo', 'bar', 0);
        self::assertTrue(await $store->add('foo', 'new-bar', 60));
        self::assertSame('new-bar', await $store->get('foo'));
    }

    public async function testAddOperationCanUpdateIfCacheExpiredInTransaction(
    ): Awaitable<void> {
        $store = await $this->getStore();
        await $this->insertToCacheTable('foo', 'bar', 0);
        $db = await $this->db();
        await $db->beginTransaction();
        $result = await $store->add('foo', 'new-bar', 60);
        await $db->commit();
        self::assertTrue($result);
        self::assertSame('new-bar', await $store->get('foo'));
    }

    public async function testGetOperationReturnNullIfExpired(
    ): Awaitable<void> {
        $store = await $this->getStore();
        await $this->insertToCacheTable('foo', 'bar', 0);
        self::assertNull(await $store->get('foo'));
    }

    public async function testGetOperationCanDeleteExpired(): Awaitable<void> {
        $store = await $this->getStore();
        await $this->insertToCacheTable('foo', 'bar', 0);
        await $store->get('foo');
        await $this->assertCacheMissing('foo');
    }

    public async function testForgetIfExpiredOperationCanDeleteExpired(
    ): Awaitable<void> {
        $store = await $this->getStore();
        await $this->insertToCacheTable('foo', 'bar', 0);
        await ($store->getStore() as DatabaseStore)->forgetIfExpired('foo');
        await $this->assertCacheMissing('foo');
    }

    public async function testForgetIfExpiredOperationShouldNotDeleteUnExpired(
    ): Awaitable<void> {
        $store = await $this->getStore();
        await $store->put('foo', 'bar', 60);
        await ($store->getStore() as DatabaseStore)->forgetIfExpired('foo');
        await $this->assertCacheHas('foo');
    }

    public async function testMany(): Awaitable<void> {
        await $this->insertToCacheTable('first', 'a', 60);
        await $this->insertToCacheTable('second', 'b', 60);
        $store = await $this->getStore();
        self::assertEquals(
            dict['first' => 'a', 'second' => 'b', 'third' => null],
            await $store->many(vec['first', 'second', 'third']),
        );
    }

    public async function testManyWithExpiredKeys(): Awaitable<void> {
        await $this->insertToCacheTable('first', 'a', 0);
        await $this->insertToCacheTable('second', 'b', 60);
        self::assertEquals(
            dict['first' => null, 'second' => 'b', 'third' => null],
            await (await $this->getStore())
                ->many(vec['first', 'second', 'third']),
        );
        await $this->assertCacheMissing('first');
    }

    public async function testManyAsAssociativeArray(): Awaitable<void> {
        await $this->insertToCacheTable('first', 'cached', 60);
        $result = await (await $this->getStore())->many(dict[
            'first' => 'aa',
            'second' => 'bb',
            'third' => null,
        ]);
        self::assertEquals(
            dict['first' => 'cached', 'second' => 'bb', 'third' => null],
            $result,
        );
    }

    public async function testPutMany(): Awaitable<void> {
        $store = await $this->getStore();
        $data = dict['first' => 'a', 'second' => 'b'];
        await $store->putMany($data, 60);
        self::assertEquals($data, await $store->many(vec['first', 'second']));
        $rows = await $this->rows();
        self::assertSame(\serialize('a'), $rows[self::PREFIX.'first'] ?? null);
        self::assertSame(\serialize('b'), $rows[self::PREFIX.'second'] ?? null);
    }

    public async function testPutManyForeverWritesAllValuesInOneQuery(
    ): Awaitable<void> {
        $store = await $this->getStore();
        $queries = await $this->countQueries(async () ==> {
            self::assertTrue(await $store->putMany(
                dict['first' => 'a', 'second' => 'b', 'third' => 'c'],
            ));
        });
        self::assertSame(1, $queries);
        self::assertSame(
            dict['first' => 'a', 'second' => 'b', 'third' => 'c'],
            await $store->many(vec['first', 'second', 'third']),
        );
        $expiration = await (await $this->db())->scalar(
            Sql::raw('SELECT expiration FROM cache WHERE ')
                ->then(Sql::identifier('key'))
                ->then(Sql::raw(' = '))
                ->then(Sql::value(self::PREFIX.'third')),
        );
        self::assertGreaterThan(
            \time() + 9 * 365 * 86400,
            (int)\Hacklar\Value::number($expiration),
        );
    }

    public async function testDeleteMultipleRemovesAllKeysInOneQuery(
    ): Awaitable<void> {
        $store = await $this->getStore();
        await $this->insertToCacheTable('first', 'a');
        await $this->insertToCacheTable('second', 'b');
        await $this->insertToCacheTable('third', 'c');
        await $this->insertToCacheTable(
            'illuminate:cache:flexible:created:first',
            123,
        );
        $queries = await $this->countQueries(async () ==> {
            self::assertTrue(
                await $store->deleteMultiple(vec['first', 'second', 'first']),
            );
        });
        self::assertSame(1, $queries);
        self::assertSame(
            dict['first' => null, 'second' => null, 'third' => 'c'],
            await $store->many(vec['first', 'second', 'third']),
        );
        await $this->assertCacheMissing(
            'illuminate:cache:flexible:created:first',
        );
    }

    public async function testManyValuesAreWrittenAndDeletedInChunks(
    ): Awaitable<void> {
        $store = await $this->getStore();
        $values = dict[];
        for ($i = 1; $i <= 600; $i++)
            $values['key-'.$i] = 'value-'.$i;
        self::assertSame(3, await $this->countQueries(async () ==> {
            self::assertTrue(await $store->putMany($values));
        }));
        self::assertSame(600, C\count(await $this->rows()));
        self::assertSame(3, await $this->countQueries(async () ==> {
            self::assertTrue(await $store->deleteMultiple(Vec\keys($values)));
        }));
        self::assertSame(0, C\count(await $this->rows()));
    }

    public async function testLocksCanBeFlushed(): Awaitable<void> {
        $store = await $this->getStore();
        await $store->lock('lock-1', 60)->acquire();
        await $store->lock('lock-2', 60)->acquire();
        await $store->lock('lock-3', 60)->acquire();
        self::assertTrue(await $store->flushLocks());
        self::assertTrue(await $store->lock('lock-1', 60)->acquire());
        self::assertTrue(await $store->lock('lock-2', 60)->acquire());
        self::assertTrue(await $store->lock('lock-3', 60)->acquire());
    }

    public async function testFlushLocksDoesNotAffectCacheEntries(
    ): Awaitable<void> {
        $store = await $this->getStore();
        await $store->put('foo', 'bar', 60);
        await $store->lock('lock-1', 60)->acquire();
        await $store->flushLocks();
        self::assertSame('bar', await $store->get('foo'));
        await $this->assertCacheHas('foo');
    }

    public async function testFlushLocksRemovesExpiredLocksToo(
    ): Awaitable<void> {
        $store = await $this->getStore();
        await $this->insertToLocksTable('stale-lock', 'owner', 0);
        await $store->lock('active-lock', 60)->acquire();
        await $store->flushLocks();
        self::assertTrue(await $store->lock('active-lock', 60)->acquire());
        await $this->assertCacheMissing('stale-lock', 'cache_locks');
    }

    public async function testHasSeparateLockStoreReturnsTrueWhenTablesAreDifferent(
    ): Awaitable<void> {
        $store =
            new DatabaseStore(await $this->db(), 'cache', '', 'cache_locks');
        self::assertTrue($store->hasSeparateLockStore());
    }

    public async function testHasSeparateLockStoreReturnsFalseWhenTablesAreTheSame(
    ): Awaitable<void> {
        $store = new DatabaseStore(await $this->db(), 'cache', '', 'cache');
        self::assertFalse($store->hasSeparateLockStore());
    }

    public async function testFlushLocksThrowsExceptionWhenTablesAreTheSame(
    ): Awaitable<void> {
        $store = new DatabaseStore(await $this->db(), 'cache', '', 'cache');
        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $store->flushLocks(),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_cache_store_test(
): Awaitable<void> {
    await (new DatabaseCacheStoreTest())->run();
}
