namespace Hacklar\Test\Laravel\Cache;

use namespace HH\Lib\{C, IO, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{ArrayStore, CacheManager, Repository};
use type Illuminate\Cache\Console\ClearCommand;
use type Illuminate\Console\{Application as Artisan, OutputStyle};
use type Illuminate\Container\Container;
use type Illuminate\Filesystem\Filesystem;

/**
 * Port of laravel/framework tests/Cache/ClearCommandTest.php.
 *
 * The CacheManager double becomes a real manager whose stores all use a
 * custom driver returning the test's repository and recording the store
 * name asked for; the Filesystem double is ClearCommandTestFilesystem,
 * which answers exists() and files() from fixtures and records deletes.
 * The command runs through a console application with scripted output,
 * and its exit status is checked where Laravel's test checks run()'s.
 * Repository methods are async, so each call is awaited.
 *
 * Nothing is left out.
 */
final class ClearCommandTest extends TestCase {
    const string CACHE_PATH = '/storage/framework/cache';

    private Repository $cacheRepository;
    private ClearCommandTestFilesystem $files;
    private vec<?string> $requestedStores = vec[];

    public function __construct() {
        $this->cacheRepository = new Repository(new ArrayStore());
        $this->files = new ClearCommandTestFilesystem();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->cacheRepository = new Repository(new ArrayStore());
        $this->files = new ClearCommandTestFilesystem();
        $this->requestedStores = vec[];
    }

    public async function testClearWithNoStoreArgument(): Awaitable<void> {
        $this->files->exists = true;

        await $this->cacheRepository->put('foo', 'bar');

        await $this->runCommand();

        self::assertSame(vec['default'], $this->requestedStores);
        self::assertNull(await $this->cacheRepository->get('foo'));
    }

    public async function testClearWithStoreArgument(): Awaitable<void> {
        $this->files->exists = true;

        await $this->cacheRepository->put('foo', 'bar');

        await $this->runCommand(vec['foo']);

        self::assertSame(vec['foo'], $this->requestedStores);
        self::assertNull(await $this->cacheRepository->get('foo'));
    }

    public async function testClearWithInvalidStoreArgument(): Awaitable<void> {
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $this->runCommand(vec['bar']),
        );
    }

    public async function testClearWithTagsOption(): Awaitable<void> {
        $this->files->exists = true;

        await $this->cacheRepository
            ->tags(vec['foo', 'bar'])
            ->put('tagged', 'value');
        await $this->cacheRepository->put('untagged', 'value');

        await $this->runCommand(vec['--tags=foo,bar']);

        self::assertSame(vec['default'], $this->requestedStores);
        self::assertNull(
            await $this->cacheRepository
                ->tags(vec['foo', 'bar'])
                ->get('tagged'),
        );
        self::assertSame('value', await $this->cacheRepository
            ->get('untagged'));
    }

    public async function testClearWithStoreArgumentAndTagsOption(
    ): Awaitable<void> {
        $this->files->exists = true;

        await $this->cacheRepository->tags(vec['foo'])->put('tagged', 'value');
        await $this->cacheRepository->put('untagged', 'value');

        await $this->runCommand(vec['redis', '--tags=foo']);

        self::assertSame(vec['redis'], $this->requestedStores);
        self::assertNull(
            await $this->cacheRepository->tags(vec['foo'])->get('tagged'),
        );
        self::assertSame('value', await $this->cacheRepository
            ->get('untagged'));
    }

    public async function testClearWillClearRealTimeFacades(): Awaitable<void> {
        $this->files->exists = true;
        $this->files->files = vec['/facade-XXXX.php'];

        await $this->runCommand();

        self::assertSame(vec['/facade-XXXX.php'], $this->files->deletes);
    }

    public async function testClearWillNotClearRealTimeFacadesIfCacheDirectoryDoesntExist(
    ): Awaitable<void> {
        // No files should be looped over and nothing should be deleted if the cache directory doesn't exist
        $this->files->exists = false;
        $this->files->files = vec['/facade-XXXX.php'];

        await $this->runCommand();

        self::assertFalse($this->files->listed);
        self::assertEmpty($this->files->deletes);
    }

    public async function testClearLocksWithNoStoreArgument(): Awaitable<void> {
        $store = new CacheRepositoryTestAddingStore();
        $this->cacheRepository = new Repository($store);

        self::assertSame(0, await $this->runCommand(vec['--locks']));
        self::assertSame(vec[tuple('flushLocks', vec[])], $store->calls);
        self::assertSame(vec['default'], $this->requestedStores);
        self::assertSame(0, $this->files->existsCalls);
        self::assertFalse($this->files->listed);
        self::assertEmpty($this->files->deletes);
    }

    public async function testClearLocksWithStoreArgument(): Awaitable<void> {
        $store = new CacheRepositoryTestAddingStore();
        $this->cacheRepository = new Repository($store);

        self::assertSame(0, await $this->runCommand(vec['redis', '--locks']));
        self::assertSame(vec[tuple('flushLocks', vec[])], $store->calls);
        self::assertSame(vec['redis'], $this->requestedStores);
    }

    public async function testClearLocksCannotBeUsedWithTags(
    ): Awaitable<void> {
        self::assertSame(
            1,
            await $this->runCommand(vec['--locks', '--tags=foo']),
        );
        self::assertEmpty($this->requestedStores);
    }

    public async function testClearLocksWillFailWhenNotSupportedByStore(
    ): Awaitable<void> {
        $store = new CacheRepositoryTestStore();
        $this->cacheRepository = new Repository($store);

        self::assertSame(1, await $this->runCommand(vec['--locks']));
        self::assertEmpty($store->calls);
    }

    public async function testClearLocksWillFailWhenFlushLocksFails(
    ): Awaitable<void> {
        $store = new CacheRepositoryTestAddingStore();
        $store->results['flushLocks'] = false;
        $this->cacheRepository = new Repository($store);

        self::assertSame(1, await $this->runCommand(vec['--locks']));
        self::assertSame(vec[tuple('flushLocks', vec[])], $store->calls);
    }

    // Runs cache:clear with the arguments and returns its exit status.
    private async function runCommand(
        vec<string> $arguments = vec[],
    ): Awaitable<int> {
        $manager = new CacheManager(
            new Container(),
            shape(
                'default' => 'default',
                'stores' => dict[
                    'default' => shape('driver' => 'fixed'),
                    'foo' => shape('driver' => 'fixed'),
                    'redis' => shape('driver' => 'fixed'),
                ],
            ),
        );
        $manager->extend('fixed', ($_app, $config) ==> {
            $this->requestedStores[] = $config['store'] ?? null;
            return $this->cacheRepository;
        });
        $artisan = new Artisan();
        (new ClearCommand($manager, $this->files, self::CACHE_PATH))
            ->register($artisan);
        return await $artisan->run(
            Vec\concat(vec['cache:clear'], $arguments),
            OutputStyle::scripted(
                new IO\MemoryHandle(),
                new IO\MemoryHandle(),
                new IO\MemoryHandle(),
                false,
            ),
        );
    }
}

// Laravel's test mocks Filesystem; this subclass answers exists() and
// files() from fixtures and records the deletes.
final class ClearCommandTestFilesystem extends Filesystem {
    public bool $exists = false;
    public int $existsCalls = 0;
    public vec<string> $files = vec[];
    public bool $listed = false;
    public vec<string> $deletes = vec[];

    <<__Override>>
    public function exists(string $_path): bool {
        $this->existsCalls++;
        return $this->exists;
    }

    <<__Override>>
    public function files(
        string $_directory,
        bool $_hidden = false,
        \Illuminate\Filesystem\FilesystemDepth $_depth = 0,
    ): vec<\SplFileInfo> {
        $this->listed = true;
        return Vec\map($this->files, $file ==> new \SplFileInfo($file));
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Overrides Filesystem::delete. */
    <<__Override>>
    public function delete(
        \Illuminate\Filesystem\FilesystemPaths $paths,
        string ...$_morePaths
    ): bool {
        invariant($paths is string, 'Unexpected delete arguments');
        $this->deletes[] = $paths;
        return C\count($this->deletes) > 0;
    }
}

<<__EntryPoint>>
async function laravel_cache_clear_command_test(): Awaitable<void> {
    await (new ClearCommandTest())->run();
}
