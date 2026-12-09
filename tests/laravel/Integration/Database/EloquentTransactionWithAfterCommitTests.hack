namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\{EventDecision, ModelObserverRegistration};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentTransactionWithAfterCommitTests.php.
 *
 * The trait's tests run against the connection the using test case opens,
 * with the generated DbtTacUser in place of the auth User. Observers are
 * ModelObserverRegistration::forModel(...)->afterCommit(), Laravel's
 * observer with $afterCommit = true; their counters live in
 * TacObserverState.
 *
 * Left out:
 * - testObserverCalledWithAfterCommitWhenInsideTransactionWithDispatchSync:
 *   it needs the queue fixture job and the password_reset_tokens
 *   migration; the after-commit observer it relies on is covered by the
 *   other cases.
 */
trait EloquentTransactionWithAfterCommitTests {
    require extends TestCase;

    abstract protected function connection(): Awaitable<Connection>;

    private static int $userCount = 0;

    private static function rawUser(): Models\DbtTacUserInsert {
        self::$userCount++;
        return shape(
            'name' => 'User '.self::$userCount,
            'email' => 'user'.self::$userCount.'@example.com',
        );
    }

    private static function observeCreated(): void {
        TacObserverState::reset();
        Models\DbtTacUser::flushEventListeners();
        Models\DbtTacUser::observe(
            ModelObserverRegistration::forModel<Models\DbtTacUser>(dict[
                'created' => (Models\DbtTacUser $_) ==> {
                    TacObserverState::$calledTimes++;
                    return null;
                },
            ])->afterCommit(),
        );
    }

    public async function testObserverIsCalledOnTestsWithAfterCommit(
    ): Awaitable<void> {
        $db = await $this->connection();
        self::observeCreated();

        $user1 = await Models\DbtTacUser::create(self::rawUser(), $db);

        self::assertTrue($user1->exists);
        self::assertSame(
            1,
            TacObserverState::$calledTimes,
            'Failed to assert the observer was called once.',
        );
    }

    public async function testObserverCalledWithAfterCommitWhenInsideTransaction(
    ): Awaitable<void> {
        $db = await $this->connection();
        self::observeCreated();

        $user1 = await $db->transaction(
            async $_ ==> await Models\DbtTacUser::create(self::rawUser(), $db),
        );

        self::assertTrue($user1->exists);
        self::assertSame(
            1,
            TacObserverState::$calledTimes,
            'Failed to assert the observer was called once.',
        );
    }

    public async function testObserverIsCalledOnTestsWithAfterCommitWhenUsingSavepoint(
    ): Awaitable<void> {
        $db = await $this->connection();
        self::observeCreated();

        $user1 =
            await Models\DbtTacUser::query($db)->createOrFirst(self::rawUser());

        self::assertTrue($user1->exists);
        self::assertSame(
            1,
            TacObserverState::$calledTimes,
            'Failed to assert the observer was called once.',
        );
    }

    public async function testObserverIsCalledOnTestsWithAfterCommitWhenUsingSavepointAndInsideTransaction(
    ): Awaitable<void> {
        $db = await $this->connection();
        self::observeCreated();

        $user1 = await $db->transaction(
            async $_ ==> await Models\DbtTacUser::query($db)
                ->createOrFirst(self::rawUser()),
        );

        self::assertTrue($user1->exists);
        self::assertSame(
            1,
            TacObserverState::$calledTimes,
            'Failed to assert the observer was called once.',
        );
    }

    public async function testObserverIsCalledEvenWhenDeeplyNestingTransactions(
    ): Awaitable<void> {
        $db = await $this->connection();
        self::observeCreated();

        $user1 = await $db->transaction(async $_ ==> {
            $user = await $db->transaction(async $_ ==> {
                $user = await $db->transaction(async $_ ==> {
                    $user = await Models\DbtTacUser::query($db)
                        ->createOrFirst(self::rawUser());
                    self::assertSame(
                        0,
                        TacObserverState::$calledTimes,
                        'Should not have been called',
                    );
                    return $user;
                });
                self::assertSame(
                    0,
                    TacObserverState::$calledTimes,
                    'Should not have been called',
                );
                return $user;
            });
            self::assertSame(
                0,
                TacObserverState::$calledTimes,
                'Should not have been called',
            );
            return $user;
        });

        self::assertTrue($user1->exists);
        self::assertSame(
            1,
            TacObserverState::$calledTimes,
            'Failed to assert the observer was called once.',
        );
    }

    public async function testAfterCommitObserverCreatingEventFiresImmediately(
    ): Awaitable<void> {
        $db = await $this->connection();
        TacObserverState::reset();
        Models\DbtTacUser::flushEventListeners();
        Models\DbtTacUser::observe(
            ModelObserverRegistration::forModel<Models\DbtTacUser>(dict[
                'creating' => (Models\DbtTacUser $_) ==> {
                    TacObserverState::$beforeCalled = true;
                    return null;
                },
                'created' => (Models\DbtTacUser $_) ==> {
                    TacObserverState::$afterCalled = true;
                    return null;
                },
            ])->afterCommit(),
        );

        await $db->transaction(async $_ ==> {
            await Models\DbtTacUser::create(self::rawUser(), $db);
            self::assertTrue(
                TacObserverState::$beforeCalled,
                'creating should fire immediately inside the transaction',
            );
            self::assertFalse(
                TacObserverState::$afterCalled,
                'created should not fire until after commit',
            );
        });

        self::assertTrue(
            TacObserverState::$afterCalled,
            'created should fire after commit',
        );
    }

    public async function testAfterCommitObserverUpdatingEventFiresImmediately(
    ): Awaitable<void> {
        $db = await $this->connection();
        TacObserverState::reset();
        Models\DbtTacUser::flushEventListeners();
        Models\DbtTacUser::observe(
            ModelObserverRegistration::forModel<Models\DbtTacUser>(dict[
                'updating' => (Models\DbtTacUser $_) ==> {
                    TacObserverState::$beforeCalled = true;
                    return null;
                },
                'updated' => (Models\DbtTacUser $_) ==> {
                    TacObserverState::$afterCalled = true;
                    return null;
                },
            ])->afterCommit(),
        );
        $user = await Models\DbtTacUser::create(self::rawUser(), $db);

        await $db->transaction(async $_ ==> {
            await $user->update(shape('name' => 'Updated Name'));
            self::assertTrue(
                TacObserverState::$beforeCalled,
                'updating should fire immediately inside the transaction',
            );
            self::assertFalse(
                TacObserverState::$afterCalled,
                'updated should not fire until after commit',
            );
        });

        self::assertTrue(
            TacObserverState::$afterCalled,
            'updated should fire after commit',
        );
    }

    public async function testAfterCommitObserverCreatingCanCancelOperation(
    ): Awaitable<void> {
        $db = await $this->connection();
        TacObserverState::reset();
        Models\DbtTacUser::flushEventListeners();
        Models\DbtTacUser::observe(
            ModelObserverRegistration::forModel<Models\DbtTacUser>(dict[
                'creating' => (Models\DbtTacUser $_) ==> {
                    TacObserverState::$beforeCalled = true;
                    return EventDecision::veto();
                },
                'created' => (Models\DbtTacUser $_) ==> {
                    TacObserverState::$afterCalled = true;
                    return null;
                },
            ])->afterCommit(),
        );

        $user = await $db->transaction(async $_ ==> {
            $user = new Models\DbtTacUser($db);
            $user->fill(self::rawUser());
            await $user->save();
            return $user;
        });

        self::assertFalse(
            $user->exists,
            'Model should not be persisted when creating returns false',
        );
        self::assertTrue(
            TacObserverState::$beforeCalled,
            'creating should have been called',
        );
        self::assertFalse(
            TacObserverState::$afterCalled,
            'created should not fire when creating was cancelled',
        );
    }

    public async function testTransactionCallbackExceptions(): Awaitable<void> {
        $db = await $this->connection();
        $firstObject = new TacObjectForTransactions();
        $secondObject = new TacObjectForTransactions();
        $rootTransactionLevel = $db->transactionLevel();

        // After commit callbacks may fail with an exception. When they do,
        // the rest of the callbacks are not executed. The transaction is
        // already committed by then, so the level is restored before any
        // callback runs, and the callbacks' exceptions leave it alone.
        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $db->transaction(async $_ ==> {
                await $db->transaction(async $_ ==> {
                    self::assertSame(
                        $rootTransactionLevel + 2,
                        $db->transactionLevel(),
                    );
                    await $db->afterCommit(async () ==> {
                        self::assertSame(
                            $rootTransactionLevel,
                            $db->transactionLevel(),
                        );
                        $firstObject->handle();
                    });
                });
                self::assertSame(
                    $rootTransactionLevel + 1,
                    $db->transactionLevel(),
                );
                await $db->afterCommit(async () ==> {
                    throw new \RuntimeException();
                });
                await $db->afterCommit(async () ==> {
                    $secondObject->handle();
                });
            }),
        );

        self::assertSame($rootTransactionLevel, $db->transactionLevel());
        self::assertTrue($firstObject->ran);
        self::assertFalse($secondObject->ran);
        self::assertSame(1, $firstObject->runs);
    }
}

final class TacObserverState {
    public static int $calledTimes = 0;
    public static bool $beforeCalled = false;
    public static bool $afterCalled = false;

    public static function reset(): void {
        self::$calledTimes = 0;
        self::$beforeCalled = false;
        self::$afterCalled = false;
    }
}

final class TacObjectForTransactions {
    public bool $ran = false;
    public int $runs = 0;

    public function handle(): void {
        $this->ran = true;
        $this->runs++;
    }
}
