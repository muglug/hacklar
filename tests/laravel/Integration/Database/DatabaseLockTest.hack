namespace Hacklar\Test\Laravel\Integration\Database;

use namespace HH\Lib\{C, Str};
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{DatabaseLock, DatabaseStore, Repository};
use type Illuminate\Database\{Connection, QueryException, SQLiteConnection};
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/DatabaseLockTest.php.
 *
 * Cache::driver('database') becomes a Repository over a DatabaseStore on
 * an in-memory SQLite database with Laravel's cache_locks table. The
 * connection and builder doubles of the concurrency cases become that
 * connection with a beforeExecuting callback that throws the QueryException
 * the double threw, for the DELETE or INSERT the double stubbed; the
 * transaction level comes from a real open transaction. Expiry is moved
 * with a raw UPDATE, since the query builder takes a model class.
 * get() without a callback is acquire().
 * testAcquireThrowsConcurrencyExceptionInsideTransaction's level-0 case
 * acquires nothing: the UPDATE after the failed INSERT matches no row,
 * where Laravel's builder double returned 1 from update().
 */
final class DatabaseLockTest extends TestCase {
    private static async function database(
        string $name = 'sqlite',
    ): Awaitable<Connection> {
        $config = dict[
            'driver' => 'sqlite',
            'database' => ':memory:',
            'name' => $name,
        ];
        $db = new SQLiteConnection(
            await (new SQLiteConnector())->connect($config),
            ':memory:',
            '',
            $config,
        );
        await $db->execute(
            Sql::raw('CREATE TABLE cache_locks (')->then(Sql::identifier('key'))
                ->then(Sql::raw(
                    ' VARCHAR(255) NOT NULL PRIMARY KEY, owner VARCHAR(255) NOT NULL, expiration BIGINT NOT NULL)',
                )),
        );
        return $db;
    }

    private static function cache(Connection $db): Repository {
        return new Repository(new DatabaseStore($db, 'cache'));
    }

    private static async function expireLocks(Connection $db): Awaitable<void> {
        await $db->execute(
            Sql::raw('UPDATE cache_locks SET expiration = ')
                ->then(Sql::value(\time() - 86400)),
        );
    }

    // Throws the double's QueryException for statements starting with
    // $verb.
    private static function failing(
        Connection $db,
        string $verb,
        string $message,
        int $code,
    ): void {
        $db->beforeExecuting(($sql, $_) ==> {
            if (Str\starts_with($sql->text(), $verb))
                throw new QueryException(
                    'mysql',
                    $sql->text(),
                    vec[],
                    new \PDOException($message, $code),
                );
        });
    }

    // Laravel's expectException(QueryException) with
    // expectExceptionMessage, which matches a substring.
    private static async function assertQueryException(
        (function(): Awaitable<mixed>) $callback,
        string $message,
    ): Awaitable<void> {
        try {
            await $callback();
        } catch (QueryException $e) {
            self::assertStringContainsString($message, $e->getMessage());
            return;
        }
        self::fail('Failed asserting that a QueryException is thrown.');
    }

    public async function testLockCanHaveASeparateConnection(
    ): Awaitable<void> {
        $db = await self::database();
        $store = new DatabaseStore($db, 'cache');
        $store->setLockConnection(await self::database('test'));
        self::assertSame('test', $store->lock('foo')->getConnectionName());
    }

    public async function testLockCanBeAcquired(): Awaitable<void> {
        $cache = self::cache(await self::database());
        $lock = $cache->lock('foo');
        self::assertTrue(await $lock->acquire());
        $otherLock = $cache->lock('foo');
        self::assertFalse(await $otherLock->acquire());
        await $lock->release();
        $otherLock = $cache->lock('foo');
        self::assertTrue(await $otherLock->acquire());
        await $otherLock->release();
    }

    public async function testLockCanBeForceReleased(): Awaitable<void> {
        $cache = self::cache(await self::database());
        $lock = $cache->lock('foo');
        self::assertTrue(await $lock->acquire());
        $otherLock = $cache->lock('foo');
        await $otherLock->forceRelease();
        self::assertTrue(await $otherLock->acquire());
        await $otherLock->release();
    }

    public async function testExpiredLockCanBeRetrieved(): Awaitable<void> {
        $db = await self::database();
        $cache = self::cache($db);
        self::assertTrue(await $cache->lock('foo')->acquire());
        await self::expireLocks($db);
        $otherLock = $cache->lock('foo');
        self::assertTrue(await $otherLock->acquire());
        await $otherLock->release();
    }

    public async function testLockCannotBeAcquiredWhileHeldInsideTransaction(
    ): Awaitable<void> {
        $db = await self::database();
        $cache = self::cache($db);
        $lock = $cache->lock('foo');
        self::assertTrue(await $lock->acquire());
        await $db->transaction(async $_ ==> {
            self::assertFalse(await $cache->lock('foo')->acquire());
            self::assertEquals(
                1,
                await $db->scalar(Sql::raw('SELECT count(*) FROM cache_locks')),
            );
        });
        await $lock->release();
    }

    public async function testExpiredLockCanBeAcquiredInsideTransaction(
    ): Awaitable<void> {
        $db = await self::database();
        $cache = self::cache($db);
        self::assertTrue(await $cache->lock('foo')->acquire());
        await self::expireLocks($db);
        await $db->transaction(async $_ ==> {
            $otherLock = $cache->lock('foo');
            self::assertTrue(await $otherLock->acquire());
            await $otherLock->release();
        });
    }

    public async function testIsLocked(): Awaitable<void> {
        $lock = self::cache(await self::database())->lock('foo');
        self::assertFalse(await $lock->isLocked());
        await $lock->acquire();
        self::assertTrue(await $lock->isLocked());
        await $lock->release();
        self::assertFalse(await $lock->isLocked());
    }

    public async function testExpiredLockIsNotLocked(): Awaitable<void> {
        $db = await self::database();
        $lock = self::cache($db)->lock('foo');
        self::assertFalse(await $lock->isLocked());
        await $lock->acquire();
        self::assertTrue(await $lock->isLocked());
        await self::expireLocks($db);
        self::assertFalse(await $lock->isLocked());
    }

    public async function testOtherOwnerDoesNotOwnLockAfterRestore(
    ): Awaitable<void> {
        $cache = self::cache(await self::database());
        $firstLock = $cache->lock('foo');
        self::assertTrue(await $firstLock->isOwnedBy(null));
        self::assertTrue(await $firstLock->acquire());
        self::assertTrue(await $firstLock->isOwnedBy($firstLock->owner()));
        $secondLock = $cache->restoreLock('foo', 'other_owner');
        self::assertTrue(await $secondLock->isOwnedBy($firstLock->owner()));
        self::assertFalse(await $secondLock->isOwnedByCurrentProcess());
    }

    public async function testLockCanBeRefreshed(): Awaitable<void> {
        $cache = self::cache(await self::database());
        $lock = $cache->lock('foo', 10);
        self::assertTrue(await $lock->acquire());
        self::assertTrue(await $lock->refresh(20));
        self::assertFalse(await $cache->lock('foo', 10)->acquire());
        await $lock->release();
    }

    public async function testLockCannotBeRefreshedByAnotherOwner(
    ): Awaitable<void> {
        $cache = self::cache(await self::database());
        $firstLock = $cache->lock('foo', 10);
        self::assertTrue(await $firstLock->acquire());
        $secondLock = $cache->restoreLock('foo', 'other_owner');
        self::assertFalse(await $secondLock->refresh(20));
        self::assertTrue(await $firstLock->refresh(20));
        await $firstLock->release();
    }

    public async function testExpiredLockCannotBeRefreshedByPreviousOwner(
    ): Awaitable<void> {
        $db = await self::database();
        $lock = self::cache($db)->lock('foo', 10);
        self::assertTrue(await $lock->acquire());
        await self::expireLocks($db);
        self::assertFalse(await $lock->refresh(20));
    }

    public async function testIgnoresConcurrencyException(): Awaitable<void> {
        foreach (
            vec[
                tuple('Deadlock found when trying to get lock', 1213, true),
                tuple('Table does not exist', 1146, false),
            ] as list($message, $code, $hasConcurrencyError)
        ) {
            $db = await self::database();
            self::failing($db, 'DELETE', $message, $code);
            $lock = new DatabaseLock(
                $db,
                'cache_locks',
                'foo',
                0,
                null,
                tuple(1, 1),
            );
            if ($hasConcurrencyError) {
                self::assertTrue(await $lock->acquire());
            } else {
                await self::assertThrowsAsync(
                    QueryException::class,
                    () ==> $lock->acquire(),
                );
            }
        }
    }

    public async function testAcquireThrowsConcurrencyExceptionInsideTransaction(
    ): Awaitable<void> {
        foreach (
            vec[tuple(1, true), tuple(0, false)] as list($level, $throws)
        ) {
            $db = await self::database();
            self::failing(
                $db,
                'INSERT',
                'Deadlock found when trying to get lock',
                1213,
            );
            $lock = new DatabaseLock($db, 'cache_locks', 'foo', 10, null, null);
            if ($level > 0) await $db->beginTransaction();
            if ($throws) {
                await self::assertQueryException(
                    () ==> $lock->acquire(),
                    'Deadlock found when trying to get lock',
                );
            } else {
                // The INSERT failed and the UPDATE matched no row; Laravel's
                // double returned 1 from update().
                self::assertFalse(await $lock->acquire());
            }
            if ($level > 0) await $db->rollBack();
        }
    }

    public async function testReleaseIgnoresConcurrencyException(
    ): Awaitable<void> {
        foreach (
            vec[
                tuple('Serialization failure: 1213 Deadlock', 40001, true),
                tuple('Table does not exist', 1146, false),
            ] as list($message, $code, $hasConcurrencyError)
        ) {
            $db = await self::database();
            self::failing($db, 'DELETE', $message, $code);
            $lock =
                new DatabaseLock($db, 'cache_locks', 'foo', 10, 'owner-123');
            if ($hasConcurrencyError) {
                self::assertTrue(await $lock->release());
            } else {
                await self::assertQueryException(
                    () ==> $lock->release(),
                    $message,
                );
            }
        }
    }

    public async function testPruneThrowsConcurrencyExceptionInsideTransaction(
    ): Awaitable<void> {
        $db = await self::database();
        self::failing(
            $db,
            'DELETE',
            'Deadlock found when trying to get lock',
            1213,
        );
        $lock = new DatabaseLock($db, 'cache_locks', 'foo', 10);
        await $db->beginTransaction();
        await self::assertQueryException(
            () ==> $lock->pruneExpiredLocks(),
            'Deadlock found when trying to get lock',
        );
        await $db->rollBack();
    }

    public async function testReleaseThrowsConcurrencyExceptionInsideTransaction(
    ): Awaitable<void> {
        $db = await self::database();
        self::failing(
            $db,
            'DELETE',
            'Serialization failure: 1213 Deadlock',
            40001,
        );
        $lock = new DatabaseLock($db, 'cache_locks', 'foo', 10, 'owner-123');
        await $db->beginTransaction();
        await self::assertQueryException(
            () ==> $lock->release(),
            'Serialization failure: 1213 Deadlock',
        );
        await $db->rollBack();
    }
}

<<__EntryPoint>>
async function laravel_integration_database_lock_test(): Awaitable<void> {
    await (new DatabaseLockTest())->run();
}
