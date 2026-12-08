namespace Hacklar\Test\Laravel\Console\Scheduling;

use type Hacklar\SessionSerialization;
use type Illuminate\Cache\{ArrayStore, Repository, SessionStore};
use type Illuminate\Console\Scheduling\{Event, EventMutex};
use type Illuminate\Contracts\Cache\Factory;
use type Illuminate\Session\{ArraySessionHandler, Store as Session};

// Port of tests/Console/Fixtures/FakeCacheFactory.php: hands out one
// repository and records the store name asked for.
final class FakeCacheFactory implements Factory {
    public ?string $name = null;

    public Repository $repository;

    public function __construct() {
        $this->repository = new Repository(new ArrayStore());
    }

    public function store(?string $name = null): Repository {
        $this->name = $name;
        return $this->repository;
    }
}

// Port of tests/Console/Fixtures/FakeEventMutex.php: never holds a mutex.
final class FakeEventMutex implements EventMutex {
    public async function create(Event $_event): Awaitable<bool> {
        return true;
    }

    public async function exists(Event $_event): Awaitable<bool> {
        return false;
    }

    public async function forget(Event $_event): Awaitable<void> {}
}

// A repository over a store without locks. Laravel's tests use
// StorageStore over an in-memory filesystem, which is not ported; the
// session store is the store here that has no locks.
function storage_repository(): Repository {
    return new Repository(new SessionStore(new Session(
        'name',
        new ArraySessionHandler(10),
        'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        SessionSerialization::PHP,
    )));
}

// The anonymous Event subclass of EventTest: counts executions instead of
// starting a process.
final class EventTestCountingEvent extends Event {
    public int $executions = 0;

    <<__Override>>
    protected async function execute(
        \Illuminate\Contracts\Container\Container $_container,
    ): Awaitable<int> {
        $this->executions++;
        return 0;
    }
}

// Stands in for EventTest's EventMutex double: create() answers from the
// queued results and forget() calls are counted.
final class EventTestSequenceMutex implements EventMutex {
    public int $forgets = 0;

    public function __construct(public vec<bool> $creates) {}

    public async function create(Event $_event): Awaitable<bool> {
        $result = \HH\Lib\C\firstx($this->creates);
        $this->creates = \HH\Lib\Vec\drop($this->creates, 1);
        return $result;
    }

    public async function exists(Event $_event): Awaitable<bool> {
        return false;
    }

    public async function forget(Event $_event): Awaitable<void> {
        $this->forgets++;
    }
}

// Stands in for ScheduleTest's SchedulingMutex double, which the tests
// never call: every run is claimed.
final class FakeSchedulingMutex
    implements \Illuminate\Console\Scheduling\SchedulingMutex {
    public async function create(
        Event $_event,
        \DateTimeInterface $_time,
    ): Awaitable<bool> {
        return true;
    }

    public async function exists(
        Event $_event,
        \DateTimeInterface $_time,
    ): Awaitable<bool> {
        return false;
    }
}

// Port of ScheduleWorkCommandTest's ScheduleWorkCommandTestStub: exposes
// the worker's state and replaces each 100ms tick with a counter and a
// test callback.
final class ScheduleWorkCommandTestStub
    extends \Illuminate\Console\Scheduling\ScheduleWorkCommand {
    public int $ticks = 0;

    public ?(function(ScheduleWorkCommandTestStub): void) $onTick = null;

    public function callListenForSignals(): void {
        $this->listenForSignals();
    }

    public function shouldQuit(): bool {
        return $this->shouldQuit;
    }

    public function markShouldQuit(): void {
        $this->shouldQuit = true;
    }

    public function runWork(
        string $command,
        vec<\Illuminate\Contracts\Process\InvokedProcess> $executions = vec[],
    ): Awaitable<int> {
        $this->executions = $executions;

        return $this->work($command);
    }

    public function remainingExecutions(
    ): vec<\Illuminate\Contracts\Process\InvokedProcess> {
        return $this->executions;
    }

    <<__Override>>
    protected async function sleep(): Awaitable<void> {
        $this->ticks++;

        $onTick = $this->onTick;
        if ($onTick is nonnull) $onTick($this);
    }
}

// Stands in for the Contracts\Foundation\Application doubles: a fixed
// environment that is never down for maintenance, counting the calls the
// doubles expected.
final class FakeApplication
    implements \HackCompat\Foundation\ApplicationEnvironment {
    public int $environmentCalls = 0;
    public int $maintenanceCalls = 0;

    public function __construct(private string $environment) {}

    public function environment(): string {
        $this->environmentCalls++;
        return $this->environment;
    }

    public async function isDownForMaintenance(): Awaitable<bool> {
        $this->maintenanceCalls++;
        return false;
    }
}
