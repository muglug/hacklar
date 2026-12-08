namespace Hacklar\Test\Laravel\Integration\Generators;

use type Illuminate\Queue\Console\TableCommand;

/**
 * Port of laravel/framework tests/Integration/Generators/QueueTableCommandTest.php.
 *
 * The migration is a manifest migration built with a Blueprint (see
 * MigrationGeneratorCommand), so the assertions look for the Blueprint
 * calls in place of the anonymous Migration class and Schema facade.
 * Added: the queue:table alias, and a second run failing because the
 * migration exists.
 */
final class QueueTableCommandTest extends MigrationGeneratorTestCase {
    <<__Override>>
    protected function command(
        \Illuminate\Filesystem\Filesystem $files,
        \Illuminate\Database\Migrations\MigrationCreator $creator,
        string $path,
    ): \Illuminate\Console\MigrationGeneratorCommand {
        return new TableCommand($files, $creator, $path);
    }

    public async function testCreateMakesMigration(): Awaitable<void> {
        list($code, $output) = await $this->artisan('make:queue-table');
        self::assertSame(0, $code);
        self::assertStringContainsString(
            'Migration created successfully.',
            $output,
        );

        $this->assertMigrationFileContains(
            vec[
                'use type Illuminate\\Database\\Schema\\Blueprint;',
                'new Blueprint(Grammar::for($dialect), \'jobs\', $table ==> {',
                'new Blueprint(Grammar::for($dialect), \'jobs\');',
                '->dropIfExists();',
            ],
            'create_jobs_table.hack',
        );
    }

    public async function testAliasAndExistingMigration(): Awaitable<void> {
        list($code, $_) = await $this->artisan('queue:table');
        self::assertSame(0, $code);
        list($code, $output) = await $this->artisan('make:queue-table');
        self::assertSame(1, $code);
        self::assertStringContainsString('Migration already exists.', $output);
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_queue_table_command_test(
): Awaitable<void> {
    await (new QueueTableCommandTest())->run();
}
