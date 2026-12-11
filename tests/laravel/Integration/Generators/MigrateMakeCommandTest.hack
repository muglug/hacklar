namespace Hacklar\Test\Laravel\Integration\Generators;

use namespace HH\Lib\{Str, Vec};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\Console\Migrations\MigrateMakeCommand;
use type Illuminate\Database\Migrations\MigrationCreator;
use type Illuminate\Filesystem\Filesystem;
use function Hacklar\Test\Laravel\Database\run_artisan;

/**
 * Port of laravel/framework tests/Integration/Generators/MigrateMakeCommandTest.php.
 *
 * make:migration writes a manifest migration built with a Blueprint into a
 * temporary directory, so the assertions look for the Blueprint calls in
 * place of the anonymous Migration class and the Schema facade:
 * Schema::table('foos', ...) is a Blueprint over 'foos' with no create(),
 * Schema::create() is ->create() and Schema::dropIfExists() is
 * ->dropIfExists().
 */
final class MigrateMakeCommandTest extends \Hacklar\Test\Laravel\TestCase {
    private string $path = '';

    <<__Override>>
    protected function setUp(): void {
        $this->path = \sys_get_temp_dir().
            '/hacklar-migrate-make-'.
            \bin2hex(\random_bytes(6));
    }

    <<__Override>>
    protected function tearDown(): void {
        (new Filesystem())->deleteDirectory($this->path);
    }

    private async function artisan(vec<string> $arguments): Awaitable<int> {
        $artisan = new Artisan();
        (
            new MigrateMakeCommand(
                new MigrationCreator(new Filesystem()),
                $this->path,
            )
        )
            ->register($artisan);
        list($code, $_) = await run_artisan(
            $artisan,
            Vec\concat(vec['make:migration'], $arguments),
        );
        return $code;
    }

    private function assertMigrationFileContains(
        vec<string> $contains,
        string $suffix,
    ): string {
        $files = Vec\filter(
            (new Filesystem())->glob($this->path.'/*.hack'),
            $file ==> Str\ends_with($file, '_'.$suffix),
        );
        self::assertCount(1, $files);
        $haystack = (new Filesystem())->get($files[0]);
        foreach ($contains as $needle)
            self::assertStringContainsString($needle, $haystack);
        return $haystack;
    }

    public async function testItCanGenerateMigrationFile(): Awaitable<void> {
        self::assertSame(0, await $this->artisan(vec['AddBarToFoosTable']));

        $contents = $this->assertMigrationFileContains(
            vec[
                'use type Illuminate\\Database\\Schema\\Blueprint;',
                'new Blueprint(Grammar::for($dialect), \'foos\', $_table ==> {',
            ],
            'add_bar_to_foos_table.hack',
        );
        self::assertStringNotContainsString('->create()', $contents);
    }

    public async function testItCanGenerateMigrationFileWIthTableOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(vec['AddBarToFoosTable', '--table=foobar']),
        );

        $this->assertMigrationFileContains(
            vec[
                'use type Illuminate\\Database\\Schema\\Blueprint;',
                'new Blueprint(Grammar::for($dialect), \'foobar\', $_table ==> {',
            ],
            'add_bar_to_foos_table.hack',
        );
    }

    public async function testItCanGenerateMigrationFileUsingCreateKeyword(
    ): Awaitable<void> {
        self::assertSame(0, await $this->artisan(vec['CreateFoosTable']));

        $this->assertMigrationFileContains(
            vec[
                'use type Illuminate\\Database\\Schema\\Blueprint;',
                'new Blueprint(Grammar::for($dialect), \'foos\', $table ==> {',
                '$blueprint->create();',
                'new Blueprint(Grammar::for($dialect), \'foos\');',
                '$blueprint->dropIfExists();',
            ],
            'create_foos_table.hack',
        );
    }

    public async function testItCanGenerateMigrationFileUsingCreateOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(vec['FoosTable', '--create=foobar']),
        );

        $this->assertMigrationFileContains(
            vec[
                'use type Illuminate\\Database\\Schema\\Blueprint;',
                'new Blueprint(Grammar::for($dialect), \'foobar\', $table ==> {',
                '$blueprint->create();',
                'new Blueprint(Grammar::for($dialect), \'foobar\');',
                '$blueprint->dropIfExists();',
            ],
            'foos_table.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_migrate_make_command_test(
): Awaitable<void> {
    await (new MigrateMakeCommandTest())->run();
}
