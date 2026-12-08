namespace Hacklar\Test\Laravel\Integration\Generators;

use type Illuminate\Session\Console\SessionTableCommand;

/**
 * Port of laravel/framework tests/Integration/Generators/SessionTableCommandTest.php.
 *
 * The migration is a manifest migration built with a Blueprint (see
 * MigrationGeneratorCommand), so the assertions look for the Blueprint
 * calls in place of the anonymous Migration class and Schema facade.
 * Added: the session:table alias, and a second run failing because the
 * migration exists.
 */
final class SessionTableCommandTest extends MigrationGeneratorTestCase {
    <<__Override>>
    protected function command(
        \Illuminate\Filesystem\Filesystem $files,
        \Illuminate\Database\Migrations\MigrationCreator $creator,
        string $path,
    ): \Illuminate\Console\MigrationGeneratorCommand {
        return new SessionTableCommand($files, $creator, $path);
    }

    public async function testCreateMakesMigration(): Awaitable<void> {
        list($code, $output) = await $this->artisan('make:session-table');
        self::assertSame(0, $code);
        self::assertStringContainsString(
            'Migration created successfully.',
            $output,
        );

        $this->assertMigrationFileContains(
            vec[
                'use type Illuminate\\Database\\Schema\\Blueprint;',
                'new Blueprint(Grammar::for($dialect), \'sessions\', $table ==> {',
                'new Blueprint(Grammar::for($dialect), \'sessions\');',
                '->dropIfExists();',
            ],
            'create_sessions_table.hack',
        );
    }

    public async function testAliasAndExistingMigration(): Awaitable<void> {
        list($code, $_) = await $this->artisan('session:table');
        self::assertSame(0, $code);
        list($code, $output) = await $this->artisan('make:session-table');
        self::assertSame(1, $code);
        self::assertStringContainsString('Migration already exists.', $output);
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_session_table_command_test(
): Awaitable<void> {
    await (new SessionTableCommandTest())->run();
}
