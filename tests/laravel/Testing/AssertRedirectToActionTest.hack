namespace Hacklar\Test\Laravel\Testing;

use type Hacklar\ControllerAction;
use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Http\{RedirectResponse, Response};
use type Illuminate\Routing\UrlGenerator;

/**
 * Port of laravel/framework tests/Testing/AssertRedirectToActionTest.php.
 *
 * Hack differences:
 * - The application is ApplicationTestCase's rather than Testbench's.
 *   Routes are registered on its router with their leading slash, and
 *   the URL generator takes the router to resolve actions.
 * - Controller routes are Hacklar\ControllerAction values naming the
 *   controller class and method, as routes are not dispatched to
 *   controller methods by reflection; TestActionController is a plain
 *   class, as Illuminate\Routing\Controller is not ported.
 * - Action parameters are dict<string, string>, so the id is '123'.
 * - There are no facades to reset in tearDown.
 */
final class AssertRedirectToActionTest extends ApplicationTestCase {
    private ?UrlGenerator $urlGenerator = null;

    <<__Override>>
    protected function setUp(): void {
        $router = $this->app->router();
        $router->get(
            '/controller/index',
            new ControllerAction(
                TestActionController::class,
                'index',
                async $_ ==> new Response(TestActionController::index()),
                vec[],
            ),
        );
        $router->get(
            '/controller/show/{id}',
            new ControllerAction(
                TestActionController::class,
                'show',
                async $request ==> new Response(
                    TestActionController::show(
                        (string)(
                            $request->route()?->parameter('id') as ?arraykey
                        ),
                    ),
                ),
                vec[],
            ),
        );
        $router->get(
            '/redirect-to-index',
            async $_ ==> new RedirectResponse(
                ($this->urlGenerator as nonnull)->action(
                    $router,
                    tuple(TestActionController::class, 'index'),
                ),
            ),
        );
        $router->get(
            '/redirect-to-show',
            async $_ ==> new RedirectResponse(
                ($this->urlGenerator as nonnull)->action(
                    $router,
                    tuple(TestActionController::class, 'show'),
                    dict['id' => '123'],
                ),
            ),
        );
        $this->urlGenerator = $this->app->get<UrlGenerator>();
    }

    public async function testAssertRedirectToActionWithoutParameters(
    ): Awaitable<void> {
        (await $this->get('redirect-to-index'))
            ->assertRedirectToAction(
                tuple(TestActionController::class, 'index'),
            );
    }

    public async function testAssertRedirectToActionWithParameters(
    ): Awaitable<void> {
        (await $this->get('redirect-to-show'))->assertRedirectToAction(
            tuple(TestActionController::class, 'show'),
            dict['id' => '123'],
        );
    }
}

final class TestActionController {
    public static function index(): string {
        return 'ok';
    }

    public static function show(string $id): string {
        return 'id: '.$id;
    }
}

<<__EntryPoint>>
async function laravel_testing_assert_redirect_to_action_test(
): Awaitable<void> {
    await (new AssertRedirectToActionTest())->run();
}
