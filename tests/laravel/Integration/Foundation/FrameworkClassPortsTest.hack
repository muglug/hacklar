namespace Hacklar\Test\Laravel\Integration\Foundation;

use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Config\Repository;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};

/**
 * Focused tests for framework classes whose upstream tests are not
 * feasible to port as written (laravel/framework tests them through
 * Orchestra Testbench applications or not at all): the Auth, Bus,
 * Broadcast, Notification, Pagination, console-support and application
 * Event service providers; the testing DatabaseTransactionsManager; the
 * Precognition dispatchers; FakePendingBroadcast (Laravel's
 * FoundationHelpersTest reaches it through broadcast_if, which is not a
 * Hack helper); and Foundation\Auth\User with the Authenticatable trait,
 * over the generated DbtAuthUser fixture model.
 */
final class FrameworkClassPortsTest extends TestCase {
    private static function app(
        dict<string, mixed> $config = dict[],
    ): Application {
        $app = Application::configure((string)\sys_get_temp_dir())->create();
        $app->instance<Repository>(new Repository($config));
        return $app;
    }

    public function testBusServiceProviderBindsTheDispatcherAndContracts(
    ): void {
        $app = self::app();
        $app->register(\Illuminate\Bus\BusServiceProvider::class);
        $dispatcher = $app->get<\Illuminate\Bus\Dispatcher>();
        self::assertSame(
            $dispatcher,
            $app->get<\Illuminate\Contracts\Bus\Dispatcher>(),
        );
        self::assertSame(
            $dispatcher,
            $app->get<\Illuminate\Contracts\Bus\QueueingDispatcher>(),
        );
    }

    public function testNotificationServiceProviderBindsTheChannelManager(
    ): void {
        $app = self::app();
        $app->register(
            \Illuminate\Notifications\NotificationServiceProvider::class,
        );
        $manager = $app->get<\Illuminate\Notifications\ChannelManager>();
        self::assertSame(
            $manager,
            $app->get<\Illuminate\Contracts\Notifications\Dispatcher>(),
        );
        self::assertSame(
            $manager,
            $app->get<\Illuminate\Contracts\Notifications\Factory>(),
        );
    }

    public function testBroadcastServiceProviderReadsTheBroadcastingConfig(
    ): void {
        $app = self::app(dict[
            'broadcasting' => dict[
                'default' => 'quiet',
                'connections' => dict['quiet' => dict['driver' => 'null']],
            ],
        ]);
        $app->register(
            \Illuminate\Broadcasting\BroadcastServiceProvider::class,
        );
        $manager = $app->get<\Illuminate\Broadcasting\BroadcastManager>();
        self::assertSame('quiet', $manager->getDefaultDriver());
        self::assertSame(
            $manager,
            $app->get<\Illuminate\Contracts\Broadcasting\Factory>(),
        );
        self::assertInstanceOf(
            \Illuminate\Broadcasting\Broadcasters\NullBroadcaster::class,
            $app->get<\Illuminate\Contracts\Broadcasting\Broadcaster>(),
        );
    }

    public function testAuthServiceProviderBindsTheGate(): void {
        $app = self::app();
        $app->register(\Illuminate\Auth\AuthServiceProvider::class);
        $gate = $app->get<\HackCompat\Support\Facades\GateBinding>()->value;
        $gate->define('always', ($_user, $_arguments) ==> true);
        // No request is running, so the gate's user is a guest.
        self::assertFalse($gate->allows('always', null));
    }

    public async function testAuthServiceProviderBindsTheAuthFacadeToItsManager(
    ): Awaitable<void> {
        $app = self::app(dict[
            'database' => dict[
                'default' => 'sqlite',
                'connections' => dict[
                    'sqlite' => dict[
                        'driver' => 'sqlite',
                        'database' => ':memory:',
                    ],
                ],
            ],
            'auth' => dict[
                'defaults' => dict['guard' => 'web'],
                'guards' => dict[
                    'web' => dict['driver' => 'session', 'provider' => 'users'],
                ],
                'providers' => dict[
                    'users' => dict['driver' => 'database', 'table' => 'users'],
                ],
            ],
        ]);
        $app->register(\Illuminate\Database\DatabaseServiceProvider::class);
        $app->register(\Illuminate\Hashing\HashServiceProvider::class);
        $app->register(\Illuminate\Auth\AuthServiceProvider::class);
        // Connections open on reconnect(), as a request's middleware does.
        await $app->get<\Illuminate\Database\DatabaseManager>()->reconnect();
        $manager = $app->get<
            \Illuminate\Auth\AuthManager<\Illuminate\Auth\GenericUser>,
        >();
        // A manager of GenericUser is the facade's Factory<Authenticatable>.
        self::assertSame(
            $manager,
            $app->get<\HackCompat\Support\Facades\AuthBinding>()->value,
        );
        \Illuminate\Support\Facades\Facade::setFacadeApplication($app);
        self::assertSame(
            'web',
            \Illuminate\Support\Facades\Auth::getDefaultDriver(),
        );
    }

    public function testPaginationServiceProviderRegistersNothing(): void {
        $app = self::app();
        $provider = $app->register(
            \Illuminate\Pagination\PaginationServiceProvider::class,
        );
        self::assertInstanceOf(
            \Illuminate\Pagination\PaginationServiceProvider::class,
            $provider,
        );
    }

    public function testConsoleSupportServiceProviderRegistersItsProviders(
    ): void {
        $app = self::app();
        $app->register(
            \Illuminate\Foundation\Providers\ConsoleSupportServiceProvider::class,
        );
        self::assertNotNull(
            $app->getProvider(
                \Illuminate\Foundation\Providers\ArtisanServiceProvider::class,
            ),
        );
        self::assertNotNull(
            $app->getProvider(
                \Illuminate\Database\MigrationServiceProvider::class,
            ),
        );
    }

    public async function testEventServiceProviderRegistersMappedListeners(
    ): Awaitable<void> {
        $app = self::app();
        $app->register(\Illuminate\Events\EventServiceProvider::class);
        $heard = new Ref(vec<string>[]);
        MappedEventServiceProvider::$heard = $heard;
        $app->register(MappedEventServiceProvider::class);
        \Illuminate\Support\Facades\Facade::setFacadeApplication($app);
        try {
            $app->boot();
            $events =
                $app->make<\HackCompat\Support\Facades\EventBinding>()->value;
            await $events->dispatch(new MappedEvent('first'));
            await $events->dispatch(new UnmappedEvent());
        } finally {
            \Illuminate\Support\Facades\Facade::clearResolvedInstances();
            \Illuminate\Support\Facades\Facade::setFacadeApplication(null);
        }
        self::assertSame(vec['first'], $heard->value);
    }

    public async function testTestingTransactionsManagerSkipsTheWrappingTransaction(
    ): Awaitable<void> {
        $manager =
            new \Illuminate\Foundation\Testing\DatabaseTransactionsManager(
                vec['default'],
            );
        $manager->begin('default', 1);
        $ran = new Ref(vec<string>[]);
        await $manager->addCallback(async () ==> {
            $ran->value[] = 'wrapper';
        });
        self::assertSame(vec['wrapper'], $ran->value);

        $manager->begin('default', 2);
        await $manager->addCallback(async () ==> {
            $ran->value[] = 'nested';
        });
        self::assertSame(vec['wrapper'], $ran->value);
        self::assertCount(1, $manager->callbackApplicableTransactions());

        await $manager->commit('default', 2, 1);
        self::assertSame(vec['wrapper', 'nested'], $ran->value);
        self::assertTrue($manager->afterCommitCallbacksShouldBeExecuted(1));
        self::assertFalse($manager->afterCommitCallbacksShouldBeExecuted(0));
    }

    public async function testPrecognitionCallableDispatcherDoesNotRunTheAction(
    ): Awaitable<void> {
        $ran = new Ref(false);
        $action = async (Request $_) ==> {
            $ran->value = true;
            return new Response('ran');
        };
        $route = new \Illuminate\Routing\Route(
            vec[\Hacklar\Method::GET],
            '/precognitive',
            $action,
        );
        $response = await (
            new \Illuminate\Foundation\Routing\PrecognitionCallableDispatcher()
        )->dispatch($route, Request::create('/precognitive'), $action);
        self::assertSame(204, $response->status());
        self::assertSame(
            'true',
            $response->headers['Precognition-Success'] ?? null,
        );
        self::assertFalse($ran->value);
    }

    public async function testPrecognitionControllerDispatcherChecksTheMethod(
    ): Awaitable<void> {
        $action = async (Request $_) ==> new Response('');
        $route = new \Illuminate\Routing\Route(
            vec[\Hacklar\Method::GET],
            '/precognitive',
            $action,
        );
        $dispatcher =
            new \Illuminate\Foundation\Routing\PrecognitionControllerDispatcher();
        $request = Request::create('/precognitive');
        $response = await $dispatcher->dispatch(
            $route,
            $request,
            new PrecognitiveController(),
            'store',
        );
        self::assertSame(204, $response->status());

        $message = null;
        try {
            await $dispatcher->dispatch(
                $route,
                $request,
                new PrecognitiveController(),
                'missing',
            );
        } catch (\RuntimeException $e) {
            $message = $e->getMessage();
        }
        self::assertSame(
            'Attempting to predict the outcome of the ['.
            nameof PrecognitiveController.
            '::missing()] method but the method is not defined.',
            $message,
        );
    }

    public async function testFakePendingBroadcastBroadcastsNothing(
    ): Awaitable<void> {
        $pending = new \Illuminate\Broadcasting\FakePendingBroadcast();
        self::assertSame($pending, $pending->via('pusher'));
        self::assertSame($pending, $pending->toOthers());
        await $pending->dispatch();
        self::assertInstanceOf(
            \Illuminate\Broadcasting\PendingBroadcast::class,
            $pending,
        );
    }

    public async function testFoundationUserAuthenticatesByKeyAndPassword(
    ): Awaitable<void> {
        $user = new \App\Models\DbtAuthUser(
            await \Illuminate\Database\Connectors\SQLiteConnector::open(
                ':memory:',
            ),
        );
        $user->setRawAttributes(dict[
            'id' => 7,
            'email' => 'taylor@example.com',
            'password' => 'hashed',
        ]);
        self::assertInstanceOf(\Illuminate\Foundation\Auth\User::class, $user);
        self::assertInstanceOf(
            \Illuminate\Contracts\Auth\Access\Authorizable::class,
            $user,
        );
        self::assertSame('id', $user->getAuthIdentifierName());
        self::assertSame('7', $user->getAuthIdentifier());
        self::assertSame('7', $user->getAuthIdentifierForBroadcasting());
        self::assertSame('password', $user->getAuthPasswordName());
        self::assertSame('hashed', $user->getAuthPassword());
    }
}

final class MappedEvent {
    public function __construct(public string $name) {}
}

final class UnmappedEvent {}

final class PrecognitiveController {
    public function store(): void {}
}

final class MappedEventServiceProvider
    extends \Illuminate\Foundation\Support\Providers\EventServiceProvider {
    public static ?Ref<vec<string>> $heard = null;

    <<__Override>>
    public function listens(
    ): dict<string, vec<\Illuminate\Events\EventCallback<mixed>>> {
        return dict[
            nameof MappedEvent => vec[
                async (mixed $event) ==> {
                    $heard = self::$heard;
                    if ($heard is nonnull && $event is MappedEvent)
                        $heard->value[] = $event->name;
                },
            ],
            nameof UnmappedEvent => vec[],
        ];
    }
}

<<__EntryPoint>>
async function laravel_integration_foundation_framework_class_ports_test(
): Awaitable<void> {
    await (new FrameworkClassPortsTest())->run();
}
