namespace Hacklar\Test\Laravel\Integration\Routing;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Request;
use type Illuminate\Routing\Router;

/**
 * Port of laravel/framework tests/Integration/Routing/RouteRedirectTest.php.
 *
 * The Orchestra application is replaced by a router that dispatches the
 * request directly, and assertRedirect() compares the Location header
 * without its leading slash, as Laravel's comparison through url() does.
 * The data sets are a loop. The explicit binding returns the bound key
 * itself, since the redirect fills parameters from scalar route values
 * (Laravel asks the URL generator for the model's route key).
 *
 * Left out:
 * - The two data sets with two optional parameters: the router allows
 *   only the last parameter of a URI to be optional.
 * - testToActionHelper and testToRouteHelper: the to_action() and
 *   to_route() helpers are not ported.
 */
final class RouteRedirectTest extends TestCase {
    public async function testRouteRedirect(): Awaitable<void> {
        foreach (self::routeRedirectDataSets() as $name => $set) {
            list($redirectFrom, $redirectTo, $requestUri, $redirectUri) = $set;
            $router = new Router();
            $router->redirect($redirectFrom, $redirectTo, 301);

            $response =
                await $router->dispatch(new Request('GET', $requestUri));

            self::assertSame(301, $response->status, $name);
            self::assertSame(
                Str\trim_left($redirectUri, '/'),
                Str\trim_left($response->headers['Location'] ?? '', '/'),
                $name,
            );
        }
    }

    public static function routeRedirectDataSets(
    ): dict<string, (string, string, string, string)> {
        return dict[
            'route redirect with no parameters' =>
                tuple('from', 'to', '/from', '/to'),
            'route redirect with one parameter' =>
                tuple('from/{param}/{param2?}', 'to', '/from/value1', '/to'),
            'route redirect with two parameters' => tuple(
                'from/{param}/{param2?}',
                'to',
                '/from/value1/value2',
                '/to',
            ),
            'route redirect with one parameter replacement' => tuple(
                'users/{user}/repos',
                'members/{user}/repos',
                '/users/22/repos',
                '/members/22/repos',
            ),
            'route redirect with two parameter replacements' => tuple(
                'users/{user}/repos/{repo}',
                'members/{user}/projects/{repo}',
                '/users/22/repos/laravel-framework',
                '/members/22/projects/laravel-framework',
            ),
            'route redirect with non existent optional parameter replacements' =>
                tuple('users/{user?}', 'members/{user?}', '/users', '/members'),
            'route redirect with existing parameter replacements' => tuple(
                'users/{user?}',
                'members/{user?}',
                '/users/22',
                '/members/22',
            ),
        ];
    }

    public async function testRouteRedirectWithExplicitRouteModelBinding(
    ): Awaitable<void> {
        $router = new Router();
        $router->redirect('users/{user}', 'users/{user}/overview');
        $router->bind('user', async ($_id, $_route) ==> '999');

        $response = await $router->dispatch(new Request('GET', '/users/1'));

        self::assertSame(302, $response->status);
        self::assertSame(
            'users/999/overview',
            Str\trim_left($response->headers['Location'] ?? '', '/'),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_routing_route_redirect_test(
): Awaitable<void> {
    await (new RouteRedirectTest())->run();
}
