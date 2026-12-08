namespace Hacklar\Test;

use namespace HH\Lib\C;
use type HH\Lib\Ref;
use type Illuminate\Contracts\Http\Kernel as HttpKernel;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Bootstrap\{BootProviders, RegisterProviders};
use type Illuminate\Foundation\Http\Kernel;
use type Illuminate\Http\{Request, Response};
use type Hacklar\{HttpError};
use type HackCompat\{Handler};
use type Hacklar\Test\Support\FeatureTest;

final class RecordingHttpKernel implements HttpKernel {
    public vec<Request> $handled = vec[];
    public vec<(Request, Response, string)> $terminated = vec[];

    public function __construct(private Kernel $delegate) {}

    public function bootstrap(): void {
        $this->delegate->bootstrap();
    }

    public function handle(Request $request): Awaitable<Response> {
        $this->handled[] = $request;
        if ($request->path === '/unexpected-failure') {
            throw new \DomainException('kernel handle failed');
        }
        return $this->delegate->handle($request);
    }

    public function terminate(
        Request $request,
        Response $response,
    ): Awaitable<void> {
        $buffer = \ob_get_contents();
        $this->terminated[] =
            tuple($request, $response, $buffer is string ? $buffer : '');
        return $this->delegate->terminate($request, $response);
    }

    public function getApplication(): Application {
        return $this->delegate->getApplication();
    }
}

<<__EntryPoint>>
async function http_kernel_test(): Awaitable<void> {
    await default_http_kernel_contract();
    await http_kernel_client_contract();
    echo "HTTP kernel lifecycle OK\n";
}

async function default_http_kernel_contract(): Awaitable<void> {
    $trace = new Ref<vec<string>>(vec[]);
    $app = Application::configure()
        ->withMiddleware(async (Request $request, Handler $next) ==> {
            $trace->value[] = 'middleware '.$request->path;
            $response = await $next($request);
            $response->headers['X-Middleware'] = 'applied';
            return $response;
        })
        ->withRouting(($router, $_services) ==> {
            $router->get('/handle', async $request ==> {
                $trace->value[] = 'handle';
                $request->deferred->push(async () ==> {
                    $trace->value[] = 'deferred';
                });
                return new Response('response body', 200);
            });
            $router->get('/failure', async $_ ==> {
                throw new HttpError(418, 'test route failure');
            });
        })
        ->create();
    $app->afterBootstrapping(RegisterProviders::class, $_ ==> {
        $trace->value[] = 'registered';
    });
    $app->afterBootstrapping(BootProviders::class, $_ ==> {
        $trace->value[] = 'booted';
    });

    $kernel = $app->service<Kernel>();
    $contract = $app->service<HttpKernel>();
    invariant(
        $kernel === $contract && $contract->getApplication() === $app,
        'The contract resolves the shared kernel for the application',
    );
    $contract->bootstrap();
    $contract->bootstrap();
    $request = new Request('GET', '/handle');
    $direct = await $contract->handle($request);
    invariant(
        $trace->value ===
            vec['registered', 'booted', 'middleware /handle', 'handle'] &&
            ($direct->headers['X-Middleware'] ?? null) === 'applied',
        'Kernel handle retains one ordered bootstrap and the application middleware',
    );
    $slow = new \HH\Lib\Ref(vec<string>[]);
    $kernel->whenRequestLifecycleIsLongerThan(
        0,
        ($_started, $handled, $response) ==> {
            $slow->value[] = $handled->path().' '.(string)$response->status;
        },
    );
    $kernel->whenRequestLifecycleIsLongerThan(60000, ($_, $_, $_) ==> {
        $slow->value[] = 'never';
    });
    $startedAt = $kernel->requestStartedAt($request);
    await $contract->terminate($request, $direct);
    await $contract->terminate($request, $direct);
    invariant(
        $startedAt is nonnull &&
            $kernel->requestStartedAt($request) is null &&
            $slow->value === vec['handle 200'],
        'Slow request handlers run once at termination',
    );
    invariant(
        C\count($trace->value) === 5 && C\lastx($trace->value) === 'deferred',
        'Termination drains existing deferred work once',
    );

    $error = await $app->handle(new Request('GET', '/failure'));
    invariant(
        $error->status === 418 &&
            C\lastx($trace->value) === 'middleware /failure',
        'Direct application handling keeps the existing exception boundary',
    );

    $trace->value = vec[];
    $sent = await capture_kernel_response($app, new Request('GET', '/handle'));
    invariant(
        $sent === 'response body' &&
            $trace->value === vec['middleware /handle', 'handle', 'deferred'],
        'The default public lifecycle sends the response and runs termination',
    );

    $probe = new RecordingHttpKernel($kernel);
    $probe->bootstrap();
    $app->withServices($services ==> $services->instance<HttpKernel>($probe));
    $replacementRequest = new Request('GET', '/handle');
    $replacementBody = await capture_kernel_response($app, $replacementRequest);
    list($handledRequest, $handledResponse, $bytesBeforeTermination) =
        C\firstx($probe->terminated);
    invariant(
        $probe->getApplication() === $app &&
            $probe->handled === vec[$replacementRequest] &&
            C\count($probe->terminated) === 1 &&
            $handledRequest === $replacementRequest &&
            $handledResponse->body === 'response body' &&
            $bytesBeforeTermination === 'response body' &&
            $replacementBody === $bytesBeforeTermination,
        'Application resolves the bound kernel and sends before termination',
    );
}

async function capture_kernel_response(
    Application $app,
    Request $request,
): Awaitable<string> {
    \ob_start();
    try {
        await $app->handleRequest($request);
    } finally {
        $buffer = \ob_get_clean();
    }
    return $buffer as string;
}

async function http_kernel_client_contract(): Awaitable<void> {
    $deferred = new Ref(0);
    $probeSlot = new Ref<?RecordingHttpKernel>(null);
    $client = await FeatureTest::create(vec[], $_db ==> {
        $app = Application::configure()->withRouting(($router, $_) ==> {
            $router->get('/deferred', async $request ==> {
                $request->deferred->push(async () ==> {
                    $deferred->value++;
                });
                return new Response('client response', 200);
            });
        })
            ->create();
        $probe = new RecordingHttpKernel($app->service<Kernel>());
        $app->withServices(
            $services ==> $services->instance<HttpKernel>($probe),
        );
        $probeSlot->value = $probe;
        return $app;
    });

    try {
        $probe = $probeSlot->value as nonnull;
        $first = await $client->json('GET', '/deferred');
        $second = await $client->json('GET', '/deferred');
        invariant(
            $first->getContent() === 'client response' &&
                $second->getContent() === 'client response' &&
                $deferred->value === 2 &&
                C\count($probe->terminated) === 2 &&
                $probe->terminated[0][1] === $first->baseResponse &&
                $probe->terminated[1][1] === $second->baseResponse &&
                $probe->terminated[0][2] === '' &&
                $probe->terminated[1][2] === '',
            'The test client terminates each returned response once without sending it',
        );

        try {
            $failure = await $client->json('GET', '/unexpected-failure');
            invariant_violation(
                'Unexpected fallback response %d',
                $failure->status(),
            );
        } catch (\DomainException $error) {
            invariant(
                $error->getMessage() === 'kernel handle failed' &&
                    C\count($probe->terminated) === 2 &&
                    $deferred->value === 2,
                'A failed handle leaves termination pending',
            );
        }
    } finally {
        await $client->close();
    }
}
