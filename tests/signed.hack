namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\Str;
use type Illuminate\Http\Request;
use type Illuminate\Routing\Exceptions\InvalidSignatureException;
use type Illuminate\Routing\{Router, UrlGenerator};

function named_url_tests(Router $router, UrlGenerator $urls): void {
    $urls->defaults(dict['invoice' => '2', 'unused' => 'default']);
    $urls->defaults(dict['category' => 'news']);
    invariant(
        $urls->getDefaultParameters() ===
            dict['invoice' => '2', 'unused' => 'default', 'category' => 'news'],
        'Named defaults merge between calls',
    );
    invariant(
        $urls->route($router, 'invoice') === 'http://localhost/invoices/2' &&
            $urls->route(
                $router,
                'invoice',
                dict[
                    'invoice' => 'Ada / 3',
                    'page' => '1',
                    'search terms' => 'Hack & HHVM',
                ],
                false,
            ) ===
                '/invoices/Ada%20%2F%203?page=1&search%20terms=Hack%20%26%20HHVM',
        'Ordinary named URLs use route defaults, let explicit values override them, and append unused parameters',
    );
}

function relative_signature_tests(Router $router, string $key): void {
    $clock = new Hacklar\Clock('UTC', 1000);
    $urls = new UrlGenerator('http://localhost', $key, vec[], $clock);
    $parameters = dict['z' => 'two words', 'invoice' => '1', 'a' => '%'];
    $relative =
        $urls->temporarySignedRoute($router, 'invoice', 30, $parameters, false);
    invariant(
        Str\starts_with(
            $relative,
            '/invoices/1?a=%25&expires=1030&z=two%20words&signature=',
        ) &&
            $relative ===
                $urls->temporarySignedRoute(
                    $router,
                    'invoice',
                    new \DateInterval('PT30S'),
                    $parameters,
                    false,
                ) &&
            $relative ===
                $urls->temporarySignedRoute(
                    $router,
                    'invoice',
                    new \DateTimeImmutable('@1030'),
                    $parameters,
                    false,
                ) &&
            $relative ===
                $urls->temporarySignedRoute(
                    $router,
                    'invoice',
                    new \DateTime('@1030'),
                    $parameters,
                    false,
                ),
        'Relative signed URLs sort encoded query keys and support each expiration input',
    );
    $permanent = $urls->signedRoute($router, 'invoice', $parameters);
    invariant(
        $permanent === $urls->signedRoute($router, 'invoice', $parameters, 0) &&
            !Str\contains($permanent, 'expires='),
        'A missing or zero duration produces a permanent signed URL',
    );

    $request =
        new Request('GET', '/invoices/1', '', dict['host' => 'mirror.test']);
    $query = Str\split($relative, '?', 2)[1];
    $request->rawQuery = $query.'&utm_source=news';
    $ignore = (string $name) ==> Str\starts_with($name, 'utm_');
    invariant(
        $urls->hasValidRelativeSignature($request, $ignore) &&
            !$urls->hasValidRelativeSignature($request) &&
            !$urls->hasValidSignature($request, true, $ignore),
        'Relative mode validates on a different host only when explicitly selected',
    );
    $urls->verify($request, keyset['utm_source'], false);
    $request->headers['host'] = 'localhost';
    invariant(
        !$urls->hasValidSignature($request, true, $ignore),
        'Relative signatures stay distinct from absolute signatures on the configured host',
    );
    $request->rawQuery = $query.'&expires=5000';
    invariant(
        !$urls->hasValidRelativeSignature($request, keyset['expires']) &&
            !$urls->signatureHasNotExpired($request),
        'Expiry remains signed and duplicate expiry is invalid',
    );
    $request->rawQuery = $query.'&utm.source=news';
    invariant(
        !$urls->hasValidRelativeSignature($request, keyset['utm.source']),
        'A noncanonical query key cannot be ignored',
    );
    $request->rawQuery = $query;
    $clock->advance(30);
    invariant(
        $urls->hasValidRelativeSignature($request),
        'The link is valid at its expiration timestamp',
    );
    $clock->advance(1);
    invariant(
        $urls->hasCorrectSignature($request, false) &&
            !$urls->signatureHasNotExpired($request) &&
            !$urls->hasValidRelativeSignature($request),
        'Expiration and HMAC correctness are independent checks',
    );
    try {
        $urls->signedRoute(
            $router,
            'invoice',
            dict['invoice' => '1', 'signature' => 'user'],
        );
        invariant_violation('A reserved parameter should fail');
    } catch (\InvalidArgumentException $failure) {
        invariant(
            Str\contains(
                $failure->getMessage(),
                '"Signature" is a reserved parameter',
            ),
            'Signing rejects caller-supplied signatures',
        );
    }
}

<<__EntryPoint>>
async function signed_url_tests(): Awaitable<void> {
    $router = new Router();
    $router->named(
        Hacklar\Method::GET,
        'invoice',
        '/invoices/{invoice}',
        async $_ ==> new \Illuminate\Http\Response('', 200),
    );
    $key = 'base64:2fl+Ktvkfl+Fuz4Qp/A75G2RTiWVA/ZoKZvp6fiiM10=';
    $old = new UrlGenerator('http://localhost', $key);
    named_url_tests($router, $old);
    relative_signature_tests($router, $key);
    $url = $old->temporarySignedRoute(
        $router,
        'invoice',
        new \DateTimeImmutable('@2000000000'),
        dict['invoice' => '1'],
    );
    invariant(
        $url ===
            'http://localhost/invoices/1?expires=2000000000&signature=f3721b4dfac03380e99b29a5e9cf416e4d307bfcec9972cfbc5d55bb419cdb7f',
        'Laravel signed URL fixture',
    );
    $validator = new UrlGenerator('http://localhost', 'new-key', vec[$key]);
    $request = new \Illuminate\Http\Request(
        'GET',
        '/invoices/1',
        '',
        dict['host' => 'localhost'],
    );
    $request->rawQuery = Str\split($url, '?')[1].'&utm_source=mail';
    $validator->verify($request, keyset['utm_source']);
    invariant(
        !$validator->hasValidRelativeSignature($request, keyset['utm_source']),
        'An absolute link cannot be validated in relative mode',
    );
    $expired = $old->temporarySignedRoute(
        $router,
        'invoice',
        new \DateTimeImmutable('@1'),
        dict['invoice' => '1'],
    );
    $request->rawQuery = Str\split($expired, '?')[1];
    try {
        $validator->verify($request);
        throw new \LogicException('Expired URL accepted');
    } catch (InvalidSignatureException $error) {
        invariant(
            $error->status === 403 &&
                $error->getMessage() === 'This link has expired',
            'Expired signature',
        );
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
            $r->scheme.'://'.($r->headers['host'] ?? '').'/'.$r->remoteAddress,
            200,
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
    $request = (string $peer) ==> new \Illuminate\Http\Request(
        'GET',
        '/',
        '',
        $headers,
        dict[],
        dict[],
        $peer,
    );
    \Illuminate\Http\Middleware\TrustProxies::at(vec['192.0.2.128/32']);
    $global = await $proxies->handle($request('192.0.2.128'), $echo);
    $replaced = await $proxies->handle($request('192.0.2.100'), $echo);
    \Illuminate\Http\Middleware\TrustProxies::flushState();
    $restored = await $proxies->handle($request('192.0.2.100'), $echo);
    $calling = new \Illuminate\Http\Middleware\TrustProxies(vec['*']);
    $peerOnly = await $calling->handle($request('203.0.113.9'), $echo);
    invariant(
        $global->body === 'https://public.example/2001:db8::1' &&
            $replaced->body === 'http://backend/192.0.2.100' &&
            $restored->body === 'https://public.example/198.51.100.7' &&
            $peerOnly->body === 'https://public.example/2001:db8::1',
        'at() replaces every instance\'s proxies until flushed, and * trusts only the peer',
    );
    $forOnly = new \Illuminate\Http\Middleware\TrustProxies(
        vec['REMOTE_ADDR'],
        \Illuminate\Http\Request::HEADER_X_FORWARDED_FOR,
    );
    $addressOnly = await $forOnly->handle($request('203.0.113.9'), $echo);
    $ported = $request('192.0.2.100');
    $ported->headers['x-forwarded-port'] = '8443';
    $withPort = await $proxies->handle($ported, $echo);
    $defaultPort = $request('192.0.2.100');
    $defaultPort->headers['x-forwarded-port'] = '443';
    $withDefaultPort = await $proxies->handle($defaultPort, $echo);
    $configuration = new \Illuminate\Foundation\Configuration\Middleware();
    $configured = $configuration->trustProxies(
        vec['192.0.2.100'],
        \Illuminate\Http\Request::HEADER_X_FORWARDED_PROTO,
    );
    $protoOnly = await $proxies->handle($request('192.0.2.100'), $echo);
    \Illuminate\Http\Middleware\TrustProxies::flushState();
    \Illuminate\Http\Middleware\TrustProxies::withHeaders(0);
    $zeroFallsBack = await $proxies->handle($request('192.0.2.100'), $echo);
    \Illuminate\Http\Middleware\TrustProxies::flushState();
    invariant(
        $addressOnly->body === 'http://backend/2001:db8::1' &&
            $withPort->body === 'https://public.example:8443/198.51.100.7' &&
            $withDefaultPort->body === 'https://public.example/198.51.100.7' &&
            $configured === $configuration &&
            $protoOnly->body === 'https://backend/192.0.2.100' &&
            $zeroFallsBack->body === 'https://public.example/198.51.100.7',
        'Trusted header bits select which forwarded headers apply',
    );
}
