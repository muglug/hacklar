namespace Hacklar\Test\Laravel\Broadcasting;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Broadcasting\Broadcasters\{Broadcaster, ChannelOptions};
use type Illuminate\Contracts\Routing\BindingRegistrar;
use type Illuminate\Http\Request;
use type Illuminate\Routing\RouteBinder;

/**
 * Port of laravel/framework tests/Broadcasting/BroadcasterTest.php.
 *
 * Hack differences:
 * - Channel callbacks receive the user and the channel's named parameters
 *   as a dict: extractAuthParameters() takes no callback and returns the
 *   named parameters as strings, and resolveBinding() applies the
 *   router's explicit bindings (testExplicitBindingResolvesParameters);
 *   implicit model binding reflects on the callback and is not ported.
 * - Channel options are a typed shape with only 'guards'.
 * - The request's user resolver takes no guard; retrieveUser() reads the
 *   request's user.
 *
 * Left out:
 * - testCanUseChannelClasses, testCanRegisterChannelsAsClasses,
 *   testUnknownChannelAuthHandlerTypeThrowsException: channels are
 *   callbacks; channel classes are constructed by name.
 * - testModelRouteBinding, testNotFoundThrowsHttpException: implicit
 *   route-model binding of channel parameters.
 * - testRetrieveUserWithOneGuardUsingAStringForSpecifyingGuard,
 *   testRetrieveUserWithMultipleGuardsAndRespectGuardsOrder,
 *   testRetrieveUserDontUseDefaultGuardWhenOneGuardSpecified,
 *   testRetrieveUserDontUseDefaultGuardWhenMultipleGuardsSpecified: the
 *   request's user resolver has no guard argument.
 */
final class BroadcasterTest extends TestCase {
    private FakeBroadcaster $broadcaster;

    public function __construct() {
        $this->broadcaster = new FakeBroadcaster();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->broadcaster = new FakeBroadcaster();
    }

    public function testExtractingParametersWhileCheckingForUserAccess(): void {
        self::assertEquals(
            dict['model' => '1', 'nonModel' => 'something'],
            $this->broadcaster
                ->extractAuthParameters(
                    'asd.{model}.{nonModel}',
                    'asd.1.something',
                ),
        );
        self::assertEquals(
            dict['model' => '1', 'model2' => 'uid', 'nonModel' => 'something'],
            $this->broadcaster->extractAuthParameters(
                'asd.{model}.{model2}.{nonModel}',
                'asd.1.uid.something',
            ),
        );
        self::assertSame(
            dict[],
            $this->broadcaster->extractAuthParameters('asd', 'asd'),
        );
    }

    // The explicit binding half of Laravel's
    // testExtractingParametersWhileCheckingForUserAccess.
    public async function testExplicitBindingResolvesParameters(
    ): Awaitable<void> {
        $previous = \Illuminate\Container\Container::getInstance();
        $container = new \Illuminate\Container\Container();
        \Illuminate\Container\Container::setInstance($container);
        try {
            $container->instance<BindingRegistrar>(
                new BroadcasterTestBindingRegistrar(),
            );
            $broadcaster = new FakeBroadcaster();
            self::assertSame(
                'bound',
                await $broadcaster->resolveBinding('model', '1'),
            );
            self::assertSame(
                'something',
                await $broadcaster->resolveBinding('nonModel', 'something'),
            );
        } finally {
            \Illuminate\Container\Container::setInstance($previous);
        }
    }

    public function testCanRegisterChannelsWithoutOptions(): void {
        $this->broadcaster->channel('somechannel', async ($_, $_) ==> null);

        self::assertEquals(
            shape(),
            $this->broadcaster->retrieveChannelOptions('somechannel'),
        );
    }

    public function testCanRetrieveChannelsOptions(): void {
        $options = shape('guards' => vec['b', 'c']);
        $this->broadcaster
            ->channel('somechannel', async ($_, $_) ==> null, $options);

        self::assertEquals(
            $options,
            $this->broadcaster->retrieveChannelOptions('somechannel'),
        );
    }

    public function testCanRetrieveChannelsOptionsUsingAChannelNameContainingArgs(
    ): void {
        $options = shape('guards' => vec['b', 'c']);
        $this->broadcaster->channel(
            'somechannel.{id}.test.{text}',
            async ($_, $_) ==> null,
            $options,
        );

        self::assertEquals(
            $options,
            $this->broadcaster
                ->retrieveChannelOptions('somechannel.23.test.mytext'),
        );
    }

    public function testCanRetrieveChannelsOptionsWhenMultipleChannelsAreRegistered(
    ): void {
        $options = shape('guards' => vec['b', 'c']);
        $this->broadcaster->channel('somechannel', async ($_, $_) ==> null);
        $this->broadcaster
            ->channel('someotherchannel', async ($_, $_) ==> null, $options);

        self::assertEquals(
            $options,
            $this->broadcaster->retrieveChannelOptions('someotherchannel'),
        );
    }

    public function testDontRetrieveChannelsOptionsWhenChannelDoesntExists(
    ): void {
        $options = shape('guards' => vec['b', 'c']);
        $this->broadcaster
            ->channel('somechannel', async ($_, $_) ==> null, $options);

        self::assertEquals(
            shape(),
            $this->broadcaster->retrieveChannelOptions('someotherchannel'),
        );
    }

    public function testRetrieveUserWithoutGuard(): void {
        $this->broadcaster->channel('somechannel', async ($_, $_) ==> null);
        $request = Request::create('/');
        $request->setUserResolver(() ==> new DummyUser());

        self::assertInstanceOf(
            DummyUser::class,
            $this->broadcaster->retrieveUser($request, 'somechannel'),
        );
    }

    public async function testUserAuthenticationWithValidUser(
    ): Awaitable<void> {
        $this->broadcaster->resolveAuthenticatedUserUsing(
            async $request ==> dict[
                'id' => '12345',
                'socket' => $request->input('socket_id'),
            ],
        );

        $user = await $this->broadcaster->resolveAuthenticatedUser(
            Request::create('/', 'GET', dict['socket_id' => '1234.1234']),
        );

        self::assertSame(dict['id' => '12345', 'socket' => '1234.1234'], $user);
    }

    public async function testUserAuthenticationWithInvalidUser(
    ): Awaitable<void> {
        $this->broadcaster->resolveAuthenticatedUserUsing(async $_ ==> null);

        self::assertNull(await $this->broadcaster->resolveAuthenticatedUser(
            Request::create('/', 'GET', dict['socket_id' => '1234.1234']),
        ));
    }

    public async function testUserAuthenticationWithoutResolve(
    ): Awaitable<void> {
        self::assertNull(await $this->broadcaster->resolveAuthenticatedUser(
            Request::create('/', 'GET', dict['socket_id' => '1234.1234']),
        ));
    }

    <<DataProvider('channelNameMatchPatternProvider')>>
    public function testChannelNameMatchPattern(
        string $channel,
        string $pattern,
        bool $shouldMatch,
    ): void {
        self::assertEquals(
            $shouldMatch,
            $this->broadcaster->channelNameMatchesPattern($channel, $pattern),
        );
    }

    public function channelNameMatchPatternProvider(
    ): vec<(string, string, bool)> {
        return vec[
            tuple('something', 'something', true),
            tuple('something.23', 'something.{id}', true),
            tuple('something.23.test', 'something.{id}.test', true),
            tuple('something.23.test.42', 'something.{id}.test.{id2}', true),
            tuple('something-23:test-42', 'something-{id}:test-{id2}', true),
            tuple('something..test.42', 'something.{id}.test.{id2}', false),
            tuple('23:string:test', '{id}:string:{text}', true),
            tuple('something.23', 'something', false),
            tuple('something.23.test.42', 'something.test.{id}', false),
            tuple('something-23-test-42', 'something-{id}-test', false),
            tuple('23:test', '{id}:test:abcd', false),
            tuple('customer.order.1', 'order.{id}', false),
            tuple('customerorder.1', 'order.{id}', false),
        ];
    }
}

final class BroadcasterTestBindingRegistrar implements BindingRegistrar {
    public function bind(string $_key, RouteBinder $_binder): void {}

    public function getBindingCallback(string $key): ?RouteBinder {
        return $key === 'model' ? async ($_value, $_route) ==> 'bound' : null;
    }
}

final class FakeBroadcaster extends Broadcaster {
    <<__Override>>
    public function resolveBinding(
        string $key,
        string $value,
    ): Awaitable<mixed> {
        return parent::resolveBinding($key, $value);
    }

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

    <<__Override>>
    public function extractAuthParameters(
        string $pattern,
        string $channel,
    ): dict<string, string> {
        return parent::extractAuthParameters($pattern, $channel);
    }

    <<__Override>>
    public function retrieveChannelOptions(string $channel): ChannelOptions {
        return parent::retrieveChannelOptions($channel);
    }

    <<__Override>>
    public function retrieveUser(Request $request, string $channel): ?nonnull {
        return parent::retrieveUser($request, $channel);
    }

    <<__Override>>
    public function channelNameMatchesPattern(
        string $channel,
        string $pattern,
    ): bool {
        return parent::channelNameMatchesPattern($channel, $pattern);
    }
}

final class DummyUser {}

<<__EntryPoint>>
async function laravel_broadcasting_broadcaster_test(): Awaitable<void> {
    await (new BroadcasterTest())->run();
}
