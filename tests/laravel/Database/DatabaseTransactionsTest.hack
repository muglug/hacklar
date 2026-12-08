namespace Hacklar\Test\Laravel\Database;

use type HH\Lib\Ref;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\{
    Connection,
    DatabaseTransactionRecord,
    DatabaseTransactionsManager,
};
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Database/DatabaseTransactionsTest.php.
 *
 * The manager double is RecordingTransactionsManager, a subclass that
 * records each begin, commit and rollback call before passing it on. Two
 * in-memory SQLite connections stand in for Capsule\Manager's 'default'
 * and 'second_connection'; the statements are written as SQL because the
 * typed query builder needs a model's field labels. The upstream test
 * that ends the transaction behind the connection's back runs ROLLBACK on
 * the driver, as Laravel runs it on the PDO.
 *
 * All cases are ported.
 */
final class DatabaseTransactionsTest extends TestCase {
    private static async function connection(
        string $name = 'default',
    ): Awaitable<Connection> {
        $connection = await SQLiteConnector::open(':memory:');
        $connection->setName($name);
        await $connection->statement(Sql::raw(
            'CREATE TABLE users (id INTEGER PRIMARY KEY AUTOINCREMENT, '.
            'name VARCHAR NULL, value VARCHAR NULL)',
        ));
        await $connection->insert(
            Sql::raw("INSERT INTO users (name, value) VALUES ('zain', '1')"),
        );
        return $connection;
    }

    private static async function update(
        Connection $connection,
    ): Awaitable<void> {
        await $connection->update(
            Sql::raw("UPDATE users SET value = '2' WHERE name = 'zain'"),
        );
    }

    public async function testTransactionIsRecordedAndCommitted(
    ): Awaitable<void> {
        $manager = new RecordingTransactionsManager();
        $connection = await self::connection();
        $connection->setTransactionManager($manager);

        await $connection->transaction(async $_ ==> {
            await self::update($connection);
        });

        self::assertSame(
            vec['begin default 1', 'commit default 1 0'],
            $manager->calls,
        );
    }

    public async function testTransactionIsRecordedAndCommittedUsingTheSeparateMethods(
    ): Awaitable<void> {
        $manager = new RecordingTransactionsManager();
        $connection = await self::connection();
        $connection->setTransactionManager($manager);

        await $connection->beginTransaction();
        await self::update($connection);
        await $connection->commit();

        self::assertSame(
            vec['begin default 1', 'commit default 1 0'],
            $manager->calls,
        );
    }

    public async function testNestedTransactionIsRecordedAndCommitted(
    ): Awaitable<void> {
        $manager = new RecordingTransactionsManager();
        $connection = await self::connection();
        $connection->setTransactionManager($manager);

        await $connection->transaction(async $_ ==> {
            await self::update($connection);
            await $connection->transaction(async $_ ==> {
                await self::update($connection);
            });
        });

        self::assertSame(
            vec[
                'begin default 1',
                'begin default 2',
                'commit default 2 1',
                'commit default 1 0',
            ],
            $manager->calls,
        );
    }

    public async function testNestedTransactionIsRecordeForDifferentConnectionsdAndCommitted(
    ): Awaitable<void> {
        $manager = new RecordingTransactionsManager();
        $default = await self::connection();
        $second = await self::connection('second_connection');
        $default->setTransactionManager($manager);
        $second->setTransactionManager($manager);

        await $default->transaction(async $_ ==> {
            await self::update($default);
            await $second->transaction(async $_ ==> {
                await self::update($second);
                await $second->transaction(async $_ ==> {
                    await self::update($second);
                });
            });
        });

        self::assertSame(
            vec[
                'begin default 1',
                'begin second_connection 1',
                'begin second_connection 2',
                'commit second_connection 2 1',
                'commit second_connection 1 0',
                'commit default 1 0',
            ],
            $manager->calls,
        );
    }

    public async function testTransactionIsRolledBack(): Awaitable<void> {
        $manager = new RecordingTransactionsManager();
        $connection = await self::connection();
        $connection->setTransactionManager($manager);

        try {
            await $connection->transaction(async $_ ==> {
                await self::update($connection);
                throw new \Exception();
            });
        } catch (\Throwable $_) {
        }

        self::assertSame(
            vec['begin default 1', 'rollback default 0'],
            $manager->calls,
        );
    }

    public async function testFailedCommitRollsBackTheTransactionsManager(
    ): Awaitable<void> {
        $manager = new DatabaseTransactionsManager();
        $connection = await self::connection();
        $connection->setTransactionManager($manager);
        $afterCommitRan = new Ref(false);
        $rolledBack = new Ref(false);

        $thrown = false;
        try {
            await $connection->transaction(async $_ ==> {
                await $connection->afterCommit(async () ==> {
                    $afterCommitRan->value = true;
                });
                $connection->afterRollBack(async () ==> {
                    $rolledBack->value = true;
                });
                // End the transaction behind the connection's back so
                // COMMIT fails.
                await $connection->getPdo()->execute(Sql::raw('ROLLBACK'));
            });
        } catch (\PDOException $_) {
            $thrown = true;
        }

        self::assertTrue($thrown, 'The failed commit should have thrown.');
        self::assertSame(0, $connection->transactionLevel());
        self::assertCount(0, $manager->getPendingTransactions());
        self::assertFalse($afterCommitRan->value);
        self::assertTrue($rolledBack->value);
    }

    public async function testTransactionIsRolledBackUsingSeparateMethods(
    ): Awaitable<void> {
        $manager = new RecordingTransactionsManager();
        $connection = await self::connection();
        $connection->setTransactionManager($manager);

        await $connection->beginTransaction();
        await self::update($connection);
        await $connection->rollBack();

        self::assertSame(
            vec['begin default 1', 'rollback default 0'],
            $manager->calls,
        );
    }

    public async function testNestedTransactionsAreRolledBack(
    ): Awaitable<void> {
        $manager = new RecordingTransactionsManager();
        $connection = await self::connection();
        $connection->setTransactionManager($manager);

        try {
            await $connection->transaction(async $_ ==> {
                await self::update($connection);
                await $connection->transaction(async $_ ==> {
                    await self::update($connection);
                    throw new \Exception();
                });
            });
        } catch (\Throwable $_) {
        }

        self::assertSame(
            vec[
                'begin default 1',
                'begin default 2',
                'rollback default 1',
                'rollback default 0',
            ],
            $manager->calls,
        );
    }
}

// The manager double: records each call, then runs it.
final class RecordingTransactionsManager extends DatabaseTransactionsManager {
    public vec<string> $calls = vec[];

    <<__Override>>
    public function begin(string $connection, int $level): void {
        $this->calls[] = 'begin '.$connection.' '.$level;
        parent::begin($connection, $level);
    }

    <<__Override>>
    public async function commit(
        string $connection,
        int $levelBeingCommitted,
        int $newTransactionLevel,
    ): Awaitable<vec<DatabaseTransactionRecord>> {
        $this->calls[] = 'commit '.
            $connection.
            ' '.
            $levelBeingCommitted.
            ' '.
            $newTransactionLevel;
        return await parent::commit(
            $connection,
            $levelBeingCommitted,
            $newTransactionLevel,
        );
    }

    <<__Override>>
    public async function rollback(
        string $connection,
        int $newTransactionLevel,
    ): Awaitable<void> {
        $this->calls[] = 'rollback '.$connection.' '.$newTransactionLevel;
        await parent::rollback($connection, $newTransactionLevel);
    }
}

<<__EntryPoint>>
async function database_transactions_test(): Awaitable<void> {
    await (new DatabaseTransactionsTest())->run();
}
