namespace Hacklar\Test\Laravel\Integration\Routing;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Auth\Access\Gate;
use type Illuminate\Auth\Middleware\Authorize;
use type Illuminate\Http\Response;

enum RouteCanBackedEnumTestAbility: string as string {
    AccessRoute = 'access-route';
    NotAccessRoute = 'not-access-route';
}

/**
 * Port of laravel/framework tests/Integration/Routing/RouteCanBackedEnumTest.php.
 *
 * Laravel's can() adds the middleware string 'can:ability'; the Hack
 * route's can() takes the Authorize middleware over a typed gate, so the
 * assertions on $route->middleware() are left out. Laravel's
 * fn (?User $user) abilities allow guests, which is
 * defineAllowingGuests() here.
 */
final class RouteCanBackedEnumTest extends ApplicationTestCase {
    public async function testSimpleRouteWithStringBackedEnumCanAbilityGuestForbiddenThroughTheFramework(
    ): Awaitable<void> {
        $gate = (new Gate<null>(() ==> null))->defineAllowingGuests(
            RouteCanBackedEnumTestAbility::NotAccessRoute,
            ($_, $_) ==> false,
        );
        self::assertArrayHasKey('not-access-route', $gate->abilities());

        $this->app
            ->router()
            ->get('/', async $_ ==> new Response('Hello World'))
            ->can(
                RouteCanBackedEnumTestAbility::NotAccessRoute,
                new Authorize($gate, $_ ==> null),
            );

        $response = await $this->get('/');
        $response->assertForbidden();
    }

    public async function testSimpleRouteWithStringBackedEnumCanAbilityGuestAllowedThroughTheFramework(
    ): Awaitable<void> {
        $gate = (new Gate<null>(() ==> null))->defineAllowingGuests(
            RouteCanBackedEnumTestAbility::AccessRoute,
            ($_, $_) ==> true,
        );
        self::assertArrayHasKey('access-route', $gate->abilities());

        $this->app
            ->router()
            ->get('/', async $_ ==> new Response('Hello World'))
            ->can(
                RouteCanBackedEnumTestAbility::AccessRoute,
                new Authorize($gate, $_ ==> null),
            );

        $response = await $this->get('/');
        $response->assertOk();
        $response->assertContent('Hello World');
    }
}

<<__EntryPoint>>
async function laravel_integration_routing_route_can_backed_enum_test(
): Awaitable<void> {
    await (new RouteCanBackedEnumTest())->run();
}
