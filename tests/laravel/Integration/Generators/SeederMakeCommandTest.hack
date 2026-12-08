namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/SeederMakeCommandTest.php.
 *
 * The seeder is a .hack file whose class extends the Seeder base by its
 * qualified name, and run() takes the seeding transaction.
 */
final class SeederMakeCommandTest extends TestCase {
    public async function testItCanGenerateSeederFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:seeder', vec['FooSeeder']),
        );

        $this->assertFileContains(
            vec[
                'namespace Database\Seeders;',
                'final class FooSeeder extends \Illuminate\Database\Seeder',
                'public async function run(\Hacklar\Transaction $tx): Awaitable<void>',
            ],
            'database/seeders/FooSeeder.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_seeder_make_command_test(
): Awaitable<void> {
    await (new SeederMakeCommandTest())->run();
}
