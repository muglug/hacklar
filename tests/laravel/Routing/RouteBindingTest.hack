namespace Hacklar\Test\Laravel\Routing;

use type Hacklar\{Method, RouteModelBinding};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\ModelNotFoundException;
use type Illuminate\Http\Response;
use type Illuminate\Routing\{Route, RouteBinding};

/**
 * Port of laravel/framework tests/Routing/RouteBindingTest.php.
 *
 * Laravel's forModel() takes the container and a model class and calls
 * its resolveRouteBinding() or, for a SoftDeletes model on a withTrashed()
 * route, resolveSoftDeletableRouteBinding(). Here the model's
 * RouteModelBinding carries both resolvers: the soft-deletable one is
 * added with withSoftDeletable().
 */
final class RouteBindingTest extends TestCase {
    public async function test_it_can_resolve_the_explicit_model_for_the_given_route(
    ): Awaitable<void> {
        $route = self::route();
        $callback = RouteBinding::forModel(ExplicitRouteBindingUser::binding());

        self::assertInstanceOf(
            ExplicitRouteBindingUser::class,
            await $callback('1', $route),
        );
    }

    public async function test_it_cannot_resolve_the_explicit_soft_deleted_model_for_the_given_route(
    ): Awaitable<void> {
        $route = self::route();
        $callback = RouteBinding::forModel(
            ExplicitRouteBindingSoftDeletableUser::binding(),
        );

        await self::assertThrowsAsync(
            ModelNotFoundException::class,
            () ==> $callback('1', $route),
        );
    }

    public async function test_it_can_resolve_the_explicit_soft_deleted_model_for_the_given_route_with_trashed(
    ): Awaitable<void> {
        $route = self::route()->withTrashed();
        $callback = RouteBinding::forModel(
            ExplicitRouteBindingSoftDeletableUser::binding(),
        );

        self::assertInstanceOf(
            ExplicitRouteBindingSoftDeletableUser::class,
            await $callback('1', $route),
        );
    }

    private static function route(): Route {
        return new Route(
            vec[Method::GET],
            '/users/{user}',
            async $_ ==> new Response(''),
        );
    }
}

final class ExplicitRouteBindingUser {
    public static function binding(): RouteModelBinding {
        return RouteModelBinding::forModel<ExplicitRouteBindingUser>(
            async ($_value, $_field) ==> new self(),
        );
    }
}

final class ExplicitRouteBindingSoftDeletableUser {
    public static function binding(): RouteModelBinding {
        return RouteModelBinding::forModel<
            ExplicitRouteBindingSoftDeletableUser,
        >(async ($_value, $_field) ==> null)
            ->withSoftDeletable<ExplicitRouteBindingSoftDeletableUser>(
                async ($_value, $_field) ==> new self(),
            );
    }
}

<<__EntryPoint>>
async function laravel_routing_route_binding_test(): Awaitable<void> {
    await (new RouteBindingTest())->run();
}
