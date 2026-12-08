namespace Hacklar\Test\Laravel\Broadcasting;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\HttpError;
use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Testing\FakeHttpClient;
use type HackCompat\Broadcasting\{
    BroadcastIdentifiable,
    MercureFactoryTokenProvider,
    MercureHub,
    MercureTokenFactory,
    MercureUpdate,
};
use type HackCompat\Http\Cookie;
use type Illuminate\Broadcasting\BroadcastException;
use type Illuminate\Broadcasting\Broadcasters\MercureBroadcaster;
use type Illuminate\Broadcasting\Mercure\ChannelEncrypter;
use type Illuminate\Cookie\Middleware\EncryptCookies;
use type Illuminate\Http\{JsonResponse, Request};

/**
 * Port of laravel/framework tests/Broadcasting/MercureBroadcasterTest.php.
 *
 * Hack differences:
 * - The hub double is a HackCompat MercureHub over a FakeHttpClient: the
 *   published updates are read back from the recorded form posts, and a
 *   hub failure is the client throwing or replying with an error status.
 * - The never-encrypt list is checked with EncryptCookies::isDisabled()
 *   where upstream reads the static property by reflection.
 * - Access denied is Hacklar\HttpError(403), the counterpart of
 *   AccessDeniedHttpException; a Secure-prefixed cookie on a plain-HTTP
 *   hub is an InvalidArgumentException.
 * - Channel callbacks receive the parameters by name; users' broadcast
 *   identifiers are strings.
 * - Encrypted updates are decrypted with OpenSSL (see
 *   MercureChannelEncrypterTest) instead of a JWE library.
 *
 * Left out: testCookieSubMatchesTheChannelGuardResolvedUser (channel
 * guards are not ported: each channel reads the request's user) and
 * testBroadcastWrapsBuiltInHubRuntimeExceptionsIntoABroadcastException
 * (FrankenPHP's built-in hub is not ported).
 */
final class MercureBroadcasterTest extends TestCase {
    private FakeHttpClient $http;
    private MercureBroadcaster $broadcaster;

    public function __construct() {
        $this->http = self::client();
        $this->broadcaster = new MercureBroadcaster(
            self::makeHub('https://localhost/.well-known/mercure', $this->http),
        );
    }

    <<__Override>>
    protected function setUp(): void {
        $this->http = self::client();
        $this->broadcaster = new MercureBroadcaster($this->hub());
    }

    <<__Override>>
    protected function tearDown(): void {
        EncryptCookies::flushState();
    }

    private function hub(
        string $publicUrl = 'https://localhost/.well-known/mercure',
        string $cookieName = '__Secure-mercure_access_token',
    ): MercureHub {
        return self::makeHub($publicUrl, $this->http, $cookieName);
    }

    private static function makeHub(
        string $publicUrl,
        FakeHttpClient $http,
        string $cookieName = '__Secure-mercure_access_token',
    ): MercureHub {
        return new MercureHub(
            'https://hub.internal/.well-known/mercure',
            new MercureFactoryTokenProvider(self::tokenFactory()),
            self::tokenFactory(),
            $publicUrl,
            $http,
            $cookieName,
        );
    }

    private static function tokenFactory(): MercureTokenFactory {
        return new MercureTokenFactory(
            'this-is-a-very-long-secret-used-for-hmac-sha256-signing!!',
            'HS256',
            300,
            dict[
                'iss' => 'https://app.example.com',
                'aud' => 'https://localhost/.well-known/mercure',
                'client_id' => 'test-app',
                'sub' => 'anonymous',
            ],
        );
    }

    private static function client(): FakeHttpClient {
        return
            new FakeHttpClient($_ ==> shape('status' => 200, 'body' => 'id'));
    }

    public function testConstructingRegistersTheHubsCookieNameAsNeverEncrypted(
    ): void {
        self::assertTrue(
            (
                new EncryptCookies(
                    new \Illuminate\Encryption\Encrypter('aaaaaaaaaaaaaaaa'),
                )
            )->isDisabled('__Secure-mercure_access_token'),
        );
    }

    public function testSettingAHubRegistersItsCookieNameAsNeverEncrypted(
    ): void {
        $this->broadcaster->setHub(
            $this->hub(
                'https://localhost/.well-known/mercure',
                'custom_mercure_cookie',
            ),
        );

        self::assertTrue(
            (
                new EncryptCookies(
                    new \Illuminate\Encryption\Encrypter('aaaaaaaaaaaaaaaa'),
                )
            )->isDisabled('custom_mercure_cookie'),
        );
    }

    public async function testAuthThrowsAccessDeniedWhenNoChannelIsRequested(
    ): Awaitable<void> {
        await self::assertDenied(
            () ==> $this->broadcaster->auth(self::requestFor(vec[], 1)),
        );
    }

    public async function testAuthThrowsAccessDeniedForNonStringChannelNames(
    ): Awaitable<void> {
        await self::assertDenied(
            () ==> $this->broadcaster
                ->auth(self::requestFor(vec[vec['nested']], 1)),
        );
    }

    public async function testAuthThrowsAccessDeniedForOversizedChannelBatches(
    ): Awaitable<void> {
        await self::assertDenied(
            () ==> $this->broadcaster->auth(self::requestFor(
                Vec\map(\HH\Lib\Vec\range(1, 101), $i ==> 'news.'.(string)$i),
                1,
            )),
        );
    }

    public async function testAuthDeduplicatesRequestedChannels(
    ): Awaitable<void> {
        $this->broadcaster->channel('room.1', async ($_, $_) ==> true);

        $response =
            await $this->auth(vec['private-room.1', 'private-room.1'], 42);

        self::assertSame(
            vec[dict['name' => 'private-room.1']],
            self::data($response)['channel_names'] ?? null,
        );

        $details = self::details($response);

        self::assertSame(
            vec[dict[
                'match' => 'https://laravel.alt/echo/channel/private-room.1',
            ]],
            $details[0]['topics'] ?? null,
        );
        self::assertSame(
            vec[dict[
                'match' => 'https://laravel.alt/echo/whisper/private-room.1',
            ]],
            $details[1]['topics'] ?? null,
        );
    }

    public async function testAuthStillMintsATokenWithNoGrantsWhenEveryChannelIsPublic(
    ): Awaitable<void> {
        $response = await $this->auth(vec['news'], 1);

        $data = self::data($response);
        self::assertSame(
            vec[dict['name' => 'news']],
            $data['channel_names'] ?? null,
        );
        self::assertSame(300, $data['expires_in'] ?? null);
        self::assertSame(
            'https://laravel.alt/echo/',
            $data['topic_prefix'] ?? null,
        );
        self::assertTrue($data['client_events'] ?? null);

        self::assertArrayNotHasKey(
            'authorization_details',
            self::claims($response),
        );
    }

    public async function testAuthFlagsAGuardedChannelDeniedForAGuest(
    ): Awaitable<void> {
        $response = await $this->auth(vec['private-room.1'], null);

        self::assertSame(
            vec[dict['name' => 'private-room.1', 'denied' => true]],
            self::data($response)['channel_names'] ?? null,
        );
        self::assertArrayNotHasKey(
            'authorization_details',
            self::claims($response),
        );
    }

    public async function testAuthFlagsADeniedChannelAndKeepsTheGrantedOnes(
    ): Awaitable<void> {
        $this->broadcaster->channel('secret', async ($_, $_) ==> false);
        $this->broadcaster->channel('room.1', async ($_, $_) ==> true);

        $response =
            await $this->auth(vec['private-secret', 'private-room.1'], 42);

        self::assertSame(
            vec[
                dict['name' => 'private-secret', 'denied' => true],
                dict['name' => 'private-room.1'],
            ],
            self::data($response)['channel_names'] ?? null,
        );

        $details = self::details($response);
        self::assertSame(
            vec[dict[
                'match' => 'https://laravel.alt/echo/channel/private-room.1',
            ]],
            $details[0]['topics'] ?? null,
        );
        self::assertSame(
            vec[dict[
                'match' => 'https://laravel.alt/echo/whisper/private-room.1',
            ]],
            $details[1]['topics'] ?? null,
        );
    }

    public async function testAuthExcludesPublicChannelsAndGrantsOnlyGuardedOnes(
    ): Awaitable<void> {
        $this->broadcaster->channel('room.1', async ($_, $_) ==> true);

        $response = await $this->auth(vec['news', 'private-room.1'], 42);

        self::assertSame(
            vec[dict['name' => 'news'], dict['name' => 'private-room.1']],
            self::data($response)['channel_names'] ?? null,
        );

        $claims = self::claims($response);
        self::assertSame(
            vec[
                dict[
                    'type' => 'https://mercure.rocks/authorization-detail',
                    'actions' => vec['subscribe'],
                    'topics' => vec[dict[
                        'match' =>
                            'https://laravel.alt/echo/channel/private-room.1',
                    ]],
                ],
                dict[
                    'type' => 'https://mercure.rocks/authorization-detail',
                    'actions' => vec['subscribe', 'publish'],
                    'topics' => vec[dict[
                        'match' =>
                            'https://laravel.alt/echo/whisper/private-room.1',
                    ]],
                ],
            ],
            $claims['authorization_details'] ?? null,
        );
        self::assertSame('42', $claims['sub'] ?? null);
        self::assertSame('https://app.example.com', $claims['iss'] ?? null);
    }

    public async function testAuthGrantsPresenceChannelWithPayloadAndSubscriptionEventsPattern(
    ): Awaitable<void> {
        $this->broadcaster->channel(
            'room.1',
            async ($user, $_) ==> dict[
                'id' => ($user as MercureTestUser)->getAuthIdentifier(),
                'name' => 'alice',
            ],
        );

        $response = await $this->auth(vec['presence-room.1'], 42);

        $detail = self::details($response)[0];
        self::assertSame(
            dict[
                'user_id' => '42',
                'user_info' => dict['id' => 42, 'name' => 'alice'],
            ],
            $detail['payload'] ?? null,
        );
        self::assertSame(
            vec[
                dict[
                    'match' =>
                        'https://laravel.alt/echo/channel/presence-room.1',
                ],
                dict[
                    'match' =>
                        '/.well-known/mercure/subscriptions/:match_type/https%3A%2F%2Flaravel.alt%2Fecho%2Fchannel%2Fpresence-room.1{/:subscriber}?',
                    'match_type' => 'urlpattern',
                ],
            ],
            $detail['topics'] ?? null,
        );
    }

    public async function testAuthSetsTheCookieProvidedByTheHub(
    ): Awaitable<void> {
        $this->broadcaster->channel('room.1', async ($_, $_) ==> true);

        $cookie = self::cookie(await $this->auth(vec['private-room.1'], 42));

        self::assertSame('__Secure-mercure_access_token', $cookie->getName());
        self::assertSame('/.well-known/mercure', $cookie->getPath());
        self::assertTrue($cookie->isHttpOnly());
        self::assertSame('strict', $cookie->getSameSite());
    }

    public async function testBroadcastPublishesOneUnprivatedUpdateWhenEveryChannelIsPublic(
    ): Awaitable<void> {
        await $this->broadcaster
            ->broadcast(vec['news', 'weather'], 'Tick', dict['time' => 'now']);

        $updates = $this->updates();
        self::assertCount(1, $updates);
        self::assertSame(
            vec[
                'https://laravel.alt/echo/channel/news',
                'https://laravel.alt/echo/channel/weather',
            ],
            $updates[0]->getTopics(),
        );
        self::assertFalse($updates[0]->isPrivate());
        self::assertSame(
            vec['news', 'weather'],
            self::json($updates[0]->getData())['channels'] ?? null,
        );
    }

    public async function testBroadcastPublishesOnePrivateUpdatePerGuardedChannel(
    ): Awaitable<void> {
        await $this->broadcaster->broadcast(
            vec['private-room.1', 'presence-room.2'],
            'MessageSent',
            dict[],
        );

        $updates = $this->updates();
        self::assertCount(2, $updates);
        foreach (
            vec['private-room.1', 'presence-room.2'] as $index => $channel
        ) {
            self::assertSame(
                vec['https://laravel.alt/echo/channel/'.$channel],
                $updates[$index]->getTopics(),
            );
            self::assertTrue($updates[$index]->isPrivate());
            self::assertSame(
                vec[$channel],
                self::json($updates[$index]->getData())['channels'] ?? null,
            );
        }
    }

    public async function testBroadcastStripsTheSocketKeyFromThePayloadAndEmbedsItInTheEnvelope(
    ): Awaitable<void> {
        await $this->broadcaster->broadcast(
            vec['news'],
            'MessageSent',
            dict['text' => 'hi', 'socket' => 'abcd.1234'],
        );

        $data = self::json($this->updates()[0]->getData());
        self::assertSame('abcd.1234', $data['socket'] ?? null);
        self::assertSame(dict['text' => 'hi'], $data['payload'] ?? null);
    }

    public async function testBroadcastOmitsTheSocketKeyFromTheEnvelopeWhenAbsent(
    ): Awaitable<void> {
        await $this->broadcaster
            ->broadcast(vec['news'], 'Tick', dict['time' => 'now']);

        self::assertArrayNotHasKey(
            'socket',
            self::json($this->updates()[0]->getData()),
        );
    }

    public async function testBroadcastSplitsAMixedBatchIntoTwoUpdates(
    ): Awaitable<void> {
        await $this->broadcaster->broadcast(
            vec['news', 'private-room.1'],
            'MessageSent',
            dict['text' => 'hi'],
        );

        $updates = $this->updates();
        self::assertCount(2, $updates);
        self::assertSame(
            vec['https://laravel.alt/echo/channel/news'],
            $updates[0]->getTopics(),
        );
        self::assertFalse($updates[0]->isPrivate());
        self::assertSame(
            vec['https://laravel.alt/echo/channel/private-room.1'],
            $updates[1]->getTopics(),
        );
        self::assertTrue($updates[1]->isPrivate());
    }

    public async function testTopicsEncodeChannelNamesIntoASinglePathSegment(
    ): Awaitable<void> {
        await $this->broadcaster->broadcast(vec['order/1 *\'()!'], 'Tick');

        self::assertSame(
            vec['https://laravel.alt/echo/channel/order%2F1%20%2A%27%28%29%21'],
            $this->updates()[0]->getTopics(),
        );
    }

    public async function testBroadcastWrapsHubExceptionsIntoABroadcastException(
    ): Awaitable<void> {
        $broadcaster = new MercureBroadcaster(self::makeHub(
            'https://localhost/.well-known/mercure',
            new FakeHttpClient($_ ==> shape('status' => 503, 'body' => '')),
        ));

        await self::assertThrowsAsync(
            BroadcastException::class,
            () ==> $broadcaster->broadcast(vec['news'], 'Tick'),
        );
    }

    public async function testBroadcastSurfacesTheUnderlyingCauseAndChainsTheHubException(
    ): Awaitable<void> {
        $broadcaster = new MercureBroadcaster(self::makeHub(
            'https://localhost/.well-known/mercure',
            new FakeHttpClient($_ ==> {
                throw new \RuntimeException('HTTP/2 401 from the hub');
            }),
        ));

        try {
            await $broadcaster->broadcast(vec['news'], 'Tick');
            self::fail('A BroadcastException should have been thrown.');
        } catch (BroadcastException $e) {
            self::assertSame(
                'Mercure error: HTTP/2 401 from the hub.',
                $e->getMessage(),
            );
            self::assertInstanceOf(
                \HackCompat\Broadcasting\MercureException::class,
                $e->getPrevious(),
            );
        }
    }

    public async function testAuthMintsAnAnonymousTokenForAGuestOnPublicOnlyChannels(
    ): Awaitable<void> {
        $claims = self::claims(await $this->auth(vec['news'], null));

        self::assertSame('anonymous', $claims['sub'] ?? null);
        self::assertArrayNotHasKey('authorization_details', $claims);
    }

    public async function testAuthGrantsEachPresenceChannelItsOwnPayload(
    ): Awaitable<void> {
        $this->broadcaster->channel(
            'room.{room}',
            async ($user, $parameters) ==> dict[
                'id' => ($user as MercureTestUser)->getAuthIdentifier(),
                'room' => $parameters['room'] ?? null,
            ],
        );
        $this->broadcaster->channel('inbox.{id}', async ($_, $_) ==> true);

        $details = self::details(await $this->auth(
            vec['presence-room.1', 'presence-room.2', 'private-inbox.42'],
            42,
        ));

        self::assertCount(4, $details);

        self::assertSame(
            vec[dict[
                'match' => 'https://laravel.alt/echo/channel/private-inbox.42',
            ]],
            $details[0]['topics'] ?? null,
        );
        self::assertArrayNotHasKey('payload', $details[0]);

        foreach (vec['1', '2'] as $index => $room) {
            self::assertSame(
                vec[
                    dict[
                        'match' =>
                            'https://laravel.alt/echo/channel/presence-room.'.
                            $room,
                    ],
                    dict[
                        'match' =>
                            '/.well-known/mercure/subscriptions/:match_type/https%3A%2F%2Flaravel.alt%2Fecho%2Fchannel%2Fpresence-room.'.
                            $room.
                            '{/:subscriber}?',
                        'match_type' => 'urlpattern',
                    ],
                ],
                $details[$index + 1]['topics'] ?? null,
            );
            self::assertSame(
                dict[
                    'user_id' => '42',
                    'user_info' => dict['id' => 42, 'room' => $room],
                ],
                $details[$index + 1]['payload'] ?? null,
            );
        }

        self::assertSame(
            vec['subscribe', 'publish'],
            $details[3]['actions'] ?? null,
        );
        self::assertSame(
            vec[
                dict[
                    'match' =>
                        'https://laravel.alt/echo/whisper/presence-room.1',
                ],
                dict[
                    'match' =>
                        'https://laravel.alt/echo/whisper/presence-room.2',
                ],
                dict[
                    'match' =>
                        'https://laravel.alt/echo/whisper/private-inbox.42',
                ],
            ],
            $details[3]['topics'] ?? null,
        );
        self::assertArrayNotHasKey('payload', $details[3]);
    }

    public async function testAuthDeniesAGuestBeforeRevealingEncryptionConfigurationState(
    ): Awaitable<void> {
        $response = await $this->auth(vec['private-encrypted-room.1'], null);

        self::assertSame(
            vec[dict['name' => 'private-encrypted-room.1', 'denied' => true]],
            self::data($response)['channel_names'] ?? null,
        );
    }

    public async function testAuthRejectsEncryptedChannelsWithoutAnEncryptionKey(
    ): Awaitable<void> {
        $this->broadcaster->channel('room.1', async ($_, $_) ==> true);

        try {
            await $this->auth(vec['private-encrypted-room.1'], 42);
            self::fail('A BroadcastException should have been thrown.');
        } catch (BroadcastException $e) {
            self::assertStringContainsString(
                'encryption_key',
                $e->getMessage(),
            );
        }
    }

    public async function testBroadcastRejectsEncryptedChannelsWithoutAnEncryptionKey(
    ): Awaitable<void> {
        try {
            await $this->broadcaster
                ->broadcast(vec['private-encrypted-room.1'], 'MessageSent');
            self::fail('A BroadcastException should have been thrown.');
        } catch (BroadcastException $e) {
            self::assertStringContainsString(
                'encryption_key',
                $e->getMessage(),
            );
        }
    }

    public async function testAuthReturnsAJwkForEachEncryptedChannel(
    ): Awaitable<void> {
        $broadcaster = $this->encryptedBroadcaster();
        $broadcaster->channel('orders.{id}', async ($_, $_) ==> true);
        $broadcaster->channel('room.1', async ($_, $_) ==> true);

        $response = await $broadcaster->auth(self::requestFor(
            vec['private-encrypted-orders.1', 'private-room.1'],
            42,
        ));

        $channels = (self::data($response)['channel_names'] ?? null) as vec<_>;
        self::assertSame(
            dict[
                'name' => 'private-encrypted-orders.1',
                'jwk' => dict[
                    'kty' => 'oct',
                    'k' => MercureTokenFactory::encode(
                        self::channelKey('private-encrypted-orders.1'),
                    ),
                    'alg' => 'A256GCM',
                    'use' => 'enc',
                ],
            ],
            $channels[0],
        );
        self::assertSame(dict['name' => 'private-room.1'], $channels[1]);
    }

    public async function testAuthGrantsEncryptedChannelsInTheSharedPrivateGrant(
    ): Awaitable<void> {
        $broadcaster = $this->encryptedBroadcaster();
        $broadcaster->channel('orders.{id}', async ($_, $_) ==> true);
        $broadcaster->channel('room.1', async ($_, $_) ==> true);

        $response = await $broadcaster->auth(self::requestFor(
            vec['private-room.1', 'private-encrypted-orders.1'],
            42,
        ));

        self::assertSame(
            vec[
                dict[
                    'type' => 'https://mercure.rocks/authorization-detail',
                    'actions' => vec['subscribe'],
                    'topics' => vec[
                        dict[
                            'match' =>
                                'https://laravel.alt/echo/channel/private-room.1',
                        ],
                        dict[
                            'match' =>
                                'https://laravel.alt/echo/channel/private-encrypted-orders.1',
                        ],
                    ],
                ],
                dict[
                    'type' => 'https://mercure.rocks/authorization-detail',
                    'actions' => vec['subscribe', 'publish'],
                    'topics' => vec[
                        dict[
                            'match' =>
                                'https://laravel.alt/echo/whisper/private-room.1',
                        ],
                        dict[
                            'match' =>
                                'https://laravel.alt/echo/whisper/private-encrypted-orders.1',
                        ],
                    ],
                ],
            ],
            self::claims($response)['authorization_details'] ?? null,
        );
    }

    public async function testAuthDeniesAnEncryptedChannelLikeAnyGuardedOne(
    ): Awaitable<void> {
        $broadcaster = $this->encryptedBroadcaster();
        $broadcaster->channel('orders.{id}', async ($_, $_) ==> false);

        $response = await $broadcaster->auth(
            self::requestFor(vec['private-encrypted-orders.1'], 42),
        );

        self::assertSame(
            vec[dict['name' => 'private-encrypted-orders.1', 'denied' => true]],
            self::data($response)['channel_names'] ?? null,
        );
    }

    public async function testBroadcastPublishesOnePrivateUpdatePerEncryptedChannel(
    ): Awaitable<void> {
        await $this->encryptedBroadcaster()->broadcast(
            vec[
                'news',
                'private-room.1',
                'private-encrypted-a',
                'private-encrypted-b',
            ],
            'MessageSent',
            dict['text' => 'hi'],
        );

        $updates = $this->updates();
        self::assertCount(4, $updates);
        self::assertSame(
            vec['https://laravel.alt/echo/channel/news'],
            $updates[0]->getTopics(),
        );
        self::assertFalse($updates[0]->isPrivate());
        self::assertSame(
            vec['https://laravel.alt/echo/channel/private-room.1'],
            $updates[1]->getTopics(),
        );
        self::assertTrue($updates[1]->isPrivate());

        foreach (
            vec['private-encrypted-a', 'private-encrypted-b'] as
                $index => $channel
        ) {
            $update = $updates[$index + 2];
            $data = self::json($update->getData());

            self::assertSame(
                vec['https://laravel.alt/echo/channel/'.$channel],
                $update->getTopics(),
            );
            self::assertTrue($update->isPrivate());
            self::assertSame(vec['channels', 'data'], Vec\keys($data));
            self::assertSame(vec[$channel], $data['channels'] ?? null);
            self::assertCount(
                5,
                Str\split(($data['data'] ?? null) as string, '.'),
            );
        }
    }

    public async function testBroadcastEncryptedUpdateRoundTrips(
    ): Awaitable<void> {
        await $this->encryptedBroadcaster()->broadcast(
            vec['private-encrypted-room.1'],
            'MessageSent',
            dict['text' => 'hi', 'socket' => 'abcd.1234'],
        );

        $jwe = (self::json($this->updates()[0]->getData())['data'] ?? null)
            as string;
        $plaintext = MercureChannelEncrypterTest::decrypt(
            $jwe,
            self::channelKey('private-encrypted-room.1'),
        );

        self::assertSame(
            dict[
                'event' => 'MessageSent',
                'payload' => dict['text' => 'hi'],
                'socket' => 'abcd.1234',
            ],
            self::json($plaintext ?? ''),
        );
        self::assertSame(
            dict['alg' => 'dir', 'enc' => 'A256GCM'],
            self::json(
                MercureChannelEncrypterTest::decode(Str\split($jwe, '.')[0]),
            ),
        );
    }

    public async function testBroadcastEncryptedChannelsUseDistinctKeys(
    ): Awaitable<void> {
        await $this->encryptedBroadcaster()
            ->broadcast(vec['private-encrypted-a'], 'Tick');

        $jwe = (self::json($this->updates()[0]->getData())['data'] ?? null)
            as string;

        self::assertNull(MercureChannelEncrypterTest::decrypt(
            $jwe,
            self::channelKey('private-encrypted-b'),
        ));
    }

    public async function testCookieDomainIsOmittedWhenTheHubSharesTheAppHost(
    ): Awaitable<void> {
        $this->broadcaster->channel('room.1', async ($_, $_) ==> true);

        self::assertNull(
            self::cookie(await $this->auth(vec['private-room.1'], 42))
                ->getDomain(),
        );
    }

    public async function testCookieDomainCoversAHubOnASubdomainOfTheApp(
    ): Awaitable<void> {
        $broadcaster = new MercureBroadcaster(
            $this->hub('https://hub.example.com/.well-known/mercure'),
        );
        $broadcaster->channel('room.1', async ($_, $_) ==> true);

        $response = await $broadcaster->auth(self::requestFor(
            vec['private-room.1'],
            42,
            'https://example.com/broadcasting/auth',
        ));

        self::assertSame('example.com', self::cookie($response)->getDomain());
    }

    public async function testCookieDomainCoversAHubAndAppOnSiblingSubdomains(
    ): Awaitable<void> {
        $broadcaster = new MercureBroadcaster(
            $this->hub('https://hub.example.com/.well-known/mercure'),
        );
        $broadcaster->channel('room.1', async ($_, $_) ==> true);

        $response = await $broadcaster->auth(self::requestFor(
            vec['private-room.1'],
            42,
            'https://app.example.com/broadcasting/auth',
        ));

        self::assertSame('.example.com', self::cookie($response)->getDomain());
    }

    public async function testAuthRejectsASecurePrefixedCookieNameOnAPlainHttpHub(
    ): Awaitable<void> {
        $broadcaster = new MercureBroadcaster(
            $this->hub('http://localhost/.well-known/mercure'),
        );

        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $broadcaster->auth(self::requestFor(vec['news'], null)),
        );
    }

    public async function testAuthRejectsAHubOnADifferentSecondLevelDomain(
    ): Awaitable<void> {
        $broadcaster = new MercureBroadcaster(
            $this->hub('https://hub.other.com/.well-known/mercure'),
        );
        $broadcaster->channel('room.1', async ($_, $_) ==> true);

        try {
            await $broadcaster->auth(self::requestFor(
                vec['private-room.1'],
                42,
                'https://example.com/broadcasting/auth',
            ));
            self::fail('A BroadcastException should have been thrown.');
        } catch (BroadcastException $e) {
            self::assertStringContainsString('public_url', $e->getMessage());
            self::assertStringContainsString('hub.other.com', $e->getMessage());
            self::assertStringContainsString('example.com', $e->getMessage());
        }
    }

    public async function testAuthOmitsTheWhisperGrantWhenClientEventsAreDisabled(
    ): Awaitable<void> {
        $broadcaster = new MercureBroadcaster(
            $this->hub(),
            300,
            null,
            'https://laravel.alt/echo/',
            false,
        );
        $broadcaster->channel('room.1', async ($_, $_) ==> true);

        $response = await $broadcaster->auth(
            self::requestFor(vec['private-room.1'], 42),
        );

        self::assertFalse(self::data($response)['client_events'] ?? null);
        $details = self::details($response);
        self::assertCount(1, $details);
        self::assertSame(vec['subscribe'], $details[0]['actions'] ?? null);
    }

    public async function testAuthAndBroadcastHonorACustomTopicPrefix(
    ): Awaitable<void> {
        $broadcaster = new MercureBroadcaster(
            $this->hub(),
            300,
            null,
            'https://app.example.com/broadcasting/',
        );
        $broadcaster->channel('room.1', async ($_, $_) ==> true);

        $response = await $broadcaster->auth(
            self::requestFor(vec['private-room.1'], 42),
        );

        self::assertSame(
            'https://app.example.com/broadcasting/',
            self::data($response)['topic_prefix'] ?? null,
        );
        $details = self::details($response);
        self::assertSame(
            vec[dict[
                'match' =>
                    'https://app.example.com/broadcasting/channel/private-room.1',
            ]],
            $details[0]['topics'] ?? null,
        );
        self::assertSame(
            vec[dict[
                'match' =>
                    'https://app.example.com/broadcasting/whisper/private-room.1',
            ]],
            $details[1]['topics'] ?? null,
        );

        await $broadcaster->broadcast(vec['news'], 'Tick');

        self::assertSame(
            vec['https://app.example.com/broadcasting/channel/news'],
            $this->updates()[0]->getTopics(),
        );
    }

    private function encryptedBroadcaster(): MercureBroadcaster {
        return new MercureBroadcaster(
            $this->hub(),
            300,
            new ChannelEncrypter(self::encryptionKey()),
        );
    }

    private static function encryptionKey(): string {
        return \hash('sha256', 'mercure-e2e-test-key', true) as string;
    }

    private static function channelKey(string $channel): string {
        return
            (new ChannelEncrypter(self::encryptionKey()))->channelKey($channel);
    }

    private async function auth(
        vec<string> $channelNames,
        ?int $userId,
    ): Awaitable<JsonResponse> {
        return await $this->broadcaster
            ->auth(self::requestFor($channelNames, $userId)) as JsonResponse;
    }

    private static function requestFor(
        vec<mixed> $channelNames,
        ?int $userId,
        string $uri = '/broadcasting/auth',
    ): Request {
        $request = Request::create($uri, 'POST', dict[
            'channel_names' => $channelNames,
        ]);
        $request->setUserResolver(
            () ==> $userId is null ? null : new MercureTestUser($userId),
        );
        return $request;
    }

    // The updates published to the hub, from the recorded form posts.
    private function updates(): vec<MercureUpdate> {
        return Vec\map(
            $this->http->sent(),
            $sent ==> {
                $topics = vec[];
                $data = '';
                $private = false;
                foreach (Str\split($sent['body'] ?? '', '&') as $field) {
                    list($name, $value) = Str\split($field, '=', 2);
                    $value = \rawurldecode($value);
                    if ($name === 'topic') $topics[] = $value;
                    else if ($name === 'data') $data = $value;
                    else if ($name === 'private') $private = $value === 'on';
                }
                return new MercureUpdate($topics, $data, $private);
            },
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

    private static function data(mixed $response): dict<arraykey, mixed> {
        return ($response as JsonResponse)->getData() as dict<_, _>;
    }

    private static function cookie(mixed $response): Cookie {
        $response as JsonResponse;
        $lines = vec[];
        foreach ($response->headers as $key => $value) {
            if (Str\lowercase($key) === 'set-cookie') $lines[] = $value;
        }
        $lines = Vec\concat($lines, $response->additionalCookies);
        self::assertCount(1, $lines);
        return Cookie::fromString($lines[0]);
    }

    private static function claims(mixed $response): dict<arraykey, mixed> {
        $jwt = self::cookie($response)->getValue() ?? '';
        return self::json(
            MercureChannelEncrypterTest::decode(Str\split($jwt, '.')[1] ?? ''),
        );
    }

    private static function details(
        mixed $response,
    ): vec<dict<arraykey, mixed>> {
        return Vec\map(
            (self::claims($response)['authorization_details'] ?? null)
                as vec<_>,
            $detail ==> $detail as dict<_, _>,
        );
    }

    private static function json(string $json): dict<arraykey, mixed> {
        return \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS)
            as dict<_, _>;
    }
}

final class MercureTestUser implements BroadcastIdentifiable {
    public function __construct(private int $id) {}

    public function getAuthIdentifier(): int {
        return $this->id;
    }

    public function getAuthIdentifierForBroadcasting(): string {
        return (string)$this->id;
    }
}

<<__EntryPoint>>
async function laravel_broadcasting_mercure_broadcaster_test(
): Awaitable<void> {
    await (new MercureBroadcasterTest())->run();
}
