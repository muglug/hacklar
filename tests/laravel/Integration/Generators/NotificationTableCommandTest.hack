namespace Hacklar\Test\Laravel\Integration\Generators;

use type Illuminate\Notifications\Console\NotificationTableCommand;

/**
 * Port of laravel/framework tests/Integration/Generators/NotificationTableCommandTest.php.
 *
 * The migration is a manifest migration built with a Blueprint (see
 * MigrationGeneratorCommand), so the assertions look for the Blueprint
 * calls in place of the anonymous Migration class and Schema facade.
 * Added: the notifications:table alias, and a second run failing because the
 * migration exists.
 */
final class NotificationTableCommandTest extends MigrationGeneratorTestCase {
    <<__Override>>
    protected function command(
        \Illuminate\Filesystem\Filesystem $files,
        \Illuminate\Database\Migrations\MigrationCreator $creator,
        string $path,
    ): \Illuminate\Console\MigrationGeneratorCommand {
        return new NotificationTableCommand($files, $creator, $path);
    }

    public async function testCreateMakesMigration(): Awaitable<void> {
        list($code, $output) = await $this->artisan('make:notifications-table');
        self::assertSame(0, $code);
        self::assertStringContainsString(
            'Migration created successfully.',
            $output,
        );

        $this->assertMigrationFileContains(
            vec[
                'use type Illuminate\\Database\\Schema\\Blueprint;',
                'new Blueprint(Grammar::for($dialect), \'notifications\', $table ==> {',
                'new Blueprint(Grammar::for($dialect), \'notifications\');',
                '->dropIfExists();',
            ],
            'create_notifications_table.hack',
        );
    }

    public async function testAliasAndExistingMigration(): Awaitable<void> {
        list($code, $_) = await $this->artisan('notifications:table');
        self::assertSame(0, $code);
        list($code, $output) = await $this->artisan('make:notifications-table');
        self::assertSame(1, $code);
        self::assertStringContainsString('Migration already exists.', $output);
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_notification_table_command_test(
): Awaitable<void> {
    await (new NotificationTableCommandTest())->run();
}
