namespace Hacklar\Test\Laravel\Integration\Filesystem;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Filesystem\Filesystem;

/**
 * Port of laravel/framework tests/Integration/Filesystem/FilesystemTest.php.
 *
 * Hack differences: the File facade is a Filesystem instance and the
 * storage path a fresh temporary directory; the stub image is a small
 * generated file. The other process that deletes the file is a shell rm.
 * testSharedGetReadsEntireStreamEvenWhenReadIsPartial reads a real 10 KiB
 * file, as HHVM has no userland stream wrappers to cap each read at 8 KiB.
 */
final class FilesystemTest extends TestCase {
    private Filesystem $files;
    private string $directory = '';
    private string $stubFile = '';

    public function __construct() {
        $this->files = new Filesystem();
    }

    <<__Override>>
    public function setUp(): void {
        $this->files = new Filesystem();
        $this->directory =
            \sys_get_temp_dir().'/hl-fs-'.\bin2hex(\random_bytes(6));
        $this->files->makeDirectory($this->directory.'/app/public', 0755, true);
        $this->stubFile = $this->directory.'/app/public/StardewTaylor.png';
        $this->files->put($this->stubFile, "\x89PNG\r\n\x1a\n");
    }

    <<__Override>>
    public function tearDown(): void {
        $this->files->deleteDirectory($this->directory);
    }

    public function testItCanDeleteViaFilesystemShouldUpdatesFileExists(
    ): void {
        self::assertTrue($this->files->exists($this->stubFile));
        self::assertTrue($this->files->isFile($this->stubFile));
        $this->files->delete($this->stubFile);
        self::assertFalse($this->files->exists($this->stubFile));
    }

    public function testItCanDeleteViaFilesystemRequiresManualClearStatCacheOnFileExistsFromDifferentProcess(
    ): void {
        self::assertTrue($this->files->exists($this->stubFile));
        self::assertTrue($this->files->isFile($this->stubFile));
        \shell_exec('rm '.\escapeshellarg($this->stubFile));
        \clearstatcache();
        self::assertFalse($this->files->exists($this->stubFile));
    }

    public function testItCanDeleteViaFilesystemShouldUpdatesIsFile(): void {
        self::assertTrue($this->files->exists($this->stubFile));
        self::assertTrue($this->files->isFile($this->stubFile));
        $this->files->delete($this->stubFile);
        self::assertFalse($this->files->isFile($this->stubFile));
    }

    public function testItCanDeleteViaFilesystemRequiresManualClearStatCacheOnIsFileFromDifferentProcess(
    ): void {
        self::assertTrue($this->files->exists($this->stubFile));
        self::assertTrue($this->files->isFile($this->stubFile));
        \shell_exec('rm '.\escapeshellarg($this->stubFile));
        \clearstatcache();
        self::assertFalse($this->files->isFile($this->stubFile));
    }

    public function testItCanDeleteDirectoryViaFilesystem(): void {
        $directory = $this->directory.'/app/public/testdir';
        if (!$this->files->exists($directory))
            $this->files->makeDirectory($directory);
        self::assertTrue($this->files->exists($directory));
        $this->files->deleteDirectory($directory);
        self::assertFalse($this->files->exists($directory));
    }

    public function testSharedGetReadsEntireStreamEvenWhenReadIsPartial(
    ): void {
        $payload = \HH\Lib\Str\repeat('a', 10 * 1024);
        $path = $this->directory.'/partial.txt';
        $this->files->put($path, $payload);

        $contents = $this->files->sharedGet($path);

        self::assertSame(
            \HH\Lib\Str\length($payload),
            \HH\Lib\Str\length($contents),
        );
        self::assertSame($payload, $contents);
    }
}

<<__EntryPoint>>
async function laravel_integration_filesystem_filesystem_test(
): Awaitable<void> {
    await (new FilesystemTest())->run();
}
