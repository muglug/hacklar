namespace Hacklar\Test\Laravel\Integration\Routing;

use type Hacklar\RouteModelBinding;
use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Http\{Request, Response};

enum ImplicitBackedEnumRouteBindingCategory: string as string {
    People = 'people';
    Fruits = 'fruits';
}

/**
 * Port of laravel/framework
 * tests/Integration/Routing/ImplicitBackedEnumRouteBindingTest.php.
 *
 * Laravel binds the enum from the route closure's parameter type; a Hack
 * route names it with bindModels() and RouteModelBinding::forEnum(). An
 * unknown case throws BackedEnumCaseNotFoundException, which the exception
 * handler renders as a 404, as in Laravel. The closure's default case is
 * the handler's fallback for the missing optional parameter. Laravel's
 * fromCode() static is a function on the test enum here.
 *
 * Left out: testWithRouteCachingEnabled (route caching is not ported).
 * The 'web' middleware group is left off the routes; it plays no part in
 * the binding.
 */
final class ImplicitBackedEnumRouteBindingTest extends ApplicationTestCase {
    public async function testWithoutRouteCachingEnabled(): Awaitable<void> {
        $router = $this->app->router();
        $enum = () ==> dict[
            'category' => RouteModelBinding::forEnum(
                ImplicitBackedEnumRouteBindingCategory::class,
            ),
        ];
        $router->post('/categories/{category}', self::echoCategory('category'))
            ->bindModels($enum());
        $router->post(
            '/categories-default/{category?}',
            self::echoCategory('category'),
        )
            ->bindModels($enum());
        $router->bind(
            'categoryCode',
            async ($code, $_route) ==> {
                $category = implicit_backed_enum_category_from_code($code);
                if ($category is null) {
                    $this->app->abort(404);
                }
                return $category;
            },
        );
        $router->post(
            '/categories-code/{categoryCode}',
            self::echoCategory('categoryCode'),
        );

        (await $this->post('/categories/fruits'))->assertSee('fruits');
        (await $this->post('/categories/people'))->assertSee('people');
        (await $this->post('/categories/cars'))->assertNotFound();
        (await $this->post('/categories-default/'))->assertSee('fruits');
        (await $this->post('/categories-default/people'))->assertSee('people');
        (await $this->post('/categories-default/fruits'))->assertSee('fruits');
        (await $this->post('/categories-code/c01'))->assertSee('people');
        (await $this->post('/categories-code/c02'))->assertSee('fruits');
        (await $this->post('/categories-code/00'))->assertNotFound();
    }

    private static function echoCategory(string $parameter): (function(
        Request,
    ): Awaitable<Response>) {
        return async (Request $request): Awaitable<Response> ==> {
            $category = $request->route()?->parameter($parameter)
                as ?ImplicitBackedEnumRouteBindingCategory ??
                ImplicitBackedEnumRouteBindingCategory::Fruits;
            return new Response($category);
        };
    }
}

function implicit_backed_enum_category_from_code(
    string $code,
): ?ImplicitBackedEnumRouteBindingCategory {
    switch ($code) {
        case 'c01':
            return ImplicitBackedEnumRouteBindingCategory::People;
        case 'c02':
            return ImplicitBackedEnumRouteBindingCategory::Fruits;
        default:
            return null;
    }
}

<<__EntryPoint>>
async function laravel_integration_routing_implicit_backed_enum_route_binding_test(
): Awaitable<void> {
    await (new ImplicitBackedEnumRouteBindingTest())->run();
}
