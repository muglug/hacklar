namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/SessionTableCommandTest.php.
 *
 * The command runs by name, as commands are registered by name here.
 * Migrations are Hack files of up and down functions returning SQL built
 * by a Blueprint, so the assertions check those in place of the PHP
 * anonymous migration class.
 */
final class SessionTableCommandTest extends TestCase {
    public async function testCreateMakesMigration(): Awaitable<void> {
        self::assertSame(0, await $this->artisan('make:session-table'));

        $this->assertMigrationFileContains(
            vec[
                'use type Illuminate\Database\Schema\Blueprint;',
                "'sessions',",
                '$blueprint->create();',
                '$blueprint->dropIfExists();',
            ],
            'create_sessions_table.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_session_table_command_test(
): Awaitable<void> {
    await (new SessionTableCommandTest())->run();
}
