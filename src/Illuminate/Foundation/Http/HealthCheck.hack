namespace Illuminate\Foundation\Http;

use type Facebook\XHP\HTML\{h1, main};
use type Illuminate\Foundation\Events\DiagnosingHealth;
use type Illuminate\Foundation\Exceptions\Handler;
use type Illuminate\Http\{Request, Response};
use type Hacklar\{HttpLifecycleEvents, View};
use type Laravel\Head\Head;

final class HealthCheck {
    public function __construct(
        private HttpLifecycleEvents $events,
        private Handler $errors,
    ) {}

    public async function handle(Request $request): Awaitable<Response> {
        $healthy = true;
        try {
            await $this->events->diagnostics->dispatch(new DiagnosingHealth());
        } catch (\Throwable $error) {
            if ($this->errors->isDebugging()) throw $error;
            $this->errors->report($request, $error);
            $healthy = false;
        }

        $status = $healthy ? 200 : 500;
        if ($request->expectsJson())
            return Response::json(
                shape('status' => $healthy ? 'up' : 'down'),
                $status,
            );

        $title =
            $healthy ? 'Application up' : 'Application experiencing problems';
        $response =
            await View::page(new Head($title), <main><h1>{$title}</h1></main>);
        $response->status = $status;
        return $response;
    }
}
