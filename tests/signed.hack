namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\Str;

<<__EntryPoint>>
async function signed_url_tests(): Awaitable<void> {
    $router = new \Illuminate\Routing\Router();
    $router->named(
        Hacklar\Method::GET,
        'invoice',
        '/invoices/{invoice}',
        async $_ ==> new \Illuminate\Http\Response(200, ''),
    );
    $key = 'base64:2fl+Ktvkfl+Fuz4Qp/A75G2RTiWVA/ZoKZvp6fiiM10=';
    $old = new \Illuminate\Routing\UrlGenerator('http://localhost', $key);
    $url = $old->route(
        $router,
        'invoice',
        dict['invoice' => '1'],
        dict[],
        2000000000,
    );
    invariant(
        $url ===
            'http://localhost/invoices/1?expires=2000000000&signature=f3721b4dfac03380e99b29a5e9cf416e4d307bfcec9972cfbc5d55bb419cdb7f',
        'Laravel signed URL fixture',
    );
    $validator = new \Illuminate\Routing\UrlGenerator(
        'http://localhost',
        'new-key',
        vec[$key],
    );
    $request = new \Illuminate\Http\Request(
        'GET',
        '/invoices/1',
        '',
        dict['host' => 'localhost'],
    );
    $request->rawQuery = Str\split($url, '?')[1].'&utm_source=mail';
    $validator->verify($request, keyset['utm_source']);
    $expired =
        $old->route($router, 'invoice', dict['invoice' => '1'], dict[], 1);
    $request->rawQuery = Str\split($expired, '?')[1];
    try {
        $validator->verify($request);
        throw new \LogicException('Expired URL accepted');
    } catch (Hacklar\HttpError $error) {
        invariant($error->status === 403, 'Expired signature');
    }
    $proxies = new \Illuminate\Http\Middleware\TrustProxies(
        vec['192.0.2.0/25', '2001:db8::/32'],
    );
    $headers = dict[
        'host' => 'backend',
        'x-forwarded-host' => 'public.example',
        'x-forwarded-proto' => 'https',
        'x-forwarded-for' => '198.51.100.7, 2001:db8::1',
    ];
    $echo = async (\Illuminate\Http\Request $r) ==>
        new \Illuminate\Http\Response(
            200,
            $r->scheme.'://'.($r->headers['host'] ?? '').'/'.$r->remoteAddress,
        );
    $proxied = await $proxies->handle(
        new \Illuminate\Http\Request(
            'GET',
            '/',
            '',
            $headers,
            dict[],
            dict[],
            '192.0.2.100',
        ),
        $echo,
    );
    invariant(
        $proxied->body === 'https://public.example/198.51.100.7',
        'Trusted forwarding chain',
    );
    $direct = await $proxies->handle(
        new \Illuminate\Http\Request(
            'GET',
            '/',
            '',
            $headers,
            dict[],
            dict[],
            '192.0.2.128',
        ),
        $echo,
    );
    invariant(
        $direct->body === 'http://backend/192.0.2.128',
        'Direct peer outside CIDR',
    );
}
