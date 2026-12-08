namespace Hacklar\Test\Laravel\Foundation\Console;

use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\IO\MemoryHandle;
use type Illuminate\Broadcasting\Broadcasters\NullBroadcaster;
use type Illuminate\Console\{Application, OutputStyle};
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Broadcasting\Broadcaster as BroadcasterContract;
use type Illuminate\Foundation\Application as FoundationApplication;
use type Illuminate\Foundation\Console\ChannelListCommand;

/**
 * Port of laravel/framework tests/Foundation/Console/ChannelListCommandTest.php.
 *
 * Hack differences:
 * - Laravel doubles the broadcaster with JMac\Testing\Double to return the
 *   channels from getChannels(); here a NullBroadcaster has the channels
 *   registered through channel(), and getChannels() returns them.
 * - The command runs on a console application with a scripted output,
 *   which stands in for Laravel's Artisan application and its output().
 */
final class ChannelListCommandTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
    }

    public async function testItDisplaysAnErrorWhenThereAreNoChannels(
    ): Awaitable<void> {
        $output = await self::call(dict[]);

        self::assertStringContainsString(
            "doesn't have any private broadcasting channels",
            $output,
        );
    }

    public async function testItListsRegisteredChannels(): Awaitable<void> {
        $output = await self::call(dict[
            'orders.{order}' => async ($_user, $_parameters) ==> true,
        ]);

        self::assertStringContainsString('orders.{order}', $output);
        self::assertStringContainsString(
            'Showing [1] private channels',
            $output,
        );
    }

    // Run channel:list against an application whose broadcaster has the
    // given channels, and return its output.
    private static async function call(
        dict<string, \Illuminate\Broadcasting\Broadcasters\ChannelAuthorizer>
            $channels,
    ): Awaitable<string> {
        $laravel = new FoundationApplication(__DIR__);

        $broadcaster = new NullBroadcaster();
        foreach ($channels as $name => $callback) {
            $broadcaster->channel($name, $callback);
        }

        $laravel->instance<BroadcasterContract>($broadcaster);

        $artisan = new Application();
        (new ChannelListCommand($laravel))->register($artisan);

        $output = new MemoryHandle();
        await $artisan->run(
            vec['channel:list'],
            OutputStyle::scripted(new MemoryHandle(), $output, $output, false),
        );

        return $output->getBuffer();
    }
}

<<__EntryPoint>>
async function laravel_foundation_console_channel_list_command_test(
): Awaitable<void> {
    await (new ChannelListCommandTest())->run();
}
