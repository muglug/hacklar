namespace Hacklar\Test\Laravel\Console;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{ArrayStore, Repository};
use type Illuminate\Contracts\Cache\Store;
use type Illuminate\Console\{CacheCommandMutex, Command};
use type Illuminate\Contracts\Cache\Factory;

/**
 * Port of laravel/framework tests/Console/CacheCommandMutexTest.php.
 *
 * Laravel mocks the cache factory and repository with jmac/double. Here
 * RecordingCacheFactory hands out real array-store repositories and
 * records the store names asked for, and the cache-entry (non-lock)
 * cases use a mutex whose shouldUseLocks() is false, because every
 * ported store is a lock provider. Commands are named by their
 * signature, and isolatableId() is Command's own method.
 * Nothing is left out.
 */
final class CacheCommandMutexTest extends TestCase {
    private RecordingCacheFactory $cacheFactory;
    private CacheCommandMutex $mutex;
    private Command $command;

    public function __construct() {
        $this->cacheFactory = new RecordingCacheFactory();
        $this->mutex = new CacheCommandMutex($this->cacheFactory);
        $this->command = new CacheCommandMutexTestCommand();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->cacheFactory = new RecordingCacheFactory();
        $this->mutex = new CacheCommandMutex($this->cacheFactory);
        $this->command = new CacheCommandMutexTestCommand();
    }

    public async function testCanCreateMutex(): Awaitable<void> {
        $mutex = new CacheEntryCommandMutex($this->cacheFactory);

        self::assertTrue(await $mutex->create($this->command));
    }

    public async function testCannotCreateMutexIfAlreadyExist(
    ): Awaitable<void> {
        $mutex = new CacheEntryCommandMutex($this->cacheFactory);
        await $mutex->create($this->command);

        self::assertFalse(await $mutex->create($this->command));
    }

    public async function testCanCreateMutexWithCustomConnection(
    ): Awaitable<void> {
        $mutex = new CacheEntryCommandMutex($this->cacheFactory);
        $mutex->useStore('test');

        self::assertTrue(await $mutex->create($this->command));
        self::assertSame(vec['test'], $this->cacheFactory->requested);
    }

    public async function testCanCreateMutexWithLockProvider(
    ): Awaitable<void> {
        self::assertTrue(await $this->mutex->create($this->command));
        self::assertSame(vec[null], $this->cacheFactory->requested);
    }

    public async function testCannotCreateMutexIfAlreadyExistWithLockProvider(
    ): Awaitable<void> {
        await $this->mutex->create($this->command);

        self::assertFalse(await $this->mutex->create($this->command));
        self::assertCount(2, $this->cacheFactory->requested);
    }

    public async function testCanCreateMutexWithCustomConnectionWithLockProvider(
    ): Awaitable<void> {
        $this->mutex->useStore('test');

        self::assertTrue(await $this->mutex->create($this->command));
        self::assertSame(vec['test'], $this->cacheFactory->requested);
    }

    public async function testCommandMutexNameWithoutIsolatedMutexNameMethod(
    ): Awaitable<void> {
        $mutex = new CacheEntryCommandMutex($this->cacheFactory);
        await $mutex->create($this->command);

        self::assertTrue(
            await $this->cacheFactory
                ->store()
                ->has('framework'.\DIRECTORY_SEPARATOR.'command-command-name'),
        );
    }

    public async function testCommandMutexNameWithIsolatedMutexNameMethod(
    ): Awaitable<void> {
        $mutex = new CacheEntryCommandMutex($this->cacheFactory);
        await $mutex->create(new IsolatedCacheCommandMutexTestCommand());

        self::assertTrue(
            await $this->cacheFactory->store()->has(
                'framework'.
                \DIRECTORY_SEPARATOR.
                'command-command-name-isolated',
            ),
        );
    }
}

<<__Sealed(IsolatedCacheCommandMutexTestCommand::class)>>
class CacheCommandMutexTestCommand extends Command {
    public function __construct() {
        $this->signature = 'command-name';
    }

    <<__Override>>
    public function register(\Illuminate\Console\Application $_artisan): void {}
}

final class IsolatedCacheCommandMutexTestCommand
    extends CacheCommandMutexTestCommand {
    <<__Override>>
    public function isolatableId(): ?string {
        return 'isolated';
    }
}

final class CacheEntryCommandMutex extends CacheCommandMutex {
    <<__Override>>
    protected function shouldUseLocks(Store $_store): bool {
        return false;
    }
}

final class RecordingCacheFactory implements Factory {
    public vec<?string> $requested = vec[];
    private Repository $repository;

    public function __construct() {
        $this->repository = new Repository(new ArrayStore());
    }

    public function store(?string $name = null): Repository {
        $this->requested[] = $name;
        return $this->repository;
    }
}

<<__EntryPoint>>
async function laravel_console_cache_command_mutex_test(): Awaitable<void> {
    await (new CacheCommandMutexTest())->run();
}
