namespace Hacklar\Test\Laravel\Broadcasting;

use type Hacklar\HttpError;
use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Testing\FakeHttpClient;
use type HackCompat\Broadcasting\Ably;
use type Illuminate\Broadcasting\BroadcastException;
use type Illuminate\Broadcasting\Broadcasters\AblyBroadcaster;
use type Illuminate\Http\Request;

/**
 * Port of laravel/framework tests/Broadcasting/AblyBroadcasterTest.php.
 *
 * Hack differences:
 * - The Ably SDK double is the HackCompat Ably client over a
 *   FakeHttpClient. Where upstream expects validAuthenticationResponse()
 *   to be called, the tests check the signed response it returns.
 * - The user's broadcast identifier is a string ('42').
 * - Access denied is Hacklar\HttpError(403), the counterpart of
 *   AccessDeniedHttpException.
 * - Hack-only cases cover broadcast(): the channel prefixes, the socket
 *   as the connection key, and API errors as BroadcastException.
 *
 * Nothing is left out.
 */
<<__Sealed(Ably2BroadcasterTest::class)>>
class AblyBroadcasterTest extends TestCase {
    protected FakeHttpClient $http;
    protected AblyBroadcaster $broadcaster;

    public function __construct() {
        $this->http = self::client(200);
        $this->broadcaster = new AblyBroadcaster(new Ably('abcd:efgh'));
    }

    <<__Override>>
    protected function setUp(): void {
        $this->http = self::client(200);
        $this->broadcaster =
            $this->makeBroadcaster(new Ably('abcd:efgh', shape(), $this->http));
    }

    // The broadcaster under test.
    protected function makeBroadcaster(Ably $ably): AblyBroadcaster {
        return new AblyBroadcaster($ably);
    }

    public async function testAuthCallValidAuthenticationResponseWithPrivateChannelWhenCallbackReturnTrue(
    ): Awaitable<void> {
        $this->broadcaster->channel('test', async ($_, $_) ==> true);

        self::assertEquals(
            dict['auth' => 'abcd:'.self::sign('abcd.1234:private-test')],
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
        $channelData =
            \json_encode(dict['user_id' => '42', 'user_info' => $returnData]);

        self::assertEquals(
            dict[
                'auth' =>
                    'abcd:'.self::sign('abcd.1234:presence-test:'.$channelData),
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

    public async function testBroadcastPublishesToEachPrefixedChannel(
    ): Awaitable<void> {
        await $this->broadcaster->broadcast(
            vec['private-a', 'presence-b', 'c'],
            'event',
            dict['foo' => 'bar', 'socket' => '1234.5678'],
        );

        $sent = $this->http->sent();
        self::assertSame(
            vec[
                'https://rest.ably.io/channels/private%3Aa/messages',
                'https://rest.ably.io/channels/presence%3Ab/messages',
                'https://rest.ably.io/channels/public%3Ac/messages',
            ],
            \HH\Lib\Vec\map($sent, $request ==> $request['url']),
        );
        self::assertSame(
            'Basic '.\base64_encode('abcd:efgh'),
            ($sent[0]['headers'] ?? dict[])['Authorization'] ?? null,
        );
        self::assertSame(
            \json_encode(dict[
                'name' => 'event',
                'data' => dict['foo' => 'bar', 'socket' => '1234.5678'],
                'connectionKey' => '1234.5678',
            ]),
            $sent[0]['body'] ?? null,
        );
    }

    public async function testBroadcastWrapsApiErrors(): Awaitable<void> {
        $broadcaster = $this->makeBroadcaster(
            new Ably('abcd:efgh', shape(), self::client(401)),
        );

        await self::assertThrowsAsync(
            BroadcastException::class,
            () ==> $broadcaster->broadcast(vec['a'], 'event'),
            'Ably error: Ably returned HTTP 401',
        );
    }

    private static function client(int $status): FakeHttpClient {
        return new FakeHttpClient(
            $_ ==> shape('status' => $status, 'body' => '{}'),
        );
    }

    private static function sign(string $text): string {
        return \hash_hmac('sha256', $text, 'efgh') as string;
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
            'socket_id' => 'abcd.1234',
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

<<__EntryPoint>>
async function laravel_broadcasting_ably_broadcaster_test(): Awaitable<void> {
    await (new AblyBroadcasterTest())->run();
}
