namespace Hacklar\Test;

use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Events\DiagnosingHealth;
use type Illuminate\Foundation\Exceptions\Handler as ExceptionHandler;
use type Illuminate\Http\{Request, Response};
use type Hacklar\{HttpLifecycleEvents};
use type HackCompat\{Handler};

<<__EntryPoint>>
async function test_health_check_response(): Awaitable<void> {
    $request = Request::capture();
    $reportCount = new \HH\Lib\Ref(0);
    $diagnosisCount = new \HH\Lib\Ref(0);
    $errors = new ExceptionHandler($request->header('x-debug') === '1');
    $errors->reportUsing(($_, $_error) ==> {
        $reportCount->value++;
    });

    $app = Application::configure(null, $errors)
        ->withMaintenance(
            () ==> $request->header('x-down') === '1'
                ? Response::json(shape('message' => 'maintenance'), 503)
                : null,
        )
        ->withMiddleware(async (Request $active, Handler $next) ==> {
            $response = await $next($active);
            $response->headers['X-Diagnoses'] = (string)$diagnosisCount->value;
            $response->headers['X-Diagnostic-Reports'] =
                (string)$reportCount->value;
            return $response;
        })
        ->withRouting(
            ($routes, $_services) ==> {
                $routes->get('/work', async $_ ==> new Response(200, 'work'));
            },
            shape('health' => '/probe'),
        )
        ->create();
    $app->service<HttpLifecycleEvents>()
        ->diagnostics
        ->listen(
            async (DiagnosingHealth $_) ==> {
                await \HH\Asio\usleep(10);
                $diagnosisCount->value++;
                if ($request->header('x-fail') === '1')
                    throw new \RuntimeException('diagnostic private detail');
            },
        );

    await $app->handleRequest($request);
}
