namespace Hacklar\Test;

use type Illuminate\Foundation\Application;
use type Illuminate\Http\Request;
use type Illuminate\Routing\Router;
use type TestControllers\{GreetingController, GuardedController};

// Route::controller(Controller::class) with string actions, through the
// registry bin/controller-actions generates (tests/fixtures/controllers).
<<__EntryPoint>>
async function controller_actions_tests(): Awaitable<void> {
    $app = Application::configure()
        ->withRouting(($router, $services) ==> {
            $services->instance<\TestControllers\Greeting>(
                new \TestControllers\Greeting('Hello'),
            );
            $services->instance<\Hacklar\ControllerActionRegistry>(
                new \TestControllers\ControllerActions(),
            );
            $router->controller(GreetingController::class)
                ->group((Router $group) ==> {
                    $group->get('/greet', 'index');
                    $group->get('/greet/{name}', 'show');
                    $group->post('/leave', 'leave');
                    $group->fallback('index');
                });
            $router->controller(GuardedController::class)
                ->group((Router $group) ==> {
                    $group->get('/secret', 'secret');
                });
            try {
                $router->controller(GreetingController::class)
                    ->group((Router $group) ==> {
                        $group->get('/format', 'format');
                    });
                invariant_violation('A method that is not an action must fail');
            } catch (\InvalidArgumentException $error) {
                invariant(
                    \HH\Lib\Str\ends_with($error->getMessage(), '@format'),
                    'Unregistered action names the method',
                );
            }
            try {
                $router->controller(\stdClass::class);
                invariant_violation('An unknown controller must fail');
            } catch (\InvalidArgumentException $error) {
                invariant(
                    $error->getMessage() ===
                        'Controller [stdClass] has no generated actions.',
                    'Unknown controller message',
                );
            }
        })
        ->create();

    $index = await $app->handle(new Request('GET', '/greet'));
    invariant($index->getContent() === 'Hello', 'Sync action runs');
    $slashed = await $app->handle(new Request('GET', '/greet/Taylor/'));
    invariant(
        $slashed->getContent() === 'Hello Taylor',
        'A trailing slash matches the route, as in Laravel',
    );
    $show = await $app->handle(new Request('GET', '/greet/Taylor'));
    invariant(
        $show->getContent() === 'Hello Taylor',
        'Async action gets the request',
    );
    $leave = await $app->handle(new Request('POST', '/leave'));
    invariant(
        $leave->getStatusCode() === 302 &&
            ($leave->headers['Location'] ?? '') === '/bye',
        'Redirect action',
    );
    $fallback = await $app->handle(new Request('GET', '/nowhere/at/all'));
    invariant(
        $fallback->getContent() === 'Hello',
        'Fallback takes a string action',
    );
    $secret = await $app->handle(new Request('GET', '/secret'));
    invariant(
        $secret->getContent() === 'secret',
        'HasMiddleware controller action',
    );

    try {
        (new Router())->controller(GreetingController::class);
        invariant_violation('A router without a registry must fail');
    } catch (\InvalidArgumentException $error) {
        invariant(
            \HH\Lib\Str\contains(
                $error->getMessage(),
                'bin/controller-actions',
            ),
            'Missing registry message',
        );
    }
    echo "controller actions ok\n";
}
