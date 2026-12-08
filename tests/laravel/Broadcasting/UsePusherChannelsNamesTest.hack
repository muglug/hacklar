namespace Hacklar\Test\Laravel\Broadcasting;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Broadcasting\Broadcasters\Broadcaster;
use type Illuminate\Http\Request;

/**
 * Port of laravel/framework tests/Broadcasting/UsePusherChannelsNamesTest.php.
 * Nothing is left out; testChannelNamePatternMatching asserts false where
 * Laravel compares preg_match's 0.
 */
final class UsePusherChannelsNamesTest extends TestCase {
    <<DataProvider('channelsProvider')>>
    public function testChannelNameNormalization(
        string $requestChannelName,
        string $normalizedName,
        bool $_guarded,
    ): void {
        $broadcaster = new FakeBroadcasterUsingPusherChannelsNames();

        self::assertSame(
            $normalizedName,
            $broadcaster->normalizeChannelName($requestChannelName),
        );
    }

    public function testChannelNameNormalizationSpecialCase(): void {
        $broadcaster = new FakeBroadcasterUsingPusherChannelsNames();

        self::assertSame(
            'private-123',
            $broadcaster->normalizeChannelName('private-encrypted-private-123'),
        );
    }

    public function testChannelNamePatternMatching(): void {
        $broadcaster = new FakeBroadcasterUsingPusherChannelsNames();

        self::assertFalse(
            $broadcaster->testChannelNameMatchesPattern(
                'TestChannel',
                'Test.{id}',
            ),
        );
    }

    <<DataProvider('channelsProvider')>>
    public function testIsGuardedChannel(
        string $requestChannelName,
        string $_normalizedName,
        bool $guarded,
    ): void {
        $broadcaster = new FakeBroadcasterUsingPusherChannelsNames();

        self::assertSame(
            $guarded,
            $broadcaster->isGuardedChannel($requestChannelName),
        );
    }

    public function channelsProvider(): vec<(string, string, bool)> {
        $prefixesInfos = vec[
            tuple('private-', true),
            tuple('private-encrypted-', true),
            tuple('presence-', true),
            tuple('', false),
        ];
        $channels = vec[
            'test',
            'test-channel',
            'test-private-channel',
            'test-presence-channel',
            'abcd.efgh',
            'abcd.efgh.ijkl',
            'test.{param}',
            'test-{param}',
            '{a}.{b}',
            '{a}-{b}',
            '{a}-{b}.{c}',
        ];
        $tests = vec[];
        foreach ($prefixesInfos as list($prefix, $guarded)) {
            foreach ($channels as $channel) {
                $tests[] = tuple($prefix.$channel, $channel, $guarded);
            }
        }
        $tests[] = tuple('private-private-test', 'private-test', true);
        $tests[] = tuple('private-presence-test', 'presence-test', true);
        $tests[] = tuple('presence-private-test', 'private-test', true);
        $tests[] = tuple('presence-presence-test', 'presence-test', true);
        $tests[] = tuple('public-test', 'public-test', false);
        return $tests;
    }
}

final class FakeBroadcasterUsingPusherChannelsNames extends Broadcaster {
    use \Illuminate\Broadcasting\Broadcasters\UsePusherChannelConventions;

    public async function auth(Request $_request): Awaitable<mixed> {
        return null;
    }

    public async function validAuthenticationResponse(
        Request $_request,
        mixed $_result,
    ): Awaitable<mixed> {
        return null;
    }

    public async function broadcast(
        vec<string> $_channels,
        string $_event,
        dict<string, mixed> $_payload = dict[],
    ): Awaitable<void> {}

    public function testChannelNameMatchesPattern(
        string $channel,
        string $pattern,
    ): bool {
        return $this->channelNameMatchesPattern($channel, $pattern);
    }
}

<<__EntryPoint>>
async function laravel_broadcasting_use_pusher_channels_names_test(
): Awaitable<void> {
    await (new UsePusherChannelsNamesTest())->run();
}
