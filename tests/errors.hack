namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\Str;

<<__EntryPoint>>
async function error_tests(): Awaitable<void> {
    $errors = new \Illuminate\Foundation\Exceptions\Handler();
    $reported = new \HH\Lib\Ref(0);
    $errors->reportUsing(($_r, $_e) ==> {
        $reported->value++;
    });
    $errors->renderUsing(
        ($r, $e) ==> $r->path === '/custom' && $e is \DomainException
            ? new \Illuminate\Http\Response(409, 'Conflict')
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
}
