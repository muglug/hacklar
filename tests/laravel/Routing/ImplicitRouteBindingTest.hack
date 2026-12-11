namespace Hacklar\Test\Laravel\Routing;

use type Hacklar\{Method, RouteModelBinding};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{ImplicitRouteBinding, Route};
use type Illuminate\Routing\Exceptions\BackedEnumCaseNotFoundException;

enum ImplicitRouteBindingCategory: string as string {
    People = 'people';
    Fruits = 'fruits';
}

/**
 * Port of laravel/framework tests/Routing/ImplicitRouteBindingTest.php.
 *
 * Laravel reads the bound type from the route closure's parameter types by
 * reflection; a Hack route names its bindings with bindModels(), where
 * RouteModelBinding::forEnum() binds a backed enum and forModel() a model.
 * Hack enums are their values, so the bound parameter is the case's value.
 *
 * Left out: test_it_does_not_resolve_implicit_non_backed_enum_route_bindings_for_the_given_route
 * (Hack has no pure enums; every enum is backed).
 */
final class ImplicitRouteBindingTest extends TestCase {
    public async function test_it_can_resolve_the_implicit_backed_enum_route_bindings_for_the_given_route(
    ): Awaitable<void> {
        $route = self::route('/test/{category}', 'fruits');

        await ImplicitRouteBinding::resolveForRoute($route);

        self::assertSame(
            ImplicitRouteBindingCategory::Fruits,
            $route->parameter('category'),
        );
    }

    public async function test_it_can_resolve_the_implicit_backed_enum_route_bindings_for_the_given_route_with_optional_parameter(
    ): Awaitable<void> {
        $route = self::route('/test/{category?}', 'fruits');

        await ImplicitRouteBinding::resolveForRoute($route);

        self::assertSame(
            ImplicitRouteBindingCategory::Fruits,
            $route->parameter('category'),
        );
    }

    public async function test_it_handles_optional_implicit_backed_enum_route_bindings_for_the_given_route_with_optional_parameter(
    ): Awaitable<void> {
        $route = self::route('/test/{category?}', null);

        await ImplicitRouteBinding::resolveForRoute($route);

        self::assertNull($route->parameter('category'));
    }

    public async function test_implicit_backed_enum_internal_exception(
    ): Awaitable<void> {
        $route = self::route('/test/{category}', 'cars');

        try {
            await ImplicitRouteBinding::resolveForRoute($route);
            self::fail('Expected a BackedEnumCaseNotFoundException.');
        } catch (BackedEnumCaseNotFoundException $e) {
            self::assertSame(
                'Case [cars] not found on Backed Enum ['.
                nameof ImplicitRouteBindingCategory.
                '].',
                $e->getMessage(),
            );
        }
    }

    public async function test_it_can_resolve_the_implicit_model_route_bindings_for_the_given_route(
    ): Awaitable<void> {
        $user = new ImplicitRouteBindingUser();
        $route = (
            new Route(
                vec[Method::GET],
                '/test/{user}',
                async $_ ==> new Response(''),
            )
        )->bindModels(dict['user' => ImplicitRouteBindingUser::binding()]);
        $route->bind(new Request('GET', '/test/1'));
        $route->setParameter('user', $user);

        await ImplicitRouteBinding::resolveForRoute($route);

        self::assertSame($user, $route->parameter('user'));
    }

    private static function route(string $uri, ?string $value): Route {
        $route =
            (new Route(vec[Method::GET], $uri, async $_ ==> new Response('')))
                ->bindModels(dict[
                    'category' => RouteModelBinding::forEnum(
                        ImplicitRouteBindingCategory::class,
                    ),
                ]);
        $route->bind(
            new Request('GET', $value is null ? '/test' : '/test/'.$value),
        );
        return $route;
    }
}

final class ImplicitRouteBindingUser {
    public static function binding(): RouteModelBinding {
        return RouteModelBinding::forModel<ImplicitRouteBindingUser>(
            async ($_value, $_field) ==> {
                throw new \RuntimeException('A bound model is not resolved.');
            },
        );
    }
}

<<__EntryPoint>>
async function laravel_routing_implicit_route_binding_test(): Awaitable<void> {
    await (new ImplicitRouteBindingTest())->run();
}
