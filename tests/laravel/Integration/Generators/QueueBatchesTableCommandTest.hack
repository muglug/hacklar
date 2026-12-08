namespace Hacklar\Test\Laravel\Integration\Generators;

use type Illuminate\Queue\Console\BatchesTableCommand;

/**
 * Port of laravel/framework tests/Integration/Generators/QueueBatchesTableCommandTest.php.
 *
 * The migration is a manifest migration built with a Blueprint (see
 * MigrationGeneratorCommand), so the assertions look for the Blueprint
 * calls in place of the anonymous Migration class and Schema facade.
 * Added: the queue:batches-table alias, and a second run failing because the
 * migration exists.
 */
final class QueueBatchesTableCommandTest extends MigrationGeneratorTestCase {
    <<__Override>>
    protected function command(
        \Illuminate\Filesystem\Filesystem $files,
        \Illuminate\Database\Migrations\MigrationCreator $creator,
        string $path,
    ): \Illuminate\Console\MigrationGeneratorCommand {
        return new BatchesTableCommand($files, $creator, $path);
    }

    public async function testCreateMakesMigration(): Awaitable<void> {
        list($code, $output) = await $this->artisan('make:queue-batches-table');
        self::assertSame(0, $code);
        self::assertStringContainsString(
            'Migration created successfully.',
            $output,
        );

        $this->assertMigrationFileContains(
            vec[
                'use type Illuminate\\Database\\Schema\\Blueprint;',
                'new Blueprint(Grammar::for($dialect), \'job_batches\', $table ==> {',
                'new Blueprint(Grammar::for($dialect), \'job_batches\');',
                '->dropIfExists();',
            ],
            'create_job_batches_table.hack',
        );
    }

    public async function testAliasAndExistingMigration(): Awaitable<void> {
        list($code, $_) = await $this->artisan('queue:batches-table');
        self::assertSame(0, $code);
        list($code, $output) = await $this->artisan('make:queue-batches-table');
        self::assertSame(1, $code);
        self::assertStringContainsString('Migration already exists.', $output);
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_queue_batches_table_command_test(
): Awaitable<void> {
    await (new QueueBatchesTableCommandTest())->run();
}
