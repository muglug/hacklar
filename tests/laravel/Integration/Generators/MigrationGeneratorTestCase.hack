namespace Hacklar\Test\Laravel\Integration\Generators;

use namespace HH\Lib\{IO, Vec};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\Migrations\MigrationCreator;
use type Illuminate\Filesystem\Filesystem;

/**
 * The make:*-table tests' base, in place of Testbench's
 * assertMigrationFileContains: each test registers the command on a
 * console over a temporary migration directory and checks the one
 * migration it writes. Commands are constructed directly, as the
 * application does not register them by class name.
 */
abstract class MigrationGeneratorTestCase
    extends \Hacklar\Test\Laravel\TestCase {
    protected string $path = '';
    protected Filesystem $files;

    public function __construct() {
        $this->files = new Filesystem();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->path = \sys_get_temp_dir().
            '/hacklar-table-commands-'.
            \bin2hex(\random_bytes(6));
    }

    <<__Override>>
    protected function tearDown(): void {
        $this->files->deleteDirectory($this->path);
    }

    // The command under test, writing into $path.
    abstract protected function command(
        Filesystem $files,
        MigrationCreator $creator,
        string $path,
    ): \Illuminate\Console\MigrationGeneratorCommand;

    // Runs the command by name and returns its exit code and output.
    final protected async function artisan(
        string $name,
    ): Awaitable<(int, string)> {
        $artisan = new Artisan();
        $this->command(
            $this->files,
            new MigrationCreator($this->files),
            $this->path,
        )
            ->register($artisan);
        $output = new IO\MemoryHandle();
        $errors = new IO\MemoryHandle();
        $code = await $artisan->run(
            vec[$name],
            \Illuminate\Console\OutputStyle::scripted(
                new IO\MemoryHandle(),
                $output,
                $errors,
                false,
            ),
        );
        return tuple($code, $output->getBuffer().$errors->getBuffer());
    }

    final protected function assertMigrationFileContains(
        vec<string> $contains,
        string $suffix,
    ): void {
        $files = Vec\filter(
            $this->files->glob($this->path.'/*.hack') ?? vec[],
            $file ==> \HH\Lib\Str\ends_with($file, '_'.$suffix),
        );
        self::assertCount(1, $files);
        $haystack = $this->files->get($files[0]);
        foreach ($contains as $needle)
            self::assertStringContainsString($needle, $haystack);
    }
}
