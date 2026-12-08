namespace Hacklar\Test\Laravel\Integration\Console;

use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application;

/**
 * The application the env:encrypt and env:decrypt ports run against, in
 * place of upstream's Testbench application with an ArrayFilesystem
 * swapped in through File::swap(): each test gets a fresh application over
 * its own temporary base directory, which tearDown() deletes. The commands
 * use the real Filesystem, so the ports check the files on disk where
 * upstream checks the fake's writes and deletes.
 */
abstract class EnvironmentCommandTestCase
    extends \Illuminate\Foundation\Testing\TestCase {
    protected Filesystem $files;
    private ?string $root = null;

    public function __construct() {
        $this->files = new Filesystem();
    }

    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $root = \sys_get_temp_dir().
            '/hacklar-env-command-'.
            \bin2hex(\random_bytes(6));
        $this->files->ensureDirectoryExists($root);
        $this->root = $root;
        return new Application($root);
    }

    <<__Override>>
    protected function tearDown(): void {
        $root = $this->root;
        if ($root is nonnull) $this->files->deleteDirectory($root);
        $this->root = null;
    }

    // The path within the temporary base directory, as Laravel's
    // base_path().
    final protected function basePath(string $path = ''): string {
        return ($this->root as nonnull).($path !== '' ? '/'.$path : '');
    }

    // Write a file under the base directory, dated in the past so that
    // assertNotWritten() can tell whether the command rewrote it.
    final protected function putFile(string $path, string $contents): void {
        $file = $this->basePath($path);
        $this->files->put($file, $contents);
        \touch($file, \time() - 3600);
        \clearstatcache();
    }

    final protected function contents(string $path): string {
        return $this->files->get($this->basePath($path));
    }

    // Upstream's assertSame([], $filesystem->writes) for one file: a
    // missing file was not created, and a seeded one keeps its contents
    // and modification time.
    final protected function assertNotWritten(
        string $path,
        ?string $contents = null,
    ): void {
        $file = $this->basePath($path);
        \clearstatcache();
        if ($contents is null) {
            self::assertFileDoesNotExist($file);
            return;
        }
        self::assertSame($contents, $this->files->get($file));
        self::assertLessThan(\time() - 1800, (int)\filemtime($file));
    }
}
