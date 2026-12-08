namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/EventMakeCommandTest.php.
 */
final class EventMakeCommandTest extends TestCase {
    public async function testItCanGenerateEventFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:event', vec['FooCreated']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Events;',
                'final class FooCreated',
            ],
            'app/Events/FooCreated.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_event_make_command_test(
): Awaitable<void> {
    await (new EventMakeCommandTest())->run();
}
