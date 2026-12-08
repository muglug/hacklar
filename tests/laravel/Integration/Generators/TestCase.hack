namespace Hacklar\Test\Laravel\Integration\Generators;

use type Illuminate\Container\Container;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Console\Kernel;

/**
 * Port of laravel/framework tests/Integration/Generators/TestCase.php and
 * Orchestra Testbench's InteractsWithPublishedFiles.
 *
 * Each test gets a fresh application over a temporary base path, so the
 * published-file cleanup lists are not needed: tearDown() deletes the
 * whole directory. artisan() runs the command through the console kernel
 * and returns its exit code in place of a PendingCommand; output() is the
 * command's output. Generated files end in .hack. The base path has the
 * skeleton's app/Models directory, as Testbench's does.
 * pendingArtisan() is Laravel's artisan() PendingCommand, for the tests
 * that answer prompts; assertMigrationFileContains() reads the migration
 * whose name ends with the given suffix (.hack here).
 */
abstract class TestCase extends \Hacklar\Test\Laravel\TestCase {
    private ?string $root = null;
    private ?Application $application = null;
    protected Filesystem $files;

    public function __construct() {
        $this->files = new Filesystem();
    }

    <<__Override>>
    protected function setUp(): void {
        $root = \sys_get_temp_dir().
            '/hacklar-generators-'.
            \bin2hex(\random_bytes(6));
        // The skeleton's app/Models, which qualifyModel() looks for.
        $this->files->ensureDirectoryExists($root.'/app/Models');
        $this->root = $root;
        $this->application = Application::configure($root)
            ->withServices($services ==> $this->registerServices($services))
            ->create();
    }

    <<__Override>>
    protected function tearDown(): void {
        $root = $this->root;
        if ($root is nonnull) $this->files->deleteDirectory($root);
        $this->root = null;
        $this->application = null;
    }

    // Services the test binds before the console application is built.
    protected function registerServices(Container $_services): void {}

    final protected function app(): Application {
        return $this->application as nonnull;
    }

    // The application's app path, as Laravel's app_path().
    final protected function appPath(string $path = ''): string {
        return $this->app()->path($path);
    }

    final protected async function artisan(
        string $command,
        vec<string> $parameters = vec[],
    ): Awaitable<int> {
        return await $this->app()
            ->service<Kernel>()
            ->call($command, $parameters);
    }

    final protected function output(): string {
        return $this->app()->service<Kernel>()->output();
    }

    final protected function assertFileContains(
        vec<string> $contains,
        string $file,
    ): void {
        $this->assertFilenameExists($file);
        $haystack = $this->files->get($this->app()->basePath($file));
        foreach ($contains as $needle)
            self::assertStringContainsString($needle, $haystack);
    }

    final protected function assertFileNotContains(
        vec<string> $contains,
        string $file,
    ): void {
        $this->assertFilenameExists($file);
        $haystack = $this->files->get($this->app()->basePath($file));
        foreach ($contains as $needle)
            self::assertStringNotContainsString($needle, $haystack);
    }

    final protected function assertFilenameExists(string $file): void {
        self::assertFileExists($this->app()->basePath($file));
    }

    final protected function assertFilenameNotExists(string $file): void {
        self::assertFileDoesNotExist($this->app()->basePath($file));
    }

    // Laravel's artisan() with scripted answers: the pending command runs
    // when its run() is awaited.
    final protected function pendingArtisan(
        string $command,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        vec<string> $parameters = vec[],
    ): \Illuminate\Testing\PendingCommand {
        return new \Illuminate\Testing\PendingCommand(
            $this->app()->container(),
            $command,
            $parameters,
        );
    }

    final protected function assertMigrationFileContains(
        vec<string> $contains,
        string $file,
    ): void {
        $matches = $this->files
            ->glob($this->app()->databasePath('migrations/*'.$file));
        self::assertNotEmpty($matches);
        $haystack = $this->files->get(($matches as nonnull)[0]);
        foreach ($contains as $needle)
            self::assertStringContainsString($needle, $haystack);
    }
}
