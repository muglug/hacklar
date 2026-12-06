namespace Illuminate\Foundation\Http;

use type Illuminate\Contracts\Http\Kernel as HttpKernel;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Events\Terminating;
use type Illuminate\Foundation\Http\Events\RequestHandled;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Pagination\PaginationState;
use type Hacklar\HttpLifecycleEvents;

final class Kernel implements HttpKernel {
    public function __construct(private Application $app) {}

    public function bootstrap(): void {
        $this->app->bootstrapHttp();
    }

    public function handle(Request $request): Awaitable<Response> {
        return $this->app->runWithModelEvents(
            () ==> PaginationState::resolveUsing($request, async () ==> {
                $response = await $this->app->handle($request);
                await $this->app
                    ->service<HttpLifecycleEvents>()
                    ->dispatcher
                    ->dispatch(new RequestHandled($request, $response));
                return $response;
            }),
        );
    }

    public function terminate(
        Request $request,
        Response $response,
    ): Awaitable<void> {
        return $this->app->runWithModelEvents(
            () ==> PaginationState::resolveUsing($request, async () ==> {
                await $this->app
                    ->service<HttpLifecycleEvents>()
                    ->dispatcher
                    ->dispatch(new Terminating());
                await $this->terminateMiddleware($request, $response);
                await $request->deferred->run();
                await $this->app->terminate();
            }),
        );
    }

    protected async function terminateMiddleware(
        Request $request,
        Response $response,
    ): Awaitable<void> {
        foreach ($request->middlewareStack->terminators() as $middleware) {
            await $middleware->terminate($request, $response);
        }
    }

    public function getApplication(): Application {
        return $this->app;
    }
}
