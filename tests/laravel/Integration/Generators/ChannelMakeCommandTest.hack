namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/ChannelMakeCommandTest.php.
 *
 * The channel imports the application's User model with use type, as
 * there is no Illuminate\Foundation\Auth\User fallback here, and its
 * join() takes the user and the channel parameters.
 */
final class ChannelMakeCommandTest extends TestCase {
    public async function testItCanGenerateChannelFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:channel', vec['FooChannel']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Broadcasting;',
                'use type App\Models\User;',
                'final class FooChannel',
            ],
            'app/Broadcasting/FooChannel.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_channel_make_command_test(
): Awaitable<void> {
    await (new ChannelMakeCommandTest())->run();
}
