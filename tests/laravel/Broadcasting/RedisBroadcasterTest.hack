namespace Hacklar\Test\Laravel\Broadcasting;

use type Hacklar\HttpError;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Broadcasting\Broadcasters\RedisBroadcaster;
use type Illuminate\Http\Request;

/**
 * Port of laravel/framework tests/Broadcasting/RedisBroadcasterTest.php.
 *
 * Hack differences:
 * - Laravel's passthru double expects validAuthenticationResponse() to be
 *   called; here auth() returns that method's result, which the tests
 *   check. The broadcaster is built over an unconnected Redis client, as
 *   these tests do not publish.
 * - The Redis key prefix is a constructor argument instead of the
 *   database.redis.options.prefix config.
 * - The user's broadcast identifier is a string ('42').
 * - Access denied is Hacklar\HttpError(403).
 * Nothing is left out.
 */
final class RedisBroadcasterTest extends TestCase {
    private RedisBroadcaster $broadcaster;

    public function __construct() {
        $this->broadcaster = self::broadcaster();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->broadcaster = self::broadcaster();
    }

    public async function testAuthCallValidAuthenticationResponseWithPrivateChannelWhenCallbackReturnTrue(
    ): Awaitable<void> {
        $this->broadcaster->channel('test', async ($_, $_) ==> true);

        self::assertSame(
            \json_encode(true),
            await $this->broadcaster
                ->auth(self::requestWithUserForChannel('private-test')),
        );
    }

    public async function testAuthThrowAccessDeniedHttpExceptionWithPrivateChannelWhenCallbackReturnFalse(
    ): Awaitable<void> {
        $this->broadcaster->channel('test', async ($_, $_) ==> false);

        await self::assertDenied(
            () ==> $this->broadcaster
                ->auth(self::requestWithUserForChannel('private-test')),
        );
    }

    public async function testAuthThrowAccessDeniedHttpExceptionWithPrivateChannelWhenRequestUserNotFound(
    ): Awaitable<void> {
        $this->broadcaster->channel('test', async ($_, $_) ==> true);

        await self::assertDenied(
            () ==> $this->broadcaster
                ->auth(self::requestWithoutUserForChannel('private-test')),
        );
    }

    public async function testAuthCallValidAuthenticationResponseWithPresenceChannelWhenCallbackReturnAnArray(
    ): Awaitable<void> {
        $returnData = vec[1, 2, 3, 4];
        $this->broadcaster->channel('test', async ($_, $_) ==> $returnData);

        self::assertSame(
            \json_encode(dict[
                'channel_data' => dict[
                    'user_id' => '42',
                    'user_info' => $returnData,
                ],
            ]),
            await $this->broadcaster
                ->auth(self::requestWithUserForChannel('presence-test')),
        );
    }

    public async function testAuthThrowAccessDeniedHttpExceptionWithPresenceChannelWhenCallbackReturnNull(
    ): Awaitable<void> {
        $this->broadcaster->channel('test', async ($_, $_) ==> null);

        await self::assertDenied(
            () ==> $this->broadcaster
                ->auth(self::requestWithUserForChannel('presence-test')),
        );
    }

    public async function testAuthThrowAccessDeniedHttpExceptionWithPresenceChannelWhenRequestUserNotFound(
    ): Awaitable<void> {
        $this->broadcaster->channel('test', async ($_, $_) ==> vec[1, 2, 3, 4]);

        await self::assertDenied(
            () ==> $this->broadcaster
                ->auth(self::requestWithoutUserForChannel('presence-test')),
        );
    }

    public async function testValidAuthenticationResponseWithPrivateChannel(
    ): Awaitable<void> {
        $request = self::requestWithUserForChannel('private-test');

        self::assertEquals(
            \json_encode(true),
            await $this->broadcaster
                ->validAuthenticationResponse($request, true),
        );
    }

    public async function testValidAuthenticationResponseWithPresenceChannel(
    ): Awaitable<void> {
        $request = self::requestWithUserForChannel('presence-test');

        self::assertEquals(
            \json_encode(dict[
                'channel_data' => dict[
                    'user_id' => '42',
                    'user_info' => dict['a' => 'b', 'c' => 'd'],
                ],
            ]),
            await $this->broadcaster->validAuthenticationResponse(
                $request,
                dict['a' => 'b', 'c' => 'd'],
            ),
        );
    }

    private static function broadcaster(): RedisBroadcaster {
        return new RedisBroadcaster(
            new \Illuminate\Redis\RedisManager(
                new \Illuminate\Redis\Connections\Connection(
                    '127.0.0.1',
                    6379,
                    '',
                    '',
                    0,
                    '',
                ),
            ),
            null,
            'laravel_database_',
        );
    }

    private static async function assertDenied(
        (function(): Awaitable<mixed>) $callback,
    ): Awaitable<void> {
        try {
            await $callback();
        } catch (HttpError $error) {
            self::assertSame(403, $error->status);
            return;
        }
        self::fail('Failed asserting that access was denied.');
    }

    private static function requestWithUserForChannel(
        string $channel,
    ): Request {
        $request =
            Request::create('/', 'POST', dict['channel_name' => $channel]);
        $request->setUserResolver(() ==> new BroadcastingUser());
        return $request;
    }

    private static function requestWithoutUserForChannel(
        string $channel,
    ): Request {
        return Request::create('/', 'POST', dict['channel_name' => $channel]);
    }
}

<<__EntryPoint>>
async function laravel_broadcasting_redis_broadcaster_test(): Awaitable<void> {
    await (new RedisBroadcasterTest())->run();
}
