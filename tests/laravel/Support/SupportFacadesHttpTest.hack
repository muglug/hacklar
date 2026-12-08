namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Http\Client\Factory;
use type Illuminate\Support\Facades\{Facade, Http};

/**
 * Port of laravel/framework tests/Support/SupportFacadesHttpTest.php.
 *
 * The container cannot build an unbound class, so the factory is bound as
 * a non-shared binding, as Laravel's container builds a fresh one each
 * time. Requests are awaited. Every test is ported.
 */
final class SupportFacadesHttpTest extends TestCase {
    private Container $app;

    public function __construct() {
        $this->app = new Container();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->app = new Container();
        $this->app->bind<Factory>($_ ==> new Factory());
        Facade::setFacadeApplication($this->app);
    }

    <<__Override>>
    protected function tearDown(): void {
        Facade::clearResolvedInstances();
        Facade::setFacadeApplication(null);
    }

    public function testFacadeRootIsNotSharedByDefault(): void {
        self::assertNotSame(Http::getFacadeRoot(), $this->app->make<Factory>());
    }

    public async function testFacadeRootIsSharedWhenFaked(): Awaitable<void> {
        Http::fake(dict[
            'https://laravel.com' => Http::response('OK!'),
        ]);

        $factory = $this->app->make<Factory>();
        self::assertSame(
            'OK!',
            (await $factory->get('https://laravel.com'))->body(),
        );
    }

    public async function testFacadeRootIsSharedWhenFakedWithSequence(
    ): Awaitable<void> {
        Http::fakeSequence('laravel.com*')->push('OK!');

        $factory = $this->app->make<Factory>();
        self::assertSame(
            'OK!',
            (await $factory->get('https://laravel.com'))->body(),
        );
    }

    public async function testFacadeRootIsSharedWhenStubbingUrls(
    ): Awaitable<void> {
        Http::stubUrl('laravel.com', Http::response('OK!'));

        $factory = $this->app->make<Factory>();
        self::assertSame(
            'OK!',
            (await $factory->get('https://laravel.com'))->body(),
        );
    }

    public function testFacadeRootIsSharedWhenEnforcingFaking(): void {
        $client = Http::preventStrayRequests();

        self::assertSame($client, $this->app->make<Factory>());
    }

    public function testFacadeRootIsSharedWhenEnforcingFakingWithAllowedUrls(
    ): void {
        $client =
            Http::preventStrayRequests()->allowStrayRequests(vec['127.0.0.1']);

        self::assertSame($client, $this->app->make<Factory>());
    }

    public function test_can_set_prevents_to_prevents_stray_requests(): void {
        Http::preventStrayRequests(true);
        self::assertTrue(
            $this->app->make<Factory>()->preventingStrayRequests(),
        );
        self::assertTrue(Http::preventingStrayRequests());

        Http::preventStrayRequests(false);
        self::assertFalse(
            $this->app->make<Factory>()->preventingStrayRequests(),
        );
        self::assertFalse(Http::preventingStrayRequests());
    }
}

<<__EntryPoint>>
async function laravel_support_facades_http_test(): Awaitable<void> {
    await (new SupportFacadesHttpTest())->run();
}
