namespace Illuminate\Foundation\Http;

use type Illuminate\Contracts\Http\Kernel as HttpKernel;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};

final class Kernel implements HttpKernel {
    public function __construct(private Application $app) {}

    public function bootstrap(): void {
        $this->app->bootstrapHttp();
    }

    public function handle(Request $request): Awaitable<Response> {
        return $this->app->handle($request);
    }

    public function terminate(
        Request $request,
        Response $response,
    ): Awaitable<void> {
        return $request->deferred->run();
    }

    public function getApplication(): Application {
        return $this->app;
    }
}
