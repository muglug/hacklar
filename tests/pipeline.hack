namespace Hacklar\Test;

use type HH\Lib\Ref;
use type Illuminate\Contracts\Pipeline\Destination;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Pipeline\Pipeline;
use type Hacklar\{HttpError};
use type HackCompat\{Handler};

<<__EntryPoint>>
async function pipeline_test(): Awaitable<void> {
    await pipeline_order_contract();
    await pipeline_exit_contract();
    await pipeline_reuse_contract();
    await middleware_pipeline_contract();
    echo "Pipeline execution OK\n";
}

async function pipeline_order_contract(): Awaitable<void> {
    $trace = new Ref<vec<string>>(vec[]);
    $result = await (new Pipeline<int, string>())
        ->send(4)
        ->through(vec[
            async (
                int $value,
                Destination<int, string> $next,
            ): Awaitable<string> ==> {
                $trace->value[] = 'outer '.(string)$value;
                $result = await $next($value + 2);
                $trace->value[] = 'outer return';
                return '['.$result.']';
            },
        ])
        ->pipe(vec[
            async (
                int $value,
                Destination<int, string> $next,
            ): Awaitable<string> ==> {
                $trace->value[] = 'inner '.(string)$value;
                $result = await $next($value * 2);
                $trace->value[] = 'inner return';
                return $result;
            },
        ])
        ->finally(async $input ==> {
            await \HH\Asio\usleep(1000);
            $trace->value[] = 'cleanup '.(string)$input;
        })
        ->then(async $value ==> {
            $trace->value[] = 'destination '.(string)$value;
            return (string)$value;
        });
    invariant(
        $result === '[12]' &&
            $trace->value ===
                vec[
                    'outer 4',
                    'inner 6',
                    'destination 12',
                    'inner return',
                    'outer return',
                    'cleanup 4',
                ],
        'Appended pipes receive transformed inputs and unwind around the destination',
    );

    $nullable =
        await (new Pipeline<?string, ?string>())->send(null)->thenReturn();
    invariant(
        $nullable is null,
        'An explicitly sent null reaches the destination',
    );
}

async function pipeline_exit_contract(): Awaitable<void> {
    $cleaned = new Ref<vec<int>>(vec[]);
    $pipeline = (new Pipeline<int, string>())
        ->send(7)
        ->through(vec[
            async ($_value, $_next) ==> 'short circuit',
        ])
        ->finally(async $value ==> {
            $cleaned->value[] = $value;
        });
    $short = await $pipeline->then(async $_ ==> {
        invariant_violation(
            'A short-circuiting pipe must skip the destination',
        );
    });
    invariant(
        $short === 'short circuit' && $cleaned->value === vec[7],
        'A short circuit still runs cleanup once',
    );

    $failure = new \DomainException('destination failure');
    try {
        await $pipeline->send(8)
            ->through(vec[])
            ->then(async $_ ==> {
                await \HH\Asio\usleep(1000);
                throw $failure;
            });
        invariant_violation('The destination failure must propagate');
    } catch (\DomainException $observed) {
        invariant(
            $observed === $failure && $cleaned->value === vec[7, 8],
            'An async destination failure runs cleanup and retains exception identity',
        );
    }

    $cleanupFailure = new \LogicException('cleanup failure');
    try {
        await $pipeline
            ->send(9)
            ->through(vec[async ($_value, $_next) ==> {
                throw $failure;
            }])
            ->finally(async $value ==> {
                $cleaned->value[] = $value;
                throw $cleanupFailure;
            })
            ->then(async $_ ==> 'unexpected');
        invariant_violation('The cleanup failure must propagate');
    } catch (\LogicException $observed) {
        invariant(
            $observed === $cleanupFailure && $cleaned->value === vec[7, 8, 9],
            'A cleanup exception propagates when a pipe has already failed',
        );
    }
}

async function pipeline_reuse_contract(): Awaitable<void> {
    $trace = new Ref<dict<string, string>>(dict[]);
    $pipeline = (new Pipeline<string, string>())
        ->send('first')
        ->through(vec[
            async (
                string $value,
                Destination<string, string> $next,
            ): Awaitable<string> ==> {
                await \HH\Asio\usleep(1000);
                return await $next($value.'!');
            },
        ])
        ->finally(async $value ==> {
            $trace->value['original'] = $value;
        });
    $first = $pipeline->thenReturn();
    $second = await $pipeline
        ->send('second')
        ->through(vec[])
        ->finally(async $value ==> {
            $trace->value['replacement'] = $value;
        })
        ->thenReturn();
    $result = await $first;
    invariant(
        $result === 'first!' &&
            $second === 'second' &&
            ($trace->value['original'] ?? null) === 'first' &&
            ($trace->value['replacement'] ?? null) === 'second',
        'A suspended run retains its own stack, input and cleanup',
    );
}

async function middleware_pipeline_contract(): Awaitable<void> {
    $trace = new Ref<vec<string>>(vec[]);
    $app = Application::configure()
        ->withMiddleware(async (Request $request, Handler $next) ==> {
            $trace->value[] = 'global before';
            if ($request->path === '/global-short') {
                return new Response('global short circuit', 202);
            }
            $response = await $next($request);
            $trace->value[] = 'global after';
            return $response;
        })
        ->withRouting(($router, $_services) ==> {
            $outer = async (Request $request, Handler $next) ==> {
                $trace->value[] = 'route before';
                $response = await $next($request);
                $trace->value[] = 'route after';
                return $response;
            };
            $router->get('/route-short', async $_ ==> {
                invariant_violation('The route action must be skipped');
            })
                ->middleware(vec[
                    $outer,
                    async ($_request, $_next) ==>
                        new Response('route short circuit', 203),
                ]);
            $router->get('/throws', async $_ ==> {
                $trace->value[] = 'action';
                throw new HttpError(418, 'action failed');
            })
                ->middleware($outer);
        })
        ->create();

    $global = await $app->handle(new Request('GET', '/global-short'));
    invariant(
        $global->status === 202 && $trace->value === vec['global before'],
        'Global middleware can short circuit before routing',
    );
    $trace->value = vec[];
    $route = await $app->handle(new Request('GET', '/route-short'));
    invariant(
        $route->status === 203 &&
            $trace->value ===
                vec[
                    'global before',
                    'route before',
                    'route after',
                    'global after',
                ],
        'Route middleware can short circuit and unwind inside global middleware',
    );
    $trace->value = vec[];
    $failed = await $app->handle(new Request('GET', '/throws'));
    invariant(
        $failed->status === 418 &&
            $failed->exception is HttpError &&
            $trace->value ===
                vec[
                    'global before',
                    'route before',
                    'action',
                    'route after',
                    'global after',
                ],
        'The routing pipeline renders an exception for the middleware around it',
    );
}
