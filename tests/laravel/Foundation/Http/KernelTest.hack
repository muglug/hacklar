namespace Hacklar\Test\Laravel\Foundation\Http;

use type HackCompat\Handler;
use type Hacklar\{
    HttpLifecycleEvents,
    MiddlewareReference,
    TerminableMiddleware,
};
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Events\Terminating;
use type Illuminate\Foundation\Http\Kernel;
use type Illuminate\Http\{Request, Response};

/**
 * Port of laravel/framework tests/Foundation/Http/KernelTest.php.
 *
 * Hack differences: the kernel edits the application's global stack and
 * its router's groups, aliases and priority, so it takes only the
 * application. Middleware are typed entries rather than class strings,
 * and the router starts with no priority list (Laravel's default lists
 * the framework middleware classes); the priority cases therefore start
 * from a list of references named like Laravel's defaults and check where
 * the new entry lands. The terminating listener goes on the
 * HttpLifecycleEvents dispatcher, and the terminable middleware is an
 * instance in the global stack in place of a container binding name.
 * Terminable middleware are the ones the request ran through, so the
 * terminating case handles the request before terminating it.
 */
final class KernelTest extends TestCase {
    public function testGetMiddlewareGroups(): void {
        self::assertSame(dict[], self::kernel()->getMiddlewareGroups());
    }

    public function testGetRouteMiddleware(): void {
        self::assertSame(dict[], self::kernel()->getRouteMiddleware());
    }

    public function testGetMiddlewarePriority(): void {
        $kernel = self::kernel();
        self::assertSame(vec[], $kernel->getMiddlewarePriority());

        $kernel->setMiddlewarePriority(self::priority());

        self::assertSame(
            self::names(self::priority()),
            self::names($kernel->getMiddlewarePriority()),
        );
    }

    public function testAddToMiddlewarePriorityAfter(): void {
        $kernel = self::kernel()->setMiddlewarePriority(self::priority());

        $kernel->addToMiddlewarePriorityAfter(
            vec[
                self::ref('EncryptCookies'),
                self::ref('AuthenticatesRequests'),
            ],
            self::ref('ValidateSignature'),
        );

        self::assertSame(
            vec[
                'HandlePrecognitiveRequests',
                'EncryptCookies',
                'AddQueuedCookiesToResponse',
                'StartSession',
                'ShareErrorsFromSession',
                'AuthenticatesRequests',
                'ValidateSignature',
                'ThrottleRequests',
                'ThrottleRequestsWithRedis',
                'AuthenticatesSessions',
                'SubstituteBindings',
                'Authorize',
            ],
            self::names($kernel->getMiddlewarePriority()),
        );
    }

    public function testAddToMiddlewarePriorityAfterFirstMiddleware(): void {
        $kernel = self::kernel()->setMiddlewarePriority(self::priority());

        $kernel->addToMiddlewarePriorityAfter(
            vec[self::ref('HandlePrecognitiveRequests')],
            self::ref('ValidateSignature'),
        );

        self::assertSame(
            vec[
                'HandlePrecognitiveRequests',
                'ValidateSignature',
                'EncryptCookies',
                'AddQueuedCookiesToResponse',
                'StartSession',
                'ShareErrorsFromSession',
                'AuthenticatesRequests',
                'ThrottleRequests',
                'ThrottleRequestsWithRedis',
                'AuthenticatesSessions',
                'SubstituteBindings',
                'Authorize',
            ],
            self::names($kernel->getMiddlewarePriority()),
        );
    }

    public function testAddToMiddlewarePriorityAfterAdjacentMiddleware(): void {
        $kernel = self::kernel()->setMiddlewarePriority(self::priority());

        $kernel->addToMiddlewarePriorityAfter(
            vec[
                self::ref('EncryptCookies'),
                self::ref('AddQueuedCookiesToResponse'),
            ],
            self::ref('ValidateSignature'),
        );

        self::assertSame(
            vec[
                'HandlePrecognitiveRequests',
                'EncryptCookies',
                'AddQueuedCookiesToResponse',
                'ValidateSignature',
                'StartSession',
                'ShareErrorsFromSession',
                'AuthenticatesRequests',
                'ThrottleRequests',
                'ThrottleRequestsWithRedis',
                'AuthenticatesSessions',
                'SubstituteBindings',
                'Authorize',
            ],
            self::names($kernel->getMiddlewarePriority()),
        );
    }

    public function testAddToMiddlewarePriorityBefore(): void {
        $kernel = self::kernel()->setMiddlewarePriority(self::priority());

        $kernel->addToMiddlewarePriorityBefore(
            vec[
                self::ref('EncryptCookies'),
                self::ref('AuthenticatesRequests'),
            ],
            self::ref('ValidateSignature'),
        );

        self::assertSame(
            vec[
                'HandlePrecognitiveRequests',
                'ValidateSignature',
                'EncryptCookies',
                'AddQueuedCookiesToResponse',
                'StartSession',
                'ShareErrorsFromSession',
                'AuthenticatesRequests',
                'ThrottleRequests',
                'ThrottleRequestsWithRedis',
                'AuthenticatesSessions',
                'SubstituteBindings',
                'Authorize',
            ],
            self::names($kernel->getMiddlewarePriority()),
        );
    }

    public async function testItTriggersTerminatingEvent(): Awaitable<void> {
        $called = new Ref(vec<string>[]);
        $app = new Application((string)\sys_get_temp_dir());
        $kernel = new Kernel($app);
        $kernel->setGlobalMiddleware(vec[new KernelTestTerminable($called)]);
        $app->get<HttpLifecycleEvents>()
            ->dispatcher
            ->listen(async $event ==> {
                if ($event is Terminating)
                    $called->value[] = 'terminating event';
                return null;
            });
        $app->terminating(async () ==> {
            $called->value[] = 'terminating callback';
        });

        $app->router()->get('/', async $_ ==> new Response(''));
        $request = Request::create('/');
        $response = await $kernel->handle($request);
        await $kernel->terminate($request, $response);

        self::assertSame(
            vec[
                'terminating event',
                'terminating middleware',
                'terminating callback',
            ],
            $called->value,
        );
    }

    // Hack addition: setApplication() replaces the kernel's application.
    public function testSetApplication(): void {
        $kernel = self::kernel();
        $app = new Application((string)\sys_get_temp_dir());

        self::assertSame($kernel, $kernel->setApplication($app));
        self::assertSame($app, $kernel->getApplication());
    }

    private static function kernel(): Kernel {
        return new Kernel(new Application((string)\sys_get_temp_dir()));
    }

    private static function ref(string $name): MiddlewareReference {
        return MiddlewareReference::alias($name);
    }

    private static function priority(): vec<MiddlewareReference> {
        return \HH\Lib\Vec\map(
            vec[
                'HandlePrecognitiveRequests',
                'EncryptCookies',
                'AddQueuedCookiesToResponse',
                'StartSession',
                'ShareErrorsFromSession',
                'AuthenticatesRequests',
                'ThrottleRequests',
                'ThrottleRequestsWithRedis',
                'AuthenticatesSessions',
                'SubstituteBindings',
                'Authorize',
            ],
            $name ==> self::ref($name),
        );
    }

    private static function names(
        vec<\Illuminate\Routing\RouteMiddleware> $priority,
    ): vec<string> {
        return \HH\Lib\Vec\map(
            $priority,
            $entry ==> $entry is MiddlewareReference ? $entry->name() : '?',
        );
    }
}

final class KernelTestTerminable implements TerminableMiddleware {
    public function __construct(private Ref<vec<string>> $called) {}

    public function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        return $next($request);
    }

    public async function terminate(
        Request $_request,
        Response $_response,
    ): Awaitable<void> {
        $this->called->value[] = 'terminating middleware';
    }
}

<<__EntryPoint>>
async function laravel_foundation_http_kernel_test(): Awaitable<void> {
    await (new KernelTest())->run();
}
