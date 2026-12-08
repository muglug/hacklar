namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/NotificationTableCommandTest.php.
 *
 * The command runs by name, as commands are registered by name here.
 * Migrations are Hack files of up and down functions returning SQL built
 * by a Blueprint, so the assertions check those in place of the PHP
 * anonymous migration class.
 */
final class NotificationTableCommandTest extends TestCase {
    public async function testCreateMakesMigration(): Awaitable<void> {
        self::assertSame(0, await $this->artisan('make:notifications-table'));

        $this->assertMigrationFileContains(
            vec[
                'use type Illuminate\Database\Schema\Blueprint;',
                "'notifications',",
                '$blueprint->create();',
                '$blueprint->dropIfExists();',
            ],
            'create_notifications_table.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_notification_table_command_test(
): Awaitable<void> {
    await (new NotificationTableCommandTest())->run();
}
