namespace Hacklar\Test\Laravel\Database;

use namespace HH\Lib\{Str, Vec};
use type HH\Lib\Ref;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\{
    Connection,
    ConnectionDispatchedEvent,
    DatabaseTransactionsManager,
    MultipleColumnsSelectedException,
    MySqlConnection,
    QueryException,
    UniqueConstraintViolationException,
};
use type Illuminate\Database\Query\Grammars\{MySqlGrammar, SQLiteGrammar};
use type Illuminate\Database\Query\Processors\{MySqlProcessor, SQLiteProcessor};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Events\{
    QueryExecuted,
    StatementPrepared,
    TransactionBeginning,
    TransactionCommitted,
    TransactionCommitting,
    TransactionRolledBack,
};
use type Illuminate\Support\Testing\Fakes\EventFake;

/**
 * Port of laravel/framework tests/Database/DatabaseConnectionTest.php.
 *
 * The tests use a real in-memory SQLite database instead of a PDO stub,
 * or FakeDriver, a \Hacklar\Driver that records each statement and fails
 * the ones a test names, where upstream mocks PDO. Statements are
 * \Hacklar\Sql fragments carrying their bindings. Queries are dispatched
 * by execution, as logQuery() takes the executed fragment. The run()
 * retry cases call statement() rather than run() through reflection.
 *
 * Left out:
 * - testSelectProperlyCallsPDO, testSelectResultsetsReturnsMultipleRowset,
 *   testInsertCallsTheStatementMethod, testUpdateCallsTheAffectingStatementMethod,
 *   testDeleteCallsTheAffectingStatementMethod, testStatementProperlyCallsPDO,
 *   testAffectingStatementProperlyCallsPDO: PDO statement handling, which
 *   the driver owns.
 * - testNestedTransactionIsRolledBackToItsSavepointOnConcurrencyError,
 *   testTransactionRetriesOnSerializationFailure: PDOException codes are
 *   ints in Hack, so a SQLSTATE code cannot be faked; the deadlock-message
 *   retry cases are ported.
 * - testPretendOnlyLogsQueries, the read, write and direct connection
 *   detail cases and the PDO release warning cases: there is no PostgreSQL
 *   direct connection or PDO to release, and pretending is covered by
 *   tests/database_connection.hack.
 *
 * The read-PDO cases pair a read Connection with setReadPdo(), as the
 * read side is a Connection of its own. The lost-connection cases assert
 * the drivers the statements reached where upstream asserts the PDO
 * mocks' calls; getRawPdo() is never null, so the commit case checks that
 * the next transaction reconnects instead. The olap() cases answer
 * SELECT VERSION() from the fake driver, where upstream mocks the PDO's
 * server version attribute.
 */
final class DatabaseConnectionTest extends TestCase {
    private static async function connection(
    ): Awaitable<(Connection, EventFake<ConnectionDispatchedEvent>)> {
        $connection = await SQLiteConnector::open(':memory:');
        $connection->setName('name');
        $events = new EventFake<ConnectionDispatchedEvent>();
        $connection->setEventDispatcher($events);
        return tuple($connection, $events);
    }

    public async function testBeganTransactionFiresEventsIfSet(
    ): Awaitable<void> {
        list($connection, $events) = await self::connection();
        await $connection->transaction(async $_ ==> {});
        $events->assertDispatched<TransactionBeginning>(
            $event ==> $event->connectionName === 'name',
        );
    }

    public async function testCommittedFiresEventsIfSet(): Awaitable<void> {
        list($connection, $events) = await self::connection();
        await $connection->transaction(async $_ ==> {});
        $events->assertDispatched<TransactionCommitted>();
    }

    public async function testCommittingFiresEventsIfSet(): Awaitable<void> {
        list($connection, $events) = await self::connection();
        await $connection->transaction(async $_ ==> {});
        $events->assertDispatched<TransactionCommitting>();
        $events->assertDispatched<TransactionCommitted>();
    }

    public async function testRollBackedFiresEventsIfSet(): Awaitable<void> {
        list($connection, $events) = await self::connection();
        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $connection->transaction(async $_ ==> {
                throw new \RuntimeException('rolled back');
            }),
        );
        $events->assertDispatched<TransactionRolledBack>();
        $events->assertNotDispatched<TransactionCommitted>();
    }

    // Added: a nested transaction is a savepoint with its own events.
    public async function testNestedTransactionsFireEvents(): Awaitable<void> {
        list($connection, $events) = await self::connection();
        await $connection->transaction(async $_ ==> {
            await $connection->transaction(async $_ ==> {});
        });
        $events->assertDispatchedTimes<TransactionBeginning>(2);
        $events->assertDispatchedTimes<TransactionCommitted>(2);
        $events->assertDispatchedTimes<TransactionCommitting>(1);
    }

    public async function testLogQueryFiresEventsIfSet(): Awaitable<void> {
        list($connection, $events) = await self::connection();
        await $connection->select(
            Sql::raw('SELECT ')->then(Sql::value('foo'))
                ->then(Sql::raw(' AS foo')),
        );
        $events->assertDispatched<QueryExecuted>(
            $event ==> $event->connectionName === 'name' &&
                $event->bindings === vec['foo'] &&
                $event->time is float &&
                $event->toRawSql() === "SELECT 'foo' AS foo",
        );
        $events->assertDispatched<StatementPrepared>();
    }

    private static function fake(
        ?(function(string): ?\Exception) $fail = null,
    ): (Connection, FakeDriver) {
        $driver = new FakeDriver($fail);
        $connection = new Connection($driver, '', '', dict['name' => 'conn']);
        return tuple($connection, $driver);
    }

    public async function testSettingDefaultCallsGetDefaultGrammar(
    ): Awaitable<void> {
        list($connection, $_) = await self::connection();
        $connection->setQueryGrammar(new MySqlGrammar());
        $connection->useDefaultQueryGrammar();
        self::assertInstanceOf(
            SQLiteGrammar::class,
            $connection->getQueryGrammar(),
        );
    }

    public async function testSettingDefaultCallsGetDefaultPostProcessor(
    ): Awaitable<void> {
        list($connection, $_) = await self::connection();
        $connection->setPostProcessor(new MySqlProcessor());
        $connection->useDefaultPostProcessor();
        self::assertInstanceOf(
            SQLiteProcessor::class,
            $connection->getPostProcessor(),
        );
    }

    public async function testSelectOneCallsSelectAndReturnsSingleResult(
    ): Awaitable<void> {
        list($connection, $_) = await self::connection();
        $row = await $connection->selectOne(
            Sql::raw('SELECT ')->then(Sql::value('foo'))
                ->then(Sql::raw(' AS foo')),
        );
        self::assertSame(dict['foo' => 'foo'], $row);
    }

    public async function testScalarCallsSelectOneAndReturnsSingleResult(
    ): Awaitable<void> {
        list($connection, $_) = await self::connection();
        self::assertEquals(
            5,
            await $connection->scalar(Sql::raw('SELECT 5 AS total')),
        );
    }

    public async function testScalarThrowsExceptionIfMultipleColumnsAreSelected(
    ): Awaitable<void> {
        list($connection, $_) = await self::connection();
        await self::assertThrowsAsync(
            MultipleColumnsSelectedException::class,
            () ==> $connection->scalar(Sql::raw("SELECT 'a' AS a, 'b' AS b")),
        );
    }

    public async function testScalarReturnsNullIfUnderlyingSelectReturnsNoRows(
    ): Awaitable<void> {
        list($connection, $_) = await self::connection();
        self::assertNull(
            await $connection->scalar(Sql::raw('SELECT 1 AS foo WHERE 0 = 1')),
        );
    }

    public async function testTransactionLevelNotIncrementedOnTransactionException(
    ): Awaitable<void> {
        list($connection, $_) = self::fake(
            $sql ==> Str\starts_with($sql, 'BEGIN') ? new \Exception() : null,
        );
        await self::assertThrowsAsync(
            \Exception::class,
            () ==> $connection->beginTransaction(),
        );
        self::assertSame(0, $connection->transactionLevel());
    }

    public async function testBeginTransactionMethodNeverRetriesIfWithinTransaction(
    ): Awaitable<void> {
        list($connection, $_) = self::fake(
            $sql ==> Str\starts_with($sql, 'SAVEPOINT')
                ? new \PDOException('server has gone away')
                : null,
        );
        $reconnects = new Ref(0);
        $connection->setReconnector(async $_ ==> {
            $reconnects->value++;
        });
        await $connection->beginTransaction();
        self::assertSame(1, $connection->transactionLevel());
        await self::assertThrowsAsync(
            \Exception::class,
            () ==> $connection->beginTransaction(),
        );
        self::assertSame(1, $connection->transactionLevel());
        self::assertSame(0, $reconnects->value);
    }

    public async function testBeginTransactionMethodRetriesOnFailure(
    ): Awaitable<void> {
        $begins = new Ref(0);
        list($connection, $driver) = self::fake($sql ==> {
            if ($sql !== 'BEGIN') return null;
            $begins->value++;
            return $begins->value === 1
                ? new \PDOException('server has gone away')
                : null;
        });
        $reconnects = new Ref(0);
        $connection->setReconnector(async $_ ==> {
            $reconnects->value++;
        });
        await $connection->beginTransaction();
        self::assertSame(1, $connection->transactionLevel());
        self::assertSame(1, $reconnects->value);
        self::assertSame(vec['BEGIN', 'BEGIN'], $driver->statements);
    }

    public async function testBeginTransactionMethodReconnectsMissingConnection(
    ): Awaitable<void> {
        list($connection, $_) = self::fake();
        $fresh = new FakeDriver();
        $connection->setReconnector(async $connection ==> {
            $connection->setPdo($fresh);
        });
        await $connection->disconnect();
        await $connection->beginTransaction();
        self::assertSame(1, $connection->transactionLevel());
        self::assertSame(vec['BEGIN'], $fresh->statements);
    }

    public async function testConnectionIsReestablishedAfterTheConnectionIsLostDuringRollBack(
    ): Awaitable<void> {
        list($connection, $driver) = self::fake(
            $sql ==> $sql === 'ROLLBACK'
                ? new \PDOException('server has gone away')
                : null,
        );
        $fresh = new FakeDriver();
        $connection->setReconnector(async $connection ==> {
            $connection->setPdo($fresh);
        });
        await $connection->beginTransaction();
        try {
            await $connection->rollBack();
            self::fail('A PDOException was not thrown.');
        } catch (\PDOException $_) {
            self::assertSame(0, $connection->transactionLevel());
        }
        await $connection->beginTransaction();
        self::assertSame(1, $connection->transactionLevel());
        self::assertSame($fresh, $connection->getPdo());
        self::assertSame(vec['BEGIN', 'ROLLBACK'], $driver->statements);
        self::assertSame(vec['BEGIN'], $fresh->statements);
    }

    public async function testLostConnectionDuringCommitDiscardsPdoSoTheNextTransactionReconnects(
    ): Awaitable<void> {
        list($connection, $dead) = self::fake(
            $sql ==> $sql === 'COMMIT'
                ? new \PDOException(
                    'SQLSTATE[08006] [7] no connection to the server',
                )
                : null,
        );
        $fresh = new FakeDriver();
        $connection->setReconnector(async $connection ==> {
            $connection->setPdo($fresh);
        });
        try {
            await $connection->transaction(async $_ ==> 'first');
            self::fail('The lost connection exception was not rethrown.');
        } catch (\PDOException $e) {
            self::assertSame(
                'SQLSTATE[08006] [7] no connection to the server',
                $e->getMessage(),
            );
        }
        self::assertSame(0, $connection->transactionLevel());
        self::assertSame(vec['BEGIN', 'COMMIT'], $dead->statements);

        self::assertSame(
            'second',
            await $connection->transaction(async $_ ==> 'second'),
        );
        self::assertSame(vec['BEGIN', 'COMMIT'], $fresh->statements);
    }

    public async function testOlapRunsCallbackUsingOlapWorkloadOnVitess(
    ): Awaitable<void> {
        $connection =
            new MySqlConnection(new FakeDriver(null, '8.0.34-PlanetScale'));
        $queries = await $connection->pretend(async $connection ==> {
            await ($connection as MySqlConnection)->olap(
                async $connection ==> {
                    await $connection->select(Sql::raw('foo bar'));
                },
            );
        });
        self::assertSame(
            vec["set workload = 'olap'", 'foo bar', "set workload = 'oltp'"],
            Vec\map($queries, $query ==> $query['query']),
        );
    }

    public async function testOlapSetsWorkloadOnReadAndWriteConnections(
    ): Awaitable<void> {
        $write = new FakeDriver(null, '8.0.34-PlanetScale');
        $read = new FakeDriver();
        $connection = (new MySqlConnection($write))
            ->setReadPdo(new MySqlConnection($read));
        self::assertSame('foo', await $connection->olap(async $_ ==> 'foo'));
        self::assertSame(
            vec[
                'SELECT VERSION()',
                "set workload = 'olap'",
                "set workload = 'oltp'",
            ],
            $write->statements,
        );
        self::assertSame(
            vec["set workload = 'olap'", "set workload = 'oltp'"],
            $read->statements,
        );
    }

    private static function readWrite(
        bool $sticky = false,
    ): (MySqlConnection, FakeDriver, FakeDriver) {
        $write = new FakeDriver();
        $read = new FakeDriver();
        $connection = (
            new MySqlConnection($write, '', '', dict['sticky' => $sticky])
        )->setReadPdo(new MySqlConnection($read));
        return tuple($connection, $write, $read);
    }

    public async function testUsingWritePdoUsesWritePdoForReadsWithinCallback(
    ): Awaitable<void> {
        list($connection, $write, $read) = self::readWrite();
        self::assertSame($read, $connection->getReadPdo());
        self::assertSame(
            'foo',
            await $connection->usingWritePdo(async $connection ==> {
                self::assertSame($write, $connection->getReadPdo());
                return 'foo';
            }),
        );
        self::assertSame($read, $connection->getReadPdo());
    }

    public async function testUsingWritePdoRestoresPreviousStateWhenCallbackThrows(
    ): Awaitable<void> {
        list($connection, $_, $read) = self::readWrite();
        try {
            await $connection->usingWritePdo(async $_ ==> {
                throw new \Exception('Whoops!');
            });
            self::fail('Exception was not thrown.');
        } catch (\Exception $e) {
            self::assertSame('Whoops!', $e->getMessage());
        }
        self::assertSame($read, $connection->getReadPdo());
    }

    public async function testUsingWritePdoPreservesAnAlreadyEnabledWriteConnectionPreference(
    ): Awaitable<void> {
        list($connection, $write, $_) = self::readWrite();
        $connection->useWriteConnectionWhenReading();
        await $connection->usingWritePdo(async $_ ==> null);
        self::assertSame($write, $connection->getReadPdo());
    }

    public async function testWithoutAffectingStickiness(): Awaitable<void> {
        $connection = new MySqlConnection(new FakeDriver());
        await $connection->withoutAffectingStickiness(async $connection ==> {
            $connection->recordsHaveBeenModified();
        });
        self::assertFalse($connection->hasModifiedRecords());
    }

    public async function testUsingReadPdoUsesReadPdoWhenSticky(
    ): Awaitable<void> {
        list($connection, $write, $read) = self::readWrite(true);
        $connection->recordsHaveBeenModified();
        self::assertSame(
            $read,
            await $connection->usingReadPdo(
                async $connection ==> $connection->getReadPdo(),
            ),
        );
        self::assertSame($write, $connection->getReadPdo());
    }

    // Added: select() runs on the read connection, and on the write one
    // inside a transaction or when asked.
    public async function testSelectRunsOnTheReadConnection(): Awaitable<void> {
        list($connection, $write, $read) = self::readWrite();
        await $connection->select(Sql::raw('select 1'));
        await $connection->select(Sql::raw('select 2'), false);
        await $connection->selectFromWriteConnection(Sql::raw('select 3'));
        await $connection->transaction(async $_ ==> {
            await $connection->select(Sql::raw('select 4'));
        });
        self::assertSame(vec['select 1'], $read->statements);
        self::assertSame(
            vec['select 2', 'select 3', 'BEGIN', 'select 4', 'COMMIT'],
            $write->statements,
        );
    }

    // Added: table() and query() give the model's typed builder on the
    // connection, aliased by table()'s second argument.
    public async function testTableReturnsTheModelsTypedBuilder(
    ): Awaitable<void> {
        list($connection, $_) = await self::connection();
        self::assertSame(
            'SELECT `id`, `name`, `email`, `bio`, `score` FROM `users` WHERE 1 = 1',
            $connection->query(\App\Models\Users::class)->toSql()->text(),
        );
        self::assertStringContainsString(
            'FROM `users` AS `u`',
            $connection->table(\App\Models\Users::class, 'u')
                ->toSql()
                ->text(),
        );
    }

    // Added: selectResultSets() returns the driver's single result set.
    public async function testSelectResultSetsReturnsTheResultSet(
    ): Awaitable<void> {
        list($connection, $_) = await self::connection();
        self::assertSame(
            vec[vec[dict['a' => '1']]],
            await $connection->selectResultSets(Sql::raw('select 1 as a')),
        );
    }

    public async function testSwapPDOWithOpenTransactionResetsTransactionLevel(
    ): Awaitable<void> {
        list($connection, $_) = self::fake();
        await $connection->beginTransaction();
        await $connection->disconnect();
        self::assertSame(0, $connection->transactionLevel());
    }

    public async function testDisconnectClearsTransactionManagerState(
    ): Awaitable<void> {
        list($connection, $_) = self::fake();
        $connection->setName('default');
        $manager = new DatabaseTransactionsManager();
        $connection->setTransactionManager($manager);

        $manager->begin('default', 1);
        $manager->begin('default', 2);
        $manager->stageTransactions('default', 2);
        self::assertCount(1, $manager->getCommittedTransactions());
        self::assertCount(1, $manager->getPendingTransactions());

        await $connection->disconnect();
        self::assertCount(0, $manager->getCommittedTransactions());
        self::assertCount(0, $manager->getPendingTransactions());
    }

    public async function testRedundantRollBackFiresNoEvent(): Awaitable<void> {
        list($connection, $events) = await self::connection();
        await $connection->rollBack();
        $events->assertNothingDispatched();
    }

    public async function testWhenTransactionRunsLongerThan(): Awaitable<void> {
        list($connection, $_) = await self::connection();
        $called = new Ref(0);
        $connection->whenTransactionRunsLongerThan(200, ($_, $_, $_) ==> {
            $called->value++;
        });

        await $connection->transaction(async $_ ==> {});
        self::assertSame(0, $called->value);

        await $connection->transaction(async $_ ==> {
            await $connection->transaction(async $_ ==> {
                \usleep(300000);
            });
        });
        self::assertSame(1, $called->value);
    }

    public async function testTransactionMethodRunsSuccessfully(
    ): Awaitable<void> {
        list($connection, $driver) = self::fake();
        $result = await $connection->transaction(async $_ ==> 'result');
        self::assertSame('result', $result);
        self::assertSame(vec['BEGIN', 'COMMIT'], $driver->statements);
    }

    public async function testTransactionRetriesOnCommitDeadlockWhenPDOHasActiveTransaction(
    ): Awaitable<void> {
        $commits = new Ref(0);
        list($connection, $driver) = self::fake($sql ==> {
            if ($sql !== 'COMMIT') return null;
            $commits->value++;
            return $commits->value === 1
                ? new \PDOException('Deadlock found when trying to get lock')
                : null;
        });
        $result = await $connection->transaction(async $_ ==> 'success', 2);
        self::assertSame('success', $result);
        self::assertSame(
            vec['BEGIN', 'COMMIT', 'ROLLBACK', 'BEGIN', 'COMMIT'],
            $driver->statements,
        );
    }

    public async function testTransactionMethodRetriesOnDeadlock(
    ): Awaitable<void> {
        list($connection, $driver) = self::fake();
        await self::assertThrowsAsync(
            QueryException::class,
            () ==> $connection->transaction(
                async $_ ==> {
                    throw new QueryException(
                        'conn',
                        '',
                        vec[],
                        new \Exception(
                            'Deadlock found when trying to get lock',
                        ),
                    );
                },
                3,
            ),
            'Deadlock found when trying to get lock (Connection: conn, SQL: )',
        );
        self::assertSame(
            vec['BEGIN', 'ROLLBACK', 'BEGIN', 'ROLLBACK', 'BEGIN', 'ROLLBACK'],
            $driver->statements,
        );
    }

    public async function testTransactionMethodRollsbackAndThrows(
    ): Awaitable<void> {
        list($connection, $driver) = self::fake();
        await self::assertThrowsAsync(
            \Exception::class,
            () ==> $connection->transaction(async $_ ==> {
                throw new \Exception('foo');
            }),
            'foo',
        );
        self::assertSame(vec['BEGIN', 'ROLLBACK'], $driver->statements);
    }

    public async function testOnLostConnectionPDOIsNotSwappedWithinATransaction(
    ): Awaitable<void> {
        list($connection, $_) = self::fake(
            $sql ==> $sql === 'foo'
                ? new \PDOException('server has gone away')
                : null,
        );
        $reconnects = new Ref(0);
        $connection->setReconnector(async $_ ==> {
            $reconnects->value++;
        });
        await $connection->beginTransaction();
        await self::assertThrowsAsync(
            QueryException::class,
            () ==> $connection->statement(Sql::raw('foo')),
            'server has gone away (Connection: conn, Database: , SQL: foo)',
        );
        self::assertSame(0, $reconnects->value);
    }

    public async function testQueryExceptionEmbedsBindingsByDefault(
    ): Awaitable<void> {
        list($connection, $_) = await self::connection();
        try {
            await $connection->statement(
                Sql::raw('SELECT * FROM users WHERE email = ')
                    ->then(Sql::value('foo@example.com')),
            );
            self::fail('A QueryException was not thrown.');
        } catch (QueryException $e) {
            self::assertStringContainsString(
                'SQL: SELECT * FROM users WHERE email = foo@example.com',
                $e->getMessage(),
            );
        }
    }

    public async function testQueryExceptionMasksBindingsWhenEnabledOnTheConnection(
    ): Awaitable<void> {
        $sqlite = await SQLiteConnector::open(':memory:');
        $connection = new Connection(
            $sqlite->getPdo(),
            '',
            '',
            dict['mask_bindings_in_exception_messages' => true],
        );
        try {
            await $connection->statement(
                Sql::raw('SELECT * FROM users WHERE email = ')
                    ->then(Sql::value('foo@example.com')),
            );
            self::fail('A QueryException was not thrown.');
        } catch (QueryException $e) {
            self::assertStringContainsString(
                'SQL: SELECT * FROM users WHERE email = ?',
                $e->getMessage(),
            );
            self::assertStringNotContainsString(
                'foo@example.com',
                $e->getMessage(),
            );
            self::assertSame(vec['foo@example.com'], $e->getBindings());
        }
    }

    public async function testOnLostConnectionPDOIsSwappedOutsideTransaction(
    ): Awaitable<void> {
        $executions = new Ref(0);
        list($connection, $_) = self::fake($_ ==> {
            $executions->value++;
            return $executions->value === 1
                ? new \PDOException('server has gone away')
                : null;
        });
        $called = new Ref(false);
        $connection->setReconnector(async $_ ==> {
            $called->value = true;
        });

        self::assertTrue(await $connection->statement(Sql::raw('foo')));
        self::assertTrue($called->value);
    }

    public async function testQueriesRunWhileReconnectingDoNotReconnectAgain(
    ): Awaitable<void> {
        list($connection, $_) = self::fake(
            $_ ==> new \PDOException(
                'SQLSTATE[08006] [7] connection to server at "127.0.0.1", port 5432 failed: Connection refused',
            ),
        );
        $reconnects = new Ref(0);
        $connection->setReconnector(async $connection ==> {
            $reconnects->value++;
            if ($reconnects->value > 1)
                self::fail(
                    'The connection reconnected while it was already reconnecting.',
                );
            await $connection->statement(Sql::raw('bar'));
        });

        await self::assertThrowsAsync(
            QueryException::class,
            () ==> $connection->statement(Sql::raw('foo')),
        );
        self::assertSame(1, $reconnects->value);
    }

    public async function testPrepareBindings(): Awaitable<void> {
        list($connection, $_) = await self::connection();
        $date = new \DateTimeImmutable('2024-01-02 03:04:05');
        self::assertSame(
            vec['2024-01-02 03:04:05', 1, 0, 'foo'],
            $connection->prepareBindings(vec[$date, true, false, 'foo']),
        );
    }

    public async function testBeforeExecutingHooksCanBeRegistered(
    ): Awaitable<void> {
        list($connection, $_) = await self::connection();
        $connection->beforeExecuting(($_, $_) ==> {
            throw new \Exception('The callback was fired');
        });
        await self::assertThrowsAsync(
            \Exception::class,
            () ==> $connection->select(
                Sql::raw('foo bar ')->then(Sql::value('baz')),
            ),
            'The callback was fired',
        );
    }

    public async function testBeforeStartingTransactionHooksCanBeRegistered(
    ): Awaitable<void> {
        list($connection, $_) = await self::connection();
        $connection->beforeStartingTransaction($_ ==> {
            throw new \Exception('The callback was fired');
        });
        await self::assertThrowsAsync(
            \Exception::class,
            () ==> $connection->beginTransaction(),
            'The callback was fired',
        );
    }

    public async function testPretendOnlyLogsQueries(): Awaitable<void> {
        list($connection, $_) = await self::connection();
        $queries = await $connection->pretend(async $connection ==> {
            await $connection->select(
                Sql::raw('foo bar ')->then(Sql::value('baz')),
            );
        });
        self::assertSame('foo bar ?', $queries[0]['query']);
        self::assertSame(vec['baz'], $queries[0]['bindings']);
    }

    public async function testSchemaBuilderCanBeCreated(): Awaitable<void> {
        list($connection, $_) = await self::connection();
        $schema = $connection->getSchemaBuilder();
        self::assertSame($connection, $schema->getConnection());
    }

    public async function testGetRawQueryLog(): Awaitable<void> {
        list($connection, $_) = await self::connection();
        $connection->enableQueryLog();
        await $connection->select(
            Sql::raw('SELECT ')->then(Sql::value('foo'))
                ->then(Sql::raw(' AS col')),
        );
        $log = $connection->getRawQueryLog();
        self::assertSame("SELECT 'foo' AS col", $log[0]['raw_query']);
        self::assertSame(
            $connection->getQueryLog()[0]['time'],
            $log[0]['time'],
        );
    }

    // Added: beginTransaction() inside a hand-driven transaction opens a
    // savepoint that rollBack() returns to and commit() forgets.
    public async function testHandDrivenTransactionsNestSavepoints(
    ): Awaitable<void> {
        list($connection, $_) = await self::connection();
        await $connection->statement(Sql::raw('CREATE TABLE t (v INTEGER)'));
        await $connection->beginTransaction();
        await $connection->insert(Sql::raw('INSERT INTO t VALUES (1)'));
        await $connection->beginTransaction();
        self::assertSame(2, $connection->transactionLevel());
        await $connection->insert(Sql::raw('INSERT INTO t VALUES (2)'));
        await $connection->rollBack();
        self::assertSame(1, $connection->transactionLevel());
        await $connection->commit();
        self::assertSame(0, $connection->transactionLevel());
        self::assertEquals(
            1,
            await $connection->scalar(Sql::raw('SELECT COUNT(*) FROM t')),
        );
    }

    // Added: a duplicate key becomes a UniqueConstraintViolationException
    // naming the columns.
    public async function testUniqueConstraintViolationNamesTheColumns(
    ): Awaitable<void> {
        list($connection, $_) = await self::connection();
        await $connection->statement(
            Sql::raw('CREATE TABLE users (email VARCHAR UNIQUE)'),
        );
        await $connection->insert(
            Sql::raw("INSERT INTO users VALUES ('a@example.com')"),
        );
        try {
            await $connection->insert(
                Sql::raw("INSERT INTO users VALUES ('a@example.com')"),
            );
            self::fail('A UniqueConstraintViolationException was not thrown.');
        } catch (UniqueConstraintViolationException $e) {
            self::assertSame(vec['email'], $e->columns);
            self::assertSame('name', $e->getConnectionName());
        }
    }
}

// A driver that records each statement's text and throws the error the
// test's callback returns for it.
final class FakeDriver implements \Hacklar\Driver {
    public vec<string> $statements = vec[];

    public function __construct(
        private ?(function(string): ?\Exception) $fail = null,
        // What SELECT VERSION() answers, when set.
        private ?string $version = null,
    ) {}

    // A driver that answers SELECT VERSION() is a MySQL one.
    public function dialect(): \Hacklar\Dialect {
        return $this->version is null
            ? \Hacklar\Dialect::SQLITE
            : \Hacklar\Dialect::MYSQL;
    }

    public async function execute(
        Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
        $text = $sql->text();
        $this->statements[] = $text;
        $fail = $this->fail;
        $error = $fail is null ? null : $fail($text);
        if ($error is nonnull) throw $error;
        $version = $this->version;
        if ($version is nonnull && $text === 'SELECT VERSION()')
            return shape(
                'rows' => vec[dict['VERSION()' => $version]],
                'affected' => 0,
            );
        return shape('rows' => vec[], 'affected' => 0);
    }

    public async function close(): Awaitable<void> {}
}

<<__EntryPoint>>
async function database_connection_test(): Awaitable<void> {
    await (new DatabaseConnectionTest())->run();
}
