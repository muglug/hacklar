namespace Hacklar\Test\Laravel\Cache;

use namespace HH\Lib\{C, Str};
use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\FileStore;
use type Illuminate\Filesystem\{Filesystem, FilesystemChmodResult};

/**
 * Port of laravel/framework tests/Cache/CacheFileStoreTest.php.
 *
 * The Filesystem mocks become CacheFileStoreTestFilesystem, a subclass
 * that answers from fixtures and records the calls the test then checks.
 * Carbon::setTestNow and the mocked expiration() become a frozen
 * Hacklar\Clock passed to the store, so the expected expiry is the frozen
 * time plus the TTL. The temporary directory is made per test in setUp
 * and removed in tearDown, where Laravel makes one per class. Store
 * methods are async, so each call is awaited.
 *
 * Nothing is left out.
 */
final class CacheFileStoreTest extends TestCase {
    const string DIR = '/cache-file-store-test';

    private string $tempDir = '';

    <<__Override>>
    protected function setUp(): void {
        $this->tempDir = \sys_get_temp_dir().
            '/laravel-cache-file-store-test-'.
            \bin2hex(\random_bytes(6));
        \mkdir($this->tempDir);
    }

    <<__Override>>
    protected function tearDown(): void {
        (new Filesystem())->deleteDirectory($this->tempDir);
    }

    public async function testNullIsReturnedIfFileDoesntExist(
    ): Awaitable<void> {
        $store = new FileStore(new Filesystem(), $this->tempDir);
        $value = await $store->get('foo');
        self::assertNull($value);
    }

    public async function testPutCreatesMissingDirectories(): Awaitable<void> {
        $files = new CacheFileStoreTestFilesystem();
        $hash = (\hash('sha1', 'foo') as string);
        $contents = '0000000000';
        $fullDir = self::DIR.'/'.self::cacheDir($hash);
        $store = new FileStore($files, self::DIR);
        $result = await $store->put('foo', $contents, 0);
        self::assertTrue($result);
        self::assertSame(
            vec[tuple($fullDir, 0777, true, true)],
            $files->madeDirectories,
        );
        self::assertCount(1, $files->puts);
        self::assertSame($fullDir.'/'.$hash, $files->puts[0][0]);
    }

    public async function testPutWillConsiderZeroAsEternalTime(
    ): Awaitable<void> {
        $files = new CacheFileStoreTestFilesystem();

        $filePath = self::cachePath('O--L / key');
        $ten9s = '9999999999'; // The "forever" time value.
        $fileContents = $ten9s.\serialize('gold');

        await (new FileStore($files, self::DIR))->put('O--L / key', 'gold', 0);

        // Ensure we do lock the file while putting.
        self::assertSame(
            vec[tuple($filePath, $fileContents, true)],
            $files->puts,
        );
    }

    public async function testPutWillConsiderBigValuesAsEternalTime(
    ): Awaitable<void> {
        $files = new CacheFileStoreTestFilesystem();

        $filePath = self::cachePath('O--L / key');
        $ten9s = '9999999999'; // The "forever" time value.
        $fileContents = $ten9s.\serialize('gold');

        await (new FileStore($files, self::DIR))->put(
            'O--L / key',
            'gold',
            (int)$ten9s + 1,
        );

        self::assertSame(
            vec[tuple($filePath, $fileContents, true)],
            $files->puts,
        );
    }

    public async function testExpiredItemsReturnNullAndGetDeleted(
    ): Awaitable<void> {
        $store = new FileStore(new Filesystem(), $this->tempDir);
        $path = $store->path('foo');
        (new Filesystem())->makeDirectory(\dirname($path), 0777, true, true);
        \file_put_contents($path, '0000000000');

        $value = await $store->get('foo');

        self::assertNull($value);
        self::assertFileDoesNotExist($path);
    }

    public async function testValidItemReturnsContents(): Awaitable<void> {
        $store = new FileStore(new Filesystem(), $this->tempDir);
        await $store->put('foo', 'Hello World', 10);

        self::assertSame('Hello World', await $store->get('foo'));
    }

    public async function testStoreItemProperlyStoresValues(): Awaitable<void> {
        $files = new CacheFileStoreTestFilesystem();
        $store = new FileStore(
            $files,
            self::DIR,
            null,
            new Clock('UTC', 1111111101),
        );
        $contents = '1111111111'.\serialize('Hello World');
        $result = await $store->put('foo', 'Hello World', 10);
        self::assertTrue($result);
        self::assertSame(
            vec[tuple(self::cachePath('foo'), $contents, true)],
            $files->puts,
        );
    }

    public async function testPutPadsShortTimestampsToTenDigits(
    ): Awaitable<void> {
        $files = new CacheFileStoreTestFilesystem();
        $store =
            new FileStore($files, self::DIR, null, new Clock('UTC', 990464400));
        $contents = '0990464403'.\serialize('Hello World');
        $result = await $store->put('foo', 'Hello World', 3);
        self::assertTrue($result);
        self::assertSame(
            vec[tuple(self::cachePath('foo'), $contents, true)],
            $files->puts,
        );
    }

    public async function testGetPayloadReadsZeroPaddedTimestampsCorrectly(
    ): Awaitable<void> {
        $store = new FileStore(
            new Filesystem(),
            $this->tempDir,
            null,
            new Clock('UTC', 990464400),
        );
        $path = $store->path('foo');
        (new Filesystem())->makeDirectory(\dirname($path), 0777, true, true);
        \file_put_contents($path, '0990464403'.\serialize('Hello World'));

        self::assertSame('Hello World', await $store->get('foo'));
    }

    public async function testTouchExtendsTtl(): Awaitable<void> {
        $now = \time();
        $files = new CacheFileStoreTestFilesystem();
        $store = new FileStore($files, self::DIR, null, new Clock('UTC', $now));

        $key = 'foo';
        $content = 'Hello World';
        $ttl = 60;
        $path = self::cachePath($key);
        $files->contents[$path] = (string)($now + 30).\serialize($content);

        self::assertTrue(await $store->touch($key, $ttl));
        self::assertSame(
            vec[tuple($path, (string)($now + $ttl).\serialize($content), true)],
            $files->puts,
        );
    }

    public async function testStoreItemProperlySetsPermissions(
    ): Awaitable<void> {
        $files = new CacheFileStoreTestFilesystem();
        $store = new FileStore($files, self::DIR, 0644);
        $path = self::cachePath('foo');
        $files->existsDefault = true;
        $files->chmodResults[$path] = vec['0600', '0644'];

        self::assertTrue(await $store->put('foo', 'foo', 10));
        self::assertTrue(await $store->put('foo', 'bar', 10));
        self::assertTrue(await $store->put('foo', 'baz', 10));

        self::assertCount(3, $files->puts);
        self::assertSame(
            vec[
                tuple($path, null),
                tuple($path, 0644),
                tuple($path, null),
                tuple($path, null),
            ],
            $files->chmods,
        );
    }

    public async function testStoreItemDirectoryProperlySetsPermissions(
    ): Awaitable<void> {
        $files = new CacheFileStoreTestFilesystem();
        $store = new FileStore($files, self::DIR, 0606);
        $hash = (\hash('sha1', 'foo') as string);
        $cacheParentDir = self::DIR.'/'.Str\slice($hash, 0, 2);
        $cacheDir = self::DIR.'/'.self::cacheDir($hash);
        $path = $cacheDir.'/'.$hash;
        $files->chmodResults[$path] = vec['0606'];
        $files->chmodResults[$cacheParentDir] = vec['0600'];
        $files->chmodResults[$cacheDir] = vec['0600'];

        $result = await $store->put('foo', 'foo', 10);
        self::assertTrue($result);

        self::assertSame(
            vec[tuple($cacheDir, 0777, true, true)],
            $files->madeDirectories,
        );
        self::assertSame(
            vec[
                tuple($cacheDir, null),
                tuple($cacheDir, 0606),
                tuple($cacheParentDir, null),
                tuple($cacheParentDir, 0606),
                tuple($path, null),
            ],
            $files->chmods,
        );
    }

    public async function testForeversAreStoredWithHighTimestamp(
    ): Awaitable<void> {
        $files = new CacheFileStoreTestFilesystem();
        $contents = '9999999999'.\serialize('Hello World');
        $store = new FileStore($files, self::DIR);
        $result = await $store->forever('foo', 'Hello World');
        self::assertTrue($result);
        self::assertSame(
            vec[tuple(self::cachePath('foo'), $contents, true)],
            $files->puts,
        );
    }

    public async function testForeversAreNotRemovedOnIncrement(
    ): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $store = new FileStore(new Filesystem(), $this->tempDir, null, $clock);
        await $store->forever('foo', 1);
        await $store->increment('foo');

        $clock->advance(100 * 366 * 86400);

        self::assertSame(2, await $store->get('foo'));
    }

    public async function testIncrementExpiredKeys(): Awaitable<void> {
        $now = \time();
        $filePath = self::cachePath('foo');
        $files = new CacheFileStoreTestFilesystem();
        $files->contents[$filePath] = (string)($now - 10).\serialize(77);
        $valueAfterIncrement = '9999999999'.\serialize(3);
        $store = new FileStore($files, self::DIR, null, new Clock('UTC', $now));

        await $store->increment('foo', 3);

        self::assertSame(vec[$filePath], $files->gets);
        self::assertSame(
            vec[tuple($filePath, $valueAfterIncrement, true)],
            $files->puts,
        );
    }

    public async function testIncrementCanAtomicallyJump(): Awaitable<void> {
        $filePath = self::cachePath('foo');
        $files = new CacheFileStoreTestFilesystem();
        $files->contents[$filePath] = '9999999999'.\serialize(1);
        $valueAfterIncrement = '9999999999'.\serialize(4);
        $store = new FileStore($files, self::DIR);

        $result = await $store->increment('foo', 3);
        self::assertEquals(4, $result);
        self::assertSame(vec[$filePath], $files->gets);
        self::assertSame(
            vec[tuple($filePath, $valueAfterIncrement, true)],
            $files->puts,
        );
    }

    public async function testDecrementCanAtomicallyJump(): Awaitable<void> {
        $filePath = self::cachePath('foo');
        $files = new CacheFileStoreTestFilesystem();
        $files->contents[$filePath] = '9999999999'.\serialize(2);
        $valueAfterIncrement = '9999999999'.\serialize(0);
        $store = new FileStore($files, self::DIR);

        $result = await $store->decrement('foo', 2);
        self::assertEquals(0, $result);
        self::assertSame(
            vec[tuple($filePath, $valueAfterIncrement, true)],
            $files->puts,
        );
    }

    public async function testIncrementNonNumericValues(): Awaitable<void> {
        $filePath = self::cachePath('foo');
        $files = new CacheFileStoreTestFilesystem();
        $files->contents[$filePath] = '1999999909'.\serialize('foo');
        $valueAfterIncrement = '1999999909'.\serialize(1);
        $store = new FileStore(
            $files,
            self::DIR,
            null,
            new Clock('UTC', 1000000000),
        );
        $result = await $store->increment('foo');

        self::assertEquals(1, $result);
        self::assertSame(
            vec[tuple($filePath, $valueAfterIncrement, true)],
            $files->puts,
        );
    }

    public async function testIncrementNonExistentKeys(): Awaitable<void> {
        $filePath = self::cachePath('foo');
        $files = new CacheFileStoreTestFilesystem();
        $valueAfterIncrement = '9999999999'.\serialize(1);
        $store = new FileStore($files, self::DIR);
        // simulates a missing item in file store by the exception
        $result = await $store->increment('foo');
        self::assertTrue($result is int);
        self::assertEquals(1, $result);
        self::assertSame(vec[$filePath], $files->gets);
        self::assertSame(
            vec[tuple($filePath, $valueAfterIncrement, true)],
            $files->puts,
        );
    }

    public async function testIncrementDoesNotExtendCacheLife(
    ): Awaitable<void> {
        $now = \time();
        $files = new CacheFileStoreTestFilesystem();
        $expiration = $now + 50;
        $files->contents[self::cachePath('foo')] =
            (string)$expiration.\serialize(1);
        $valueAfterIncrement = (string)$expiration.\serialize(2);
        $store = new FileStore($files, self::DIR, null, new Clock('UTC', $now));

        await $store->increment('foo');

        self::assertSame(
            vec[tuple(self::cachePath('foo'), $valueAfterIncrement, true)],
            $files->puts,
        );
    }

    public async function testRemoveDeletesFileDoesntExist(): Awaitable<void> {
        $files = new CacheFileStoreTestFilesystem();
        $store = new FileStore($files, self::DIR);
        await $store->forget('foobull');
        self::assertSame(vec[self::cachePath('foobull')], $files->existsCalls);
        self::assertEmpty($files->deletes);
    }

    public async function testRemoveDeletesFile(): Awaitable<void> {
        $files = new Filesystem();
        $store = new FileStore($files, $this->tempDir);
        await $store->put('foobar', 'Hello Baby', 10);

        self::assertFileExists($store->path('foobar'));

        await $store->forget('foobar');

        self::assertFileDoesNotExist($store->path('foobar'));
    }

    public async function testFlushCleansDirectory(): Awaitable<void> {
        $files = new CacheFileStoreTestFilesystem();
        $files->isDirectoryResults[self::DIR] = true;
        $files->directoryListings[self::DIR] = vec['foo'];
        $files->deleteDirectoryResults['foo'] = true;

        $store = new FileStore($files, self::DIR);
        $result = await $store->flush();
        self::assertTrue($result);
        self::assertSame(vec['foo'], $files->deletedDirectories);
    }

    public async function testFlushFailsDirectoryClean(): Awaitable<void> {
        $files = new CacheFileStoreTestFilesystem();
        $files->isDirectoryResults[self::DIR] = true;
        $files->directoryListings[self::DIR] = vec['foo'];
        $files->deleteDirectoryResults['foo'] = false;

        $store = new FileStore($files, self::DIR);
        $result = await $store->flush();
        self::assertFalse($result);
    }

    public async function testFlushIgnoreNonExistingDirectory(
    ): Awaitable<void> {
        $files = new CacheFileStoreTestFilesystem();
        $files->isDirectoryResults[self::DIR.'--wrong'] = false;

        $store = new FileStore($files, self::DIR.'--wrong');
        $result = await $store->flush();
        self::assertFalse($result);
        self::assertEmpty($files->deletedDirectories);
    }

    public async function testFlushingLocksCleansDirectory(): Awaitable<void> {
        $lockDir = self::DIR.'/locks';
        $files = new CacheFileStoreTestFilesystem();
        $files->isDirectoryResults[$lockDir] = true;
        $files->directoryListings[$lockDir] = vec['foo'];
        $files->deleteDirectoryResults['foo'] = true;

        $store = new FileStore($files, self::DIR);
        $store->setLockDirectory($lockDir);
        $result = await $store->flushLocks();
        self::assertTrue($result);
        self::assertSame(vec['foo'], $files->deletedDirectories);
    }

    public async function testFlushingLocksFailsDirectoryClean(
    ): Awaitable<void> {
        $lockDir = self::DIR.'/locks';
        $files = new CacheFileStoreTestFilesystem();
        $files->isDirectoryResults[$lockDir] = true;
        $files->directoryListings[$lockDir] = vec['foo'];
        $files->deleteDirectoryResults['foo'] = false;

        $store = new FileStore($files, self::DIR);
        $store->setLockDirectory($lockDir);
        $result = await $store->flushLocks();
        self::assertFalse($result);
    }

    public async function testFlushingLocksIgnoreNonExistingDirectory(
    ): Awaitable<void> {
        $lockDir = self::DIR.'/locks';
        $files = new CacheFileStoreTestFilesystem();
        $files->isDirectoryResults[$lockDir] = false;

        $store = new FileStore($files, self::DIR);
        $store->setLockDirectory($lockDir);
        $result = await $store->flushLocks();
        self::assertFalse($result);
    }

    public function testHasSeparateLockStoreReturnsTrueWhenLockDirectoryDiffers(
    ): void {
        $store = new FileStore(new Filesystem(), $this->tempDir);
        $store->setLockDirectory('/locks');

        self::assertTrue($store->hasSeparateLockStore());
    }

    public function testHasSeparateLockStoreReturnsFalseWhenLockDirectoryIsSame(
    ): void {
        $store = new FileStore(new Filesystem(), $this->tempDir);
        $store->setLockDirectory($this->tempDir);

        self::assertFalse($store->hasSeparateLockStore());
    }

    public function testHasSeparateLockStoreReturnsFalseWhenLockDirectoryIsNull(
    ): void {
        $store = new FileStore(new Filesystem(), $this->tempDir);
        $store->setLockDirectory(null);

        self::assertFalse($store->hasSeparateLockStore());
    }

    public async function testFlushLocksThrowsExceptionWhenLockDirectoryIsSame(
    ): Awaitable<void> {
        $store = new FileStore(new Filesystem(), $this->tempDir);
        $store->setLockDirectory($this->tempDir);

        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $store->flushLocks(),
        );
    }

    public async function testItHandlesForgettingNonFlexibleKeys(
    ): Awaitable<void> {
        $store = new FileStore(new Filesystem(), $this->tempDir);

        $key = \Illuminate\Support\Str::random();
        $path = $store->path($key);
        $flexiblePath = 'illuminate:cache:flexible:created:'.$key;

        await $store->put($key, 'value', 5);

        self::assertFileExists($path);
        self::assertFileDoesNotExist($flexiblePath);

        await $store->forget($key);

        self::assertFileDoesNotExist($path);
        self::assertFileDoesNotExist($flexiblePath);
    }

    private static function cacheDir(string $hash): string {
        return Str\slice($hash, 0, 2).'/'.Str\slice($hash, 2, 2);
    }

    private static function cachePath(string $key): string {
        $hash = (\hash('sha1', $key) as string);
        return self::DIR.'/'.self::cacheDir($hash).'/'.$hash;
    }
}

// Laravel's test mocks Filesystem; this subclass answers from fixtures and
// records the calls. A path with no get() fixture throws, as a missing
// file does; exists() answers $existsDefault for unlisted paths.
final class CacheFileStoreTestFilesystem extends Filesystem {
    public dict<string, string> $contents = dict[];
    public vec<string> $gets = vec[];
    public vec<(string, string, bool)> $puts = vec[];
    public bool $existsDefault = false;
    public vec<string> $existsCalls = vec[];
    public vec<string> $deletes = vec[];
    public vec<(string, int, bool, bool)> $madeDirectories = vec[];
    public dict<string, bool> $isDirectoryResults = dict[];
    public dict<string, vec<string>> $directoryListings = dict[];
    public dict<string, bool> $deleteDirectoryResults = dict[];
    public vec<string> $deletedDirectories = vec[];
    // Results of chmod($path) reads, in order; the last one repeats.
    public dict<string, vec<string>> $chmodResults = dict[];
    public vec<(string, ?int)> $chmods = vec[];

    <<__Override>>
    public function get(string $path, bool $_lock = false): string {
        $this->gets[] = $path;
        $contents = $this->contents[$path] ?? null;
        if ($contents is null) throw new \Exception('Missing '.$path);
        return $contents;
    }

    <<__Override>>
    public function put(
        string $path,
        string $contents,
        bool $lock = false,
    ): ?int {
        $this->puts[] = tuple($path, $contents, $lock);
        return Str\length($contents);
    }

    <<__Override>>
    public function exists(string $path): bool {
        $this->existsCalls[] = $path;
        return $this->existsDefault;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Overrides Filesystem::delete. */
    <<__Override>>
    public function delete(
        \Illuminate\Filesystem\FilesystemPaths $paths,
        string ...$_morePaths
    ): bool {
        invariant($paths is string, 'Unexpected delete arguments');
        $this->deletes[] = $paths;
        return true;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Overrides Filesystem::makeDirectory. */
    <<__Override>>
    public function makeDirectory(
        string $path,
        int $mode = 0755,
        bool $recursive = false,
        bool $force = false,
    ): bool {
        $this->madeDirectories[] = tuple($path, $mode, $recursive, $force);
        return true;
    }

    <<__Override>>
    public function isDirectory(string $directory): bool {
        invariant(
            C\contains_key($this->isDirectoryResults, $directory),
            'Unexpected isDirectory(%s)',
            $directory,
        );
        return $this->isDirectoryResults[$directory];
    }

    <<__Override>>
    public function directories(
        string $directory,
        \Illuminate\Filesystem\FilesystemDepth $_depth = 0,
    ): vec<string> {
        return $this->directoryListings[$directory] ?? vec[];
    }

    <<__Override>>
    public function deleteDirectory(
        string $directory,
        bool $_preserve = false,
    ): bool {
        $this->deletedDirectories[] = $directory;
        return $this->deleteDirectoryResults[$directory] ?? true;
    }

    <<__Override>>
    public function chmod(
        string $path,
        ?int $mode = null,
    ): FilesystemChmodResult {
        $this->chmods[] = tuple($path, $mode);
        if ($mode is nonnull) return true;
        $results = $this->chmodResults[$path] ?? vec[];
        invariant(!C\is_empty($results), 'Unexpected chmod(%s)', $path);
        if (C\count($results) > 1)
            $this->chmodResults[$path] = \HH\Lib\Vec\drop($results, 1);
        return $results[0];
    }
}

<<__EntryPoint>>
async function laravel_cache_cache_file_store_test(): Awaitable<void> {
    await (new CacheFileStoreTest())->run();
}
