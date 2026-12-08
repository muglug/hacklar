namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\{C, Str};

<<__EntryPoint>>
async function error_tests(): Awaitable<void> {
    $errors = new \Illuminate\Foundation\Exceptions\Handler();
    $reported = new \HH\Lib\Ref(0);
    $errors->reportUsing(($_r, $_e) ==> {
        $reported->value++;
    });
    $errors->renderUsing(
        ($r, $e) ==> $r->path === '/custom' && $e is \DomainException
            ? new \Illuminate\Http\Response('Conflict', 409)
            : null,
    );
    $app = \Illuminate\Foundation\Application::configure(null, $errors)
        ->withRouting(($router, $_services) ==> {
            $router->get('/fail', async $_ ==> {
                throw new \DomainException('private debug detail');
            });
            $router->get('/custom', async $_ ==> {
                throw new \DomainException('custom');
            });
            $router->get('/limit', async $_ ==> {
                throw new Hacklar\HttpError(
                    429,
                    '<limited>',
                    dict['Retry-After' => '30'],
                );
            });
        })
        ->create();
    $failed = await $app->handle(new \Illuminate\Http\Request('GET', '/fail'));
    invariant(
        $failed->status === 500 && !Str\contains($failed->body, 'private'),
        'Generic production failure',
    );
    $custom =
        await $app->handle(new \Illuminate\Http\Request('GET', '/custom'));
    invariant(
        $custom->status === 409 && $reported->value === 2,
        'Custom rendering and reporting',
    );
    $html = await $app->handle(
        new \Illuminate\Http\Request(
            'GET',
            '/limit',
            '',
            dict['accept' => 'text/html'],
        ),
    );
    invariant(
        Str\contains($html->body, '&lt;limited&gt;') &&
            ($html->headers['Retry-After'] ?? null) === '30',
        'HTML escaping and error headers',
    );
    $debug = (new \Illuminate\Foundation\Exceptions\Handler(true))->handle(
        new \Illuminate\Http\Request('GET', '/'),
        new \DomainException('specific detail'),
    );
    invariant(Str\contains($debug->body, 'specific detail'), 'Debug mode');
    await error_reporting_controls();
    logger_levels();
}

function logger_levels(): void {
    $lines = new \HH\Lib\Ref(vec[]);
    $logger = new \Illuminate\Log\Logger(
        Hacklar\LogLevel::NOTICE,
        $line ==> {
            $decoded = dict<arraykey, mixed>(
                \json_decode($line, true, 512, \JSON_FB_HACK_ARRAYS)
                    as dict<_, _>,
            );
            $lines->value[] = vec[
                $decoded['level'] ?? null,
                $decoded['message'] ?? null,
                $decoded['context'] ?? null,
            ];
        },
        dict['app' => 'demo', 'tenant' => 'acme'],
    );
    $heard = new \HH\Lib\Ref<vec<string>>(vec[]);
    $logger->listen($event ==> {
        $heard->value[] = (string)$event->level.
            ' '.
            $event->message.
            ' '.
            (string)C\count($event->context);
    });
    $logger->debug('hidden', dict['n' => 1]);
    $logger->info('hidden', dict['n' => 1]);
    $logger->notice('notice', dict['n' => 1]);
    $logger->warning('warning', dict['n' => 1]);
    $logger->error('error', dict['n' => 1]);
    $logger->critical('critical', dict['n' => 1]);
    $logger->alert('alert', dict['n' => 1]);
    $logger->emergency('emergency', dict['n' => 1]);
    $logger->write(Hacklar\LogLevel::ERROR, 'written', dict['n' => 1]);
    // withoutContext changes the logger it is called on, as in Laravel.
    (clone $logger)->withoutContext(vec['tenant'])->notice('partial');
    (clone $logger)->withoutContext()->notice('bare');
    $context = dict['app' => 'demo', 'tenant' => 'acme', 'n' => 1];
    invariant(
        $lines->value ===
            vec[
                vec[
                    'notice',
                    'notice',
                    dict['app' => 'demo', 'tenant' => 'acme', 'n' => 1],
                ],
                vec['warning', 'warning', $context],
                vec['error', 'error', $context],
                vec['critical', 'critical', $context],
                vec['alert', 'alert', $context],
                vec['emergency', 'emergency', $context],
                vec['error', 'written', $context],
                vec['notice', 'partial', dict['app' => 'demo']],
                vec['notice', 'bare', dict[]],
            ],
        'Logger level methods respect the minimum level',
    );
    invariant(
        $heard->value ===
            vec[
                'notice notice 3',
                'warning warning 3',
                'error error 3',
                'critical critical 3',
                'alert alert 3',
                'emergency emergency 3',
                'error written 3',
                'notice partial 1',
                'notice bare 0',
            ],
        'Log listeners hear handled messages, including from clones',
    );
}

final class WrappedFailure extends \RuntimeException {}

async function error_reporting_controls(): Awaitable<void> {
    $lines = new \HH\Lib\Ref(vec[]);
    $logger = new \Illuminate\Log\Logger(
        Hacklar\LogLevel::DEBUG,
        $line ==> {
            $lines->value[] = $line;
        },
    );
    $reported = new \HH\Lib\Ref(vec[]);
    $handler = new \Illuminate\Foundation\Exceptions\Handler(false, $logger);
    $handler->reportUsing(($_, $e) ==> {
        $reported->value[] = \get_class($e);
    });
    $handler
        ->renderable(
            ($_, $e) ==> $e is \OverflowException
                ? new \Illuminate\Http\Response('teapot', 418)
                : null,
        )
        ->dontReport(vec[\LengthException::class])
        ->ignore(\LengthException::class)
        ->dontReportWhen($e ==> $e->getMessage() === 'quiet')
        ->level(\UnderflowException::class, Hacklar\LogLevel::WARNING)
        ->map(
            $e ==> $e is \LogicException && !($e is \LengthException)
                ? new WrappedFailure('wrapped: '.$e->getMessage())
                : $e,
        )
        ->buildContextUsing($_ ==> dict['tenant' => 'acme'])
        ->dontReportDuplicates()
        ->shouldRenderJsonWhen(($request, $_) ==> $request->path !== '/page')
        ->respondUsing(($response, $_, $_) ==> {
            $response->headers['X-Handled'] = 'yes';
            return $response;
        });
    $request = new \Illuminate\Http\Request('GET', '/api');
    $repeat = new \UnderflowException('low');
    $first = await $handler->render($request, $repeat);
    await $handler->render($request, $repeat);
    await $handler->render($request, new \LengthException('length'));
    await $handler->render($request, new \RuntimeException('quiet'));
    $mapped = await $handler->render($request, new \DomainException('logic'));
    $teapot = $handler->handle($request, new \OverflowException('tea'));
    $pageRequest = new \Illuminate\Http\Request(
        'GET',
        '/page',
        '',
        dict['accept' => 'application/json'],
    );
    $pageRequest->principal = 'user-7';
    $page = await $handler->render($pageRequest, new \RuntimeException('page'));
    invariant(
        $reported->value ===
            vec[
                nameof \UnderflowException,
                nameof WrappedFailure,
                nameof \OverflowException,
                nameof \RuntimeException,
            ] &&
            Str\contains($lines->value[0], '"level":"warning"') &&
            Str\contains($lines->value[0], '"tenant":"acme"') &&
            Str\contains($lines->value[1], 'wrapped: logic') &&
            !Str\contains($lines->value[1], 'userId') &&
            Str\contains(
                $lines->value[C\count($lines->value) - 1],
                '"userId":"user-7"',
            ) &&
            ($first->headers['X-Handled'] ?? null) === 'yes' &&
            Str\contains($first->body, '"message":"Server Error"') &&
            $mapped->status === 500 &&
            $teapot->status === 418 &&
            Str\contains($page->body, '<h1>500</h1>') &&
            $handler->shouldReport(new \RuntimeException('loud')) &&
            !$handler->shouldReport(new \LengthException('length')),
        'Reporting honours ignores, levels, context, maps and duplicates',
    );
    $validation = new \Illuminate\Foundation\Exceptions\Handler();
    $before = $validation->shouldReport(new Hacklar\HttpError(404, 'gone'));
    $validation->stopIgnoring(
        \Illuminate\Http\Exceptions\ThrottleRequestsException::class,
    )
        ->stopIgnoring(\LengthException::class);
    invariant(
        !$before &&
            $validation->shouldReport(
                new \Illuminate\Http\Exceptions\ThrottleRequestsException(),
            ),
        'stopIgnoring reports errors ignored by default',
    );
}
