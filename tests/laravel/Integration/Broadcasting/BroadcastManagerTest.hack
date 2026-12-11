namespace Hacklar\Test\Laravel\Integration\Broadcasting;

use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Broadcasting\{BroadcastEvent, BroadcastManager, Channel};
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Broadcasting\{
    ShouldBroadcast,
    ShouldBroadcastNow,
    ShouldRescue,
};
use type Illuminate\Contracts\Bus\{Dispatcher, QueueingDispatcher};
use type Illuminate\Queue\Attributes\{Connection, Queue};
use type Illuminate\Support\Testing\Fakes\BusFake;

/**
 * Port of laravel/framework
 * tests/Integration/Broadcasting/BroadcastManagerTest.php.
 *
 * Hack differences: the manager is built over a container whose bus
 * dispatcher is a BusFake, without Testbench. Broadcasts sent now go
 * through the bus's dispatchNow() (recorded as a closure); queued
 * broadcasts are pushed through the bus's dispatchToQueue() as the
 * BroadcastEvent::JOB command, so the fake's dispatched commands stand in
 * for Laravel's Queue::assertPushed(). Queue routes are replaced by the
 * event class's Queue and Connection attributes, which the manager reads
 * first. Custom driver creators receive the container and config, as
 * Hack closures cannot be bound to the manager.
 * The Mercure configuration cases that build the hub with mercure() run
 * over a container holding only the app.url config; the hub's tokens are
 * decoded to check their claims and HMAC signatures.
 *
 * Left out:
 * - Laravel's queue routes (Queue::route()), replaced by the Queue and
 *   Connection attributes above: testEventsCanBeBroadcastUsingQueueRoutes,
 *   testEventsCanBeBroadcastWhenForwardingQueue.
 * - The unique-event cases, covered with the lock in tests/broadcasting:
 *   testUniqueEventsCanBeBroadcast,
 *   testUniqueEventsCanBeBroadcastWithUniqueIdFromProperty,
 *   testUniqueEventsCanBeBroadcastWithUniqueIdFromMethod,
 *   testUniqueEventsUseInheritedUniqueForAttribute,
 *   testUniqueEventsEmitUniqueJobSkippedEventWhenLockNotAcquired,
 *   testUniqueForAttributeDoesNotMakeEventsUniqueWithoutTheContract.
 * - Closure binding (Hack closures cannot be bound to the manager):
 *   testCustomDriverClosureBoundObjectIsBroadcastManager,
 *   testCustomDriverStaticClosure, testInvokableObjectDriverClosure.
 * - Backed-enum connection and driver names (names are strings):
 *   testBroadcastManagerCanResolveBackedEnumConnection,
 *   testBroadcastManagerCanResolveBackedEnumDriver,
 *   testSetDefaultDriverAcceptsBackedEnum, testPurgeAcceptsBackedEnum.
 * - Mercure driver cases that need the Testbench application's config,
 *   Broadcast facade and Queue fake, or a JWT library's key parsing,
 *   covered in MercureBroadcasterTest and MercureChannelEncrypterTest:
 *   testMercureWithoutAUrlResolvesOutsideFrankenPhp,
 *   testAsyncMercureRequiresAUrl, testMercureEventsAreBroadcastNow,
 *   testAsyncMercureEventsAreQueued,
 *   testEventsBroadcastToMercureAndOtherConnectionsAreQueued,
 *   testMercureRejectsANonPositiveSubscribeExpiration,
 *   testMercureRejectsASubscribeExpirationTruncatingToZeroSeconds,
 *   testMercureAcceptsASubMinuteSubscribeExpiration,
 *   testMercureRejectsAMalformedEncryptionKey,
 *   testMercureRejectsASecurePrefixedCookieOverAPlainHttpPublicUrl,
 *   testMercureAcceptsAPlainHttpPublicUrlWithAnUnprefixedCookieName,
 *   testMercureAcceptsABase64PrefixedEncryptionKey,
 *   testMercureTokensTargetTheUrlTheyAreSentTo,
 *   testMercureSubscriberTokenTargetsTheResolvedRelativePublicUrl.
 */
final class BroadcastManagerTest extends TestCase {
    private BusFake $bus;
    private BroadcastManager $manager;

    public function __construct() {
        $this->bus = new BusFake();
        $this->manager = new BroadcastManager(new Container());
    }

    <<__Override>>
    protected function setUp(): void {
        $this->bus = new BusFake();
        $app = new Container();
        $app->instance<Dispatcher>($this->bus);
        $app->instance<QueueingDispatcher>($this->bus);
        $this->manager = new BroadcastManager($app, shape(
            'default' => 'null',
            'connections' => dict['null' => shape('driver' => 'null')],
        ));
    }

    public async function testEventCanBeBroadcastNow(): Awaitable<void> {
        await $this->manager->queue(new BroadcastManagerTestEventNow());

        $this->bus->assertDispatched('Closure');
        $this->bus->assertNotDispatched(BroadcastEvent::JOB);
    }

    public async function testEventsCanBeBroadcast(): Awaitable<void> {
        await $this->manager->queue(new BroadcastManagerTestEvent());

        $this->bus->assertNotDispatched('Closure');
        $this->bus->assertDispatched(BroadcastEvent::JOB);
    }

    public async function testEventsCanBeBroadcastUsingQueueAttributes(
    ): Awaitable<void> {
        await $this->manager->queue(new BroadcastManagerTestRoutedEvent());

        $this->bus->assertDispatched(
            BroadcastEvent::JOB,
            $job ==> $job is QueuedCommand &&
                $job->queue === 'broadcast-queue' &&
                $job->connection === 'broadcast-connection',
        );
    }

    public async function testEventsCanBeRescued(): Awaitable<void> {
        await $this->manager->queue(new BroadcastManagerTestEventRescue());

        $this->bus->assertNotDispatched('Closure');
        $this->bus->assertDispatched(BroadcastEvent::JOB);
    }

    public async function testNowEventsCanBeRescued(): Awaitable<void> {
        await $this->manager->queue(new BroadcastManagerTestEventNowRescue());

        $this->bus->assertDispatched('Closure');
        $this->bus->assertNotDispatched(BroadcastEvent::JOB);
    }

    public function testThrowExceptionWhenUnknownStoreIsUsed(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $this->manager->connection('alien_connection'),
            'Broadcast connection [alien_connection] is not defined.',
        );
    }

    public function testCustomDriverReceivesTheContainerAndConfig(): void {
        $manager = new BroadcastManager(new Container(), shape(
            'default' => 'custom',
            'connections' => dict['custom' => shape('driver' => 'custom')],
        ));
        $seen = new \HH\Lib\Ref(null);
        $manager->extend('custom', ($_app, $config) ==> {
            $seen->value = $config['driver'] ?? null;
            return new \Illuminate\Broadcasting\Broadcasters\NullBroadcaster();
        });

        self::assertInstanceOf(
            \Illuminate\Broadcasting\Broadcasters\NullBroadcaster::class,
            $manager->connection(),
        );
        self::assertSame('custom', $seen->value);
    }

    public function testThrowExceptionWhenDriverCreationFails(): void {
        $manager = new BroadcastManager(new Container(), shape(
            'default' => 'log_connection_1',
            'connections' => dict[
                'log_connection_1' => shape('driver' => 'pusher'),
            ],
        ));

        self::assertThrows(
            \RuntimeException::class,
            () ==> $manager->connection('log_connection_1'),
        );
    }

    public function testReverbUsesThePusherDriver(): void {
        $manager = new BroadcastManager(new Container(), shape(
            'default' => 'reverb',
            'connections' => dict[
                'reverb' => shape(
                    'driver' => 'reverb',
                    'key' => 'key',
                    'secret' => 'secret',
                    'app_id' => 'id',
                ),
            ],
        ));

        self::assertInstanceOf(
            \Illuminate\Broadcasting\Broadcasters\PusherBroadcaster::class,
            $manager->connection(),
        );
    }

    private static function mercureManager(
        ?string $appUrl = null,
    ): BroadcastManager {
        $app = new Container();
        if ($appUrl is nonnull)
            $app->instance<\Illuminate\Config\Repository>(
                new \Illuminate\Config\Repository(
                    dict['app' => dict['url' => $appUrl]],
                ),
            );
        return new BroadcastManager($app);
    }

    private static function mercureConfig(
        \Illuminate\Broadcasting\BroadcastConnectionConfig $overrides = shape(),
    ): \Illuminate\Broadcasting\BroadcastConnectionConfig {
        $config = $overrides;
        if (!Shapes::keyExists($config, 'url'))
            $config['url'] = 'https://hub.test/.well-known/mercure';
        if (!Shapes::keyExists($config, 'secret'))
            $config['secret'] = \HH\Lib\Str\repeat('s', 32);
        return $config;
    }

    private static function claims(string $jwt): dict<arraykey, mixed> {
        $payload = \HH\Lib\Str\split($jwt, '.')[1];
        return \json_decode(
            (string)\base64_decode(\HH\Lib\Str\replace_every(
                $payload,
                dict['-' => '+', '_' => '/'],
            )),
            true,
            512,
            \JSON_FB_HACK_ARRAYS,
        ) as dict<_, _>;
    }

    private static function assertMercureRejects(
        string $message,
        \Illuminate\Broadcasting\BroadcastConnectionConfig $config,
    ): void {
        try {
            self::mercureManager()->mercure($config);
        } catch (\InvalidArgumentException $e) {
            self::assertStringContainsString($message, $e->getMessage());
            return;
        }
        self::fail('The Mercure configuration was accepted.');
    }

    public function testMercureRequiresASecret(): void {
        self::assertMercureRejects(
            '"secret"',
            shape('url' => 'https://hub.test/.well-known/mercure'),
        );
    }

    public function testMercureRejectsAShortHmacSecret(): void {
        self::assertMercureRejects(
            'at least 32 bytes',
            self::mercureConfig(shape('secret' => 'too-short')),
        );
    }

    public function testMercureRejectsANegativePublishExpiration(): void {
        self::assertMercureRejects(
            'publish_expiration',
            self::mercureConfig(shape('publish_expiration' => -1)),
        );
    }

    public function testMercureRejectsAPublishExpirationTruncatingToZeroSeconds(
    ): void {
        self::assertMercureRejects(
            'publish_expiration',
            self::mercureConfig(shape('publish_expiration' => 0.01)),
        );
    }

    public function testMercureAcceptsASubMinutePublishExpiration(): void {
        $hub = self::mercureManager()
            ->mercure(self::mercureConfig(shape('publish_expiration' => 0.5)));
        self::assertNotSame('', $hub->getProvider()->getJwt());
    }

    public function testMercureDefaultsTheRfc9068Claims(): void {
        $hub = self::mercureManager('https://app.test')->mercure(
            self::mercureConfig(),
        );
        foreach (
            vec[
                (string)$hub->getFactory()?->create(),
                $hub->getProvider()->getJwt(),
            ] as $jwt
        ) {
            $claims = self::claims($jwt);
            self::assertSame('https://app.test', $claims['iss'] ?? null);
            self::assertSame('https://app.test', $claims['client_id'] ?? null);
            self::assertSame(
                'https://hub.test/.well-known/mercure',
                $claims['aud'] ?? null,
            );
        }
    }

    public function testMercureTreatsABlankPublicUrlAsUnset(): void {
        $hub = self::mercureManager('https://app.test')
            ->mercure(self::mercureConfig(shape('public_url' => '')));
        self::assertSame(
            'https://hub.test/.well-known/mercure',
            $hub->getPublicUrl(),
        );
        self::assertSame(
            $hub->getPublicUrl(),
            self::claims((string)$hub->getFactory()?->create())['aud'] ?? null,
        );
    }

    public function testMercurePublishTokenTargetsTheResolvedRelativeHubUrl(
    ): void {
        $hub = self::mercureManager('https://app.test')
            ->mercure(
                self::mercureConfig(shape('url' => '/.well-known/mercure')),
            );
        self::assertSame(
            'https://app.test/.well-known/mercure',
            $hub->getUrl(),
        );
        self::assertSame(
            $hub->getUrl(),
            self::claims($hub->getProvider()->getJwt())['aud'] ?? null,
        );
    }

    public function testMercureExplicitClaimsWinOverTheDefaults(): void {
        $hub = self::mercureManager('https://app.test')->mercure(
            self::mercureConfig(shape(
                'claims' => dict[
                    'iss' => 'https://issuer.test',
                    'aud' => 'https://audience.test',
                    'client_id' => 'my-app',
                ],
            )),
        );
        $claims = self::claims((string)$hub->getFactory()?->create());
        self::assertSame('https://issuer.test', $claims['iss'] ?? null);
        self::assertSame('https://audience.test', $claims['aud'] ?? null);
        self::assertSame('my-app', $claims['client_id'] ?? null);
        self::assertSame(
            'https://audience.test',
            self::claims($hub->getProvider()->getJwt())['aud'] ?? null,
        );
    }

    public function testMercureSideSpecificSecretsTakePrecedence(): void {
        $hub = self::mercureManager()->mercure(self::mercureConfig(shape(
            'subscribe_secret' => \HH\Lib\Str\repeat('a', 32),
            'publish_secret' => \HH\Lib\Str\repeat('b', 32),
        )));
        foreach (
            dict[
                'a' => (string)$hub->getFactory()?->create(),
                'b' => $hub->getProvider()->getJwt(),
            ] as $char => $jwt
        ) {
            $parts = \HH\Lib\Str\split($jwt, '.');
            $signature = \HH\Lib\Str\trim_right(
                \HH\Lib\Str\replace_every(
                    (string)\base64_encode((string)\hash_hmac(
                        'sha256',
                        $parts[0].'.'.$parts[1],
                        \HH\Lib\Str\repeat((string)$char, 32),
                        true,
                    )),
                    dict['+' => '-', '/' => '_'],
                ),
                '=',
            );
            self::assertSame($signature, $parts[2]);
        }
    }
}

<<__Sealed(
    BroadcastManagerTestEventNow::class,
    BroadcastManagerTestEventRescue::class,
    BroadcastManagerTestEventNowRescue::class,
    BroadcastManagerTestRoutedEvent::class,
)>>
class BroadcastManagerTestEvent implements ShouldBroadcast {
    public function broadcastOn(): vec<Channel> {
        return vec[new Channel('test-channel')];
    }
}

final class BroadcastManagerTestEventNow
    extends BroadcastManagerTestEvent
    implements ShouldBroadcastNow {}

final class BroadcastManagerTestEventRescue
    extends BroadcastManagerTestEvent
    implements ShouldRescue {}

final class BroadcastManagerTestEventNowRescue
    extends BroadcastManagerTestEvent
    implements ShouldBroadcastNow, ShouldRescue {}

<<Queue('broadcast-queue'), Connection('broadcast-connection')>>
final class BroadcastManagerTestRoutedEvent extends BroadcastManagerTestEvent {}

<<__EntryPoint>>
async function laravel_integration_broadcasting_broadcast_manager_test(
): Awaitable<void> {
    await (new BroadcastManagerTest())->run();
}
