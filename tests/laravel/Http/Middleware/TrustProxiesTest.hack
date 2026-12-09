namespace Hacklar\Test\Laravel\Http\Middleware;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Http\Middleware\TrustProxies;

/**
 * Port of laravel/framework tests/Http/Middleware/TrustProxiesTest.php.
 *
 * Hack differences: the request has no Symfony trusted-proxy statics;
 * TrustProxies applies the trusted forwarded headers to the request it
 * passes on (scheme, Host, port and client address), so each case reads
 * the request the next handler receives. Proxies and headers are
 * constructor arguments instead of an anonymous subclass's properties.
 * As in Laravel, a wildcard trusts only the calling address.
 * Left out: the platform detection cases
 * (test_platform_proxy_detection_requires_matching_environment_and_host,
 * test_client_supplied_platform_headers_do_not_enable_proxy_trust,
 * test_explicit_proxy_configuration_takes_precedence_over_platform_detection,
 * test_laravel_cloud_still_trusts_the_calling_proxy_by_default,
 * test_platform_default_proxies_do_not_trust_spoofed_forwarded_for_addresses:
 * Forge, Vapor and Cloud detection is not ported); the RFC 7239 Forwarded
 * header cases
 * (test_get_client_ip_with_multiple_ip_addresses_and_wildcard_ignores_spoofed_addresses_using_forwarded_header,
 * test_wildcard_proxies_do_not_trust_spoofed_forwarded_addresses,
 * test_can_distrust_headers: only X-Forwarded-* is read);
 * test_x_forwarded_prefix_header_only_trusted and the getBaseUrl()
 * assertions (the application is served from the root, so there is no
 * prefix); the getTrustedProxies() assertions,
 * test_wildcard_proxies_never_trust_catch_all_ranges and
 * test_is_reading_text_based_configurations (the trusted proxy list is
 * the middleware's, not recorded on the request, and header sets are
 * typed bit fields rather than HEADER_* names). The host-only case
 * expects the forwarded Host's default port, since the port comes from
 * the Host header here.
 */
final class TrustProxiesTest extends TestCase {
    const int HEADER_ALL = Request::HEADER_X_FORWARDED_FOR |
        Request::HEADER_X_FORWARDED_HOST |
        Request::HEADER_X_FORWARDED_PORT |
        Request::HEADER_X_FORWARDED_PROTO |
        Request::HEADER_X_FORWARDED_PREFIX |
        Request::HEADER_X_FORWARDED_AWS_ELB;

    <<__Override>>
    protected function tearDown(): void {
        TrustProxies::flushState();
    }

    public function test_request_does_not_trust(): void {
        $req = self::createProxiedRequest();

        self::assertSame('192.168.10.10', $req->getClientIp());
        self::assertSame('http', $req->getScheme());
        self::assertSame('localhost', $req->getHost());
        self::assertSame(8888, $req->getPort());
        self::assertSame('', $req->getBaseUrl());
    }

    public async function test_does_trust_trusted_proxy(): Awaitable<void> {
        $req = await self::through(
            new TrustProxies(vec['192.168.10.10'], self::HEADER_ALL),
            self::createProxiedRequest(),
        );

        self::assertSame('173.174.200.38', $req->getClientIp());
        self::assertSame('https', $req->getScheme());
        self::assertSame('serversforhackers.com', $req->getHost());
        self::assertSame(443, $req->getPort());
    }

    public async function test_trusted_proxy_sets_trusted_proxies_with_wildcard(
    ): Awaitable<void> {
        $req = await self::through(
            new TrustProxies(vec['*'], self::HEADER_ALL),
            self::createProxiedRequest(),
        );

        self::assertSame('173.174.200.38', $req->getClientIp());
    }

    public async function test_trusted_proxy_sets_trusted_proxies_with_double_wildcard_for_backwards_compat(
    ): Awaitable<void> {
        $req = await self::through(
            new TrustProxies(vec['**'], self::HEADER_ALL),
            self::createProxiedRequest(),
        );

        self::assertSame('173.174.200.38', $req->getClientIp());
    }

    public async function test_trusted_proxy_sets_trusted_proxies_with_wildcard_and_ipv6_chain(
    ): Awaitable<void> {
        $req = await self::through(
            new TrustProxies(vec['*'], self::HEADER_ALL),
            self::createProxiedRequest(dict[
                'REMOTE_ADDR' => '2001:db8::1',
                'HTTP_X_FORWARDED_FOR' =>
                    '173.174.200.38, 2001:db8::2, 2001:db8::3',
            ]),
        );

        self::assertSame('2001:db8::3', $req->getClientIp());
    }

    public async function test_trusted_proxy_sets_trusted_proxies_with_REMOTE_ADDR(
    ): Awaitable<void> {
        $req = await self::through(
            new TrustProxies(vec['REMOTE_ADDR'], self::HEADER_ALL),
            self::createProxiedRequest(),
        );

        self::assertSame('173.174.200.38', $req->getClientIp());
    }

    public async function test_trusted_proxy_sets_trusted_proxies(
    ): Awaitable<void> {
        $req = await self::through(
            new TrustProxies(vec['192.168.10.10'], self::HEADER_ALL),
            self::createProxiedRequest(),
        );

        self::assertSame('173.174.200.38', $req->getClientIp());
    }

    public async function test_get_client_ips(): Awaitable<void> {
        $proxy = new TrustProxies(vec['192.168.10.10'], self::HEADER_ALL);

        foreach (
            vec[
                '192.0.2.2',
                '192.0.2.2, 192.0.2.199',
                '192.0.2.2, 192.0.2.199, 99.99.99.99',
                '192.0.2.2,192.0.2.199',
            ] as $forwardedFor
        ) {
            $req = await self::through(
                $proxy,
                self::createProxiedRequest(
                    dict['HTTP_X_FORWARDED_FOR' => $forwardedFor],
                ),
            );
            self::assertSame(
                '192.0.2.2',
                \HH\Lib\C\last($req->getClientIps()),
                'Assert sets the '.$forwardedFor,
            );
        }
    }

    public async function test_get_client_ip_with_multiple_ip_addresses_some_of_which_are_trusted(
    ): Awaitable<void> {
        $proxy = new TrustProxies(
            vec['192.168.10.10', '192.0.2.199'],
            self::HEADER_ALL,
        );

        foreach (
            vec[
                '192.0.2.2',
                '192.0.2.2, 192.0.2.199',
                '99.99.99.99, 192.0.2.2, 192.0.2.199',
                '192.0.2.2,192.0.2.199',
            ] as $forwardedFor
        ) {
            $req = await self::through(
                $proxy,
                self::createProxiedRequest(
                    dict['HTTP_X_FORWARDED_FOR' => $forwardedFor],
                ),
            );
            self::assertSame(
                '192.0.2.2',
                $req->getClientIp(),
                'Assert sets the '.$forwardedFor,
            );
        }
    }

    public async function test_get_client_ip_with_multiple_ip_addresses_and_wildcard_ignores_spoofed_addresses(
    ): Awaitable<void> {
        $proxy = new TrustProxies(vec['*'], self::HEADER_ALL);

        foreach (
            vec[
                '192.0.2.2',
                '192.0.2.199, 192.0.2.2',
                '192.0.2.199,192.0.2.2',
                '99.99.99.99,192.0.2.199,192.0.2.2',
            ] as $forwardedFor
        ) {
            $req = await self::through(
                $proxy,
                self::createProxiedRequest(
                    dict['HTTP_X_FORWARDED_FOR' => $forwardedFor],
                ),
            );
            self::assertSame(
                '192.0.2.2',
                $req->getClientIp(),
                'Assert sets the '.$forwardedFor,
            );
        }
    }

    public async function test_double_wildcard_ignores_spoofed_addresses(
    ): Awaitable<void> {
        $req = await self::through(
            new TrustProxies(vec['**'], self::HEADER_ALL),
            self::createProxiedRequest(
                dict['HTTP_X_FORWARDED_FOR' => '1.2.3.4, 192.0.2.2'],
            ),
        );

        self::assertSame('192.0.2.2', $req->getClientIp());
    }

    public async function test_wildcard_proxies_do_not_trust_spoofed_forwarded_for_addresses(
    ): Awaitable<void> {
        foreach (
            vec[
                tuple('*', '6.6.6.6, 192.0.2.2'),
                tuple('*', '6.6.6.6,192.0.2.2'),
                tuple('*', '6.6.6.6, 7.7.7.7, 192.0.2.2'),
                tuple('*', '127.0.0.1, 192.0.2.2'),
                tuple('*', '2001:db8::66, 192.0.2.2'),
                tuple('**', '6.6.6.6, 192.0.2.2'),
                tuple('**', '6.6.6.6, 7.7.7.7, 192.0.2.2'),
            ] as list($proxies, $forwardedFor)
        ) {
            $req = await self::through(
                new TrustProxies(vec[$proxies], self::HEADER_ALL),
                self::createProxiedRequest(
                    dict['HTTP_X_FORWARDED_FOR' => $forwardedFor],
                ),
            );
            self::assertSame('192.0.2.2', $req->getClientIp());
            self::assertSame('192.0.2.2', $req->ip());
        }
    }

    public async function test_wildcard_proxies_do_not_trust_spoofed_addresses_from_ipv6_proxy(
    ): Awaitable<void> {
        $req = await self::through(
            new TrustProxies(vec['*'], self::HEADER_ALL),
            self::createProxiedRequest(dict[
                'REMOTE_ADDR' => '2001:db8::1',
                'HTTP_X_FORWARDED_FOR' => '6.6.6.6, 2001:db8::2',
            ]),
        );

        self::assertSame('2001:db8::2', $req->getClientIp());
    }

    public async function test_x_forwarded_for_header_only_trusted(
    ): Awaitable<void> {
        $req = await self::through(
            new TrustProxies(vec['*'], Request::HEADER_X_FORWARDED_FOR),
            self::createProxiedRequest(),
        );

        self::assertSame('173.174.200.38', $req->getClientIp());
        self::assertSame('http', $req->getScheme());
        self::assertSame('localhost', $req->getHost());
        self::assertSame(8888, $req->getPort());
    }

    public async function test_x_forwarded_host_header_only_trusted(
    ): Awaitable<void> {
        $req = await self::through(
            new TrustProxies(vec['*'], Request::HEADER_X_FORWARDED_HOST),
            self::createProxiedRequest(),
        );

        self::assertSame('192.168.10.10', $req->getClientIp());
        self::assertSame('http', $req->getScheme());
        self::assertSame('serversforhackers.com', $req->getHost());
        self::assertSame(80, $req->getPort());
    }

    public async function test_x_forwarded_port_header_only_trusted(
    ): Awaitable<void> {
        $req = await self::through(
            new TrustProxies(vec['*'], Request::HEADER_X_FORWARDED_PORT),
            self::createProxiedRequest(),
        );

        self::assertSame('192.168.10.10', $req->getClientIp());
        self::assertSame('http', $req->getScheme());
        self::assertSame('localhost', $req->getHost());
        self::assertSame(443, $req->getPort());
    }

    public async function test_x_forwarded_proto_header_only_trusted(
    ): Awaitable<void> {
        $req = await self::through(
            new TrustProxies(vec['*'], Request::HEADER_X_FORWARDED_PROTO),
            self::createProxiedRequest(),
        );

        self::assertSame('192.168.10.10', $req->getClientIp());
        self::assertSame('https', $req->getScheme());
        self::assertSame('localhost', $req->getHost());
        self::assertSame(8888, $req->getPort());
    }

    public async function test_x_forwarded_multiple_individual_headers_trusted(
    ): Awaitable<void> {
        $req = await self::through(
            new TrustProxies(
                vec['*'],
                Request::HEADER_X_FORWARDED_FOR |
                    Request::HEADER_X_FORWARDED_HOST |
                    Request::HEADER_X_FORWARDED_PORT |
                    Request::HEADER_X_FORWARDED_PROTO,
            ),
            self::createProxiedRequest(),
        );

        self::assertSame('173.174.200.38', $req->getClientIp());
        self::assertSame('https', $req->getScheme());
        self::assertSame('serversforhackers.com', $req->getHost());
        self::assertSame(443, $req->getPort());
    }

    // The request the next handler receives.
    private static async function through(
        TrustProxies $proxy,
        Request $request,
    ): Awaitable<Request> {
        $seen = new \HH\Lib\Ref<?Request>(null);
        await $proxy->handle($request, async $next ==> {
            $seen->value = $next;
            return new Response('');
        });
        return $seen->value as nonnull;
    }

    // A request made over "http" through a proxy.
    private static function createProxiedRequest(
        dict<string, mixed> $serverOverrides = dict[],
    ): Request {
        return Request::create(
            'http://localhost:8888/tag/proxy',
            'GET',
            dict[],
            dict[],
            dict[],
            \HH\Lib\Dict\merge(
                dict[
                    'HTTP_X_FORWARDED_FOR' => '173.174.200.38',
                    'HTTP_X_FORWARDED_HOST' => 'serversforhackers.com',
                    'HTTP_X_FORWARDED_PORT' => '443',
                    'HTTP_X_FORWARDED_PREFIX' => '/prefix',
                    'HTTP_X_FORWARDED_PROTO' => 'https',
                    'SERVER_PORT' => 8888,
                    'HTTP_HOST' => 'localhost',
                    'REMOTE_ADDR' => '192.168.10.10',
                ],
                $serverOverrides,
            ),
        );
    }
}

<<__EntryPoint>>
async function laravel_http_middleware_trust_proxies_test(): Awaitable<void> {
    await (new TrustProxiesTest())->run();
}
