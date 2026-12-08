namespace Hacklar\Test\Laravel\Broadcasting;

use namespace HH\Lib\Vec;
use type Hacklar\HttpError;
use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Testing\FakeHttpClient;
use type HackCompat\Broadcasting\Pusher;
use type Illuminate\Broadcasting\Broadcasters\PusherBroadcaster;
use type Illuminate\Http\Request;

/**
 * Port of laravel/framework tests/Broadcasting/PusherBroadcasterTest.php.
 *
 * Hack differences:
 * - The Pusher SDK double is the HackCompat Pusher client over a
 *   FakeHttpClient: the auth tests check the real signed responses
 *   (whose channel_data is the JSON string the SDK returns) instead of a
 *   stubbed socket_auth/presence_auth reply, and the broadcast test reads
 *   the recorded trigger requests.
 * - Socket IDs must look like Pusher's (1234.1234); 'abcd.1234' is
 *   rejected before signing.
 * - The user's broadcast identifier is a string ('42').
 * - Access denied is Hacklar\HttpError(403), the counterpart of
 *   AccessDeniedHttpException.
 *
 * Nothing is left out; testAuthRejectsArrayChannelName posts the channel
 * name as a list.
 */
final class PusherBroadcasterTest extends TestCase {
    private FakeHttpClient $http;
    private PusherBroadcaster $broadcaster;

    public function __construct() {
        $this->http = self::client();
        $this->broadcaster = self::broadcaster($this->http);
    }

    <<__Override>>
    protected function setUp(): void {
        $this->http = self::client();
        $this->broadcaster = self::broadcaster($this->http);
    }

    public async function testAuthCallValidAuthenticationResponseWithPrivateChannelWhenCallbackReturnTrue(
    ): Awaitable<void> {
        $this->broadcaster->channel('test', async ($_, $_) ==> true);

        self::assertEquals(
            dict['auth' => 'abcd:'.self::sign('1234.1234:private-test')],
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

    public async function testAuthRejectsArrayChannelName(): Awaitable<void> {
        $request = Request::create('/', 'POST', dict[
            'channel_name' => vec['private-test'],
            'socket_id' => '1234.1234',
        ]);
        $request->setUserResolver(() ==> new BroadcastingUser());

        await self::assertDenied(() ==> $this->broadcaster->auth($request));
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
        $channelData =
            \json_encode(dict['user_id' => '42', 'user_info' => $returnData]);

        self::assertEquals(
            dict[
                'auth' =>
                    'abcd:'.self::sign('1234.1234:presence-test:'.$channelData),
                'channel_data' => $channelData,
            ],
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

    public async function testBroadcastTriggersEncryptedChannelsSeparately(
    ): Awaitable<void> {
        await $this->broadcaster->broadcast(
            vec['private-a', 'private-encrypted-c', 'b', 'private-encrypted-d'],
            'event',
            dict['foo' => 'bar'],
        );

        self::assertSame(
            vec[
                vec['private-a', 'b'],
                vec['private-encrypted-c'],
                vec['private-encrypted-d'],
            ],
            Vec\map(
                $this->http->sent(),
                $sent ==> {
                    $body = dict(
                        \json_decode(
                            $sent['body'] ?? '',
                            true,
                            512,
                            \JSON_FB_HACK_ARRAYS,
                        ) as dict<_, _>,
                    );
                    self::assertSame('event', $body['name'] ?? null);
                    self::assertSame('{"foo":"bar"}', $body['data'] ?? null);
                    return $body['channels'] ?? null;
                },
            ),
        );
    }

    public async function testValidAuthenticationResponseCallPusherSocketAuthMethodWithPrivateChannel(
    ): Awaitable<void> {
        $request = self::requestWithUserForChannel('private-test');

        self::assertEquals(
            dict['auth' => 'abcd:'.self::sign('1234.1234:private-test')],
            await $this->broadcaster
                ->validAuthenticationResponse($request, true),
        );
    }

    public async function testValidAuthenticationResponseCallPusherPresenceAuthMethodWithPresenceChannel(
    ): Awaitable<void> {
        $request = self::requestWithUserForChannel('presence-test');
        $channelData = \json_encode(
            dict['user_id' => '42', 'user_info' => vec[1, 2, 3, 4]],
        );

        self::assertEquals(
            dict[
                'auth' =>
                    'abcd:'.self::sign('1234.1234:presence-test:'.$channelData),
                'channel_data' => $channelData,
            ],
            await $this->broadcaster
                ->validAuthenticationResponse($request, vec[1, 2, 3, 4]),
        );
    }

    public async function testUserAuthenticationForPusher(): Awaitable<void> {
        $broadcaster = new PusherBroadcaster(new Pusher(
            '278d425bdf160c739803',
            '7ad3773142a6692b25b8',
            '1',
            shape(),
            $this->http,
        ));
        $broadcaster->resolveAuthenticatedUserUsing(
            async $_ ==> dict['id' => '12345'],
        );

        $response = await $broadcaster->resolveAuthenticatedUser(
            Request::create('/', 'GET', dict['socket_id' => '1234.1234']),
        );

        // The result is hard-coded from the Pusher docs
        // See: https://pusher.com/docs/channels/library_auth_reference/auth-signatures/#user-authentication
        self::assertSame(
            dict[
                'auth' =>
                    '278d425bdf160c739803:4708d583dada6a56435fb8bc611c77c359a31eebde13337c16ab43aa6de336ba',
                'user_data' => \json_encode(dict['id' => '12345']),
            ],
            $response,
        );
    }

    private static function client(): FakeHttpClient {
        return
            new FakeHttpClient($_ ==> shape('status' => 200, 'body' => '{}'));
    }

    private static function broadcaster(
        FakeHttpClient $http,
    ): PusherBroadcaster {
        return new PusherBroadcaster(
            new Pusher('abcd', 'secret', '1', shape(), $http),
        );
    }

    private static function sign(string $text): string {
        return \hash_hmac('sha256', $text, 'secret') as string;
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
        $request = Request::create('/', 'POST', dict[
            'channel_name' => $channel,
            'socket_id' => '1234.1234',
        ]);
        $request->setUserResolver(() ==> new BroadcastingUser());
        return $request;
    }

    private static function requestWithoutUserForChannel(
        string $channel,
    ): Request {
        return Request::create('/', 'POST', dict['channel_name' => $channel]);
    }
}

final class BroadcastingUser
    implements \HackCompat\Broadcasting\BroadcastIdentifiable {
    public function getAuthIdentifierForBroadcasting(): string {
        return '42';
    }
}

<<__EntryPoint>>
async function laravel_broadcasting_pusher_broadcaster_test(): Awaitable<void> {
    await (new PusherBroadcasterTest())->run();
}
