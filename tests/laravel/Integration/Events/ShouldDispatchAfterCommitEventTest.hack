namespace Hacklar\Test\Laravel\Integration\Events;

use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Contracts\Events\ShouldDispatchAfterCommit;
use type Illuminate\Database\Connection;
use type Illuminate\Events\Dispatcher;

/**
 * Port of laravel/framework
 * tests/Integration/Events/ShouldDispatchAfterCommitEventTest.php.
 *
 * DB::transaction() is a transaction on an in-memory SQLite connection
 * (nested ones are savepoints), and the event dispatcher resolves the
 * connection's current transaction as Laravel's resolves the transaction
 * manager. The listeners' static $ran flags become a recorded set of the
 * events that ran. A failing transaction throws inside its callback, and
 * the failure is caught outside it, as in Laravel's tests.
 */
final class ShouldDispatchAfterCommitEventTest extends TestCase {
    const string EVENT = 'ShouldDispatchAfterCommitTestEvent';
    const string ANOTHER = 'AnotherShouldDispatchAfterCommitTestEvent';

    private ?Connection $db = null;
    private ?Dispatcher<AfterCommitTestEvent> $events = null;
    private Ref<keyset<string>> $ran;

    public function __construct() {
        $this->ran = new Ref(keyset[]);
    }

    public async function testEventIsDispatchedIfThereIsNoTransaction(
    ): Awaitable<void> {
        await $this->boot();
        await $this->dispatch(self::EVENT);

        self::assertTrue($this->ran(self::EVENT));
    }

    public async function testEventIsNotDispatchedIfTransactionFails(
    ): Awaitable<void> {
        await $this->boot();
        await $this->failing(async () ==> {
            await $this->dispatch(self::EVENT);
        });

        self::assertFalse($this->ran(self::EVENT));
    }

    public async function testEventIsDispatchedIfTransactionSucceeds(
    ): Awaitable<void> {
        await $this->boot();
        await $this->transaction(async () ==> {
            await $this->dispatch(self::EVENT);
        });

        self::assertTrue($this->ran(self::EVENT));
    }

    public async function testItHandlesNestedTransactions(): Awaitable<void> {
        await $this->boot();
        await $this->transaction(async () ==> {
            await $this->failing(async () ==> {
                await $this->dispatch(self::EVENT);
            });
            await $this->dispatch(self::ANOTHER);
        });

        self::assertFalse($this->ran(self::EVENT));
        self::assertTrue($this->ran(self::ANOTHER));
    }

    public async function testItOnlyDispatchesNestedTransactionsEventsAfterTheRootTransactionIsCommitted(
    ): Awaitable<void> {
        await $this->boot();
        await $this->transaction(async () ==> {
            await $this->dispatch(self::ANOTHER);
            await $this->transaction(async () ==> {
                await $this->dispatch(self::EVENT);
            });
            self::assertFalse($this->ran(self::EVENT));
            self::assertFalse($this->ran(self::ANOTHER));
        });

        self::assertTrue($this->ran(self::EVENT));
        self::assertTrue($this->ran(self::ANOTHER));
    }

    public async function testItOnlyDispatchesNestedTransactionsEventsAfterTheRootTransactionIsCommittedDifferentOrder(
    ): Awaitable<void> {
        await $this->boot();
        await $this->transaction(async () ==> {
            await $this->transaction(async () ==> {
                await $this->dispatch(self::EVENT);
            });
            self::assertFalse($this->ran(self::EVENT));
            await $this->dispatch(self::ANOTHER);
        });

        self::assertTrue($this->ran(self::EVENT));
        self::assertTrue($this->ran(self::ANOTHER));
    }

    public async function testItDoesNotDispatchAfterCommitEventsImmediatelyIfASiblingTransactionIsCommittedFirst(
    ): Awaitable<void> {
        await $this->boot();
        await $this->transaction(async () ==> {
            await $this->transaction(async () ==> {});
            await $this->dispatch(self::EVENT);
            self::assertFalse($this->ran(self::EVENT));
        });

        self::assertTrue($this->ran(self::EVENT));
    }

    public async function testChildEventsAreNotDispatchedIfParentTransactionFails(
    ): Awaitable<void> {
        await $this->boot();
        await $this->failing(async () ==> {
            await $this->transaction(async () ==> {
                await $this->dispatch(self::EVENT);
            });
            self::assertFalse($this->ran(self::EVENT));
        });
        await $this->transaction(async () ==> {});

        self::assertFalse($this->ran(self::EVENT));
    }

    public async function testItHandlesNestedTransactionsWhereTheSecondOneFails(
    ): Awaitable<void> {
        await $this->boot();
        await $this->transaction(async () ==> {
            await $this->transaction(async () ==> {
                await $this->dispatch(self::EVENT);
            });
            await $this->failing(async () ==> {
                await $this->dispatch(self::ANOTHER);
            });
        });

        self::assertTrue($this->ran(self::EVENT));
        self::assertFalse($this->ran(self::ANOTHER));
    }

    public async function testChildCallbacksShouldNotBeDispatchedIfTheirParentFails(
    ): Awaitable<void> {
        await $this->boot();
        await $this->transaction(async () ==> {
            await $this->failing(async () ==> {
                await $this->transaction(async () ==> {
                    await $this->dispatch(self::EVENT);
                });
            });
        });

        self::assertFalse($this->ran(self::EVENT));
    }

    public async function testItHandlesFailuresWithTransactionsTwoLevelsHigher(
    ): Awaitable<void> {
        await $this->boot();
        await $this->transaction(async () ==> {
            await $this->transaction(async () ==> {
                await $this->transaction(async () ==> {
                    await $this->dispatch(self::EVENT);
                });
            });
            await $this->failing(async () ==> {
                await $this->dispatch(self::ANOTHER);
            });
        });

        self::assertTrue($this->ran(self::EVENT));
        self::assertFalse($this->ran(self::ANOTHER));
    }

    public async function testCommittedTransactionThatWasDeeplyNestedIsRemovedIfTopLevelFails(
    ): Awaitable<void> {
        await $this->boot();
        await $this->transaction(async () ==> {
            await $this->failing(async () ==> {
                await $this->transaction(async () ==> {
                    await $this->transaction(async () ==> {
                        await $this->transaction(async () ==> {
                            await $this->dispatch(self::EVENT);
                        });
                    });
                });
            });
        });

        self::assertFalse($this->ran(self::EVENT));
    }

    private async function boot(): Awaitable<void> {
        await $this->db?->close();
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        $this->db = $db;
        $this->ran = new Ref(keyset[]);
        $ran = $this->ran;
        $events = new Dispatcher<AfterCommitTestEvent>();
        $events->listen(async $event ==> {
            $ran->value[] = $event->name;
        });
        $events->setTransactionManagerResolver(
            () ==> $db->currentTransaction(),
        );
        $this->events = $events;
    }

    private async function dispatch(string $name): Awaitable<void> {
        await ($this->events as nonnull)
            ->dispatch(new AfterCommitTestEvent($name));
    }

    private async function transaction(
        (function(): Awaitable<void>) $callback,
    ): Awaitable<void> {
        await ($this->db as nonnull)->transaction(async $_ ==> {
            await $callback();
        });
    }

    // A transaction whose callback throws after running $callback; the
    // failure is caught here.
    private async function failing(
        (function(): Awaitable<void>) $callback,
    ): Awaitable<void> {
        try {
            await $this->transaction(async () ==> {
                await $callback();
                throw new \RuntimeException('rollback');
            });
        } catch (\RuntimeException $_) {
        }
    }

    private function ran(string $name): bool {
        return \HH\Lib\C\contains_key($this->ran->value, $name);
    }
}

final class AfterCommitTestEvent implements ShouldDispatchAfterCommit {
    public function __construct(public string $name) {}
}

<<__EntryPoint>>
async function laravel_integration_events_should_dispatch_after_commit_event_test(
): Awaitable<void> {
    await (new ShouldDispatchAfterCommitEventTest())->run();
}
