namespace Hacklar\Test\Laravel\Integration\Generators;

use type Illuminate\Cache\Console\CacheTableCommand;

/**
 * Port of laravel/framework tests/Integration/Generators/CacheTableCommandTest.php.
 *
 * The migration is a manifest migration built with a Blueprint (see
 * MigrationGeneratorCommand), so the assertions look for the Blueprint
 * calls in place of the anonymous Migration class and Schema facade.
 * Added: the cache:table alias, and a second run failing because the
 * migration exists.
 */
final class CacheTableCommandTest extends MigrationGeneratorTestCase {
    <<__Override>>
    protected function command(
        \Illuminate\Filesystem\Filesystem $files,
        \Illuminate\Database\Migrations\MigrationCreator $creator,
        string $path,
    ): \Illuminate\Console\MigrationGeneratorCommand {
        return new CacheTableCommand($files, $creator, $path);
    }

    public async function testCreateMakesMigration(): Awaitable<void> {
        list($code, $output) = await $this->artisan('make:cache-table');
        self::assertSame(0, $code);
        self::assertStringContainsString(
            'Migration created successfully.',
            $output,
        );

        $this->assertMigrationFileContains(
            vec[
                'use type Illuminate\\Database\\Schema\\Blueprint;',
                'new Blueprint(Grammar::for($dialect), \'cache\', $table ==> {',
                'new Blueprint(Grammar::for($dialect), \'cache_locks\', $table ==> {',
                'new Blueprint(Grammar::for($dialect), \'cache\');',
                'new Blueprint(Grammar::for($dialect), \'cache_locks\');',
                '->dropIfExists();',
            ],
            'create_cache_table.hack',
        );
    }

    public async function testAliasAndExistingMigration(): Awaitable<void> {
        list($code, $_) = await $this->artisan('cache:table');
        self::assertSame(0, $code);
        list($code, $output) = await $this->artisan('make:cache-table');
        self::assertSame(1, $code);
        self::assertStringContainsString('Migration already exists.', $output);
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_cache_table_command_test(
): Awaitable<void> {
    await (new CacheTableCommandTest())->run();
}
