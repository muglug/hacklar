namespace Hacklar\Test\Laravel\Http\Middleware;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\Vite;
use type Illuminate\Http\Middleware\AddLinkHeadersForPreloadedAssets;
use type Illuminate\Http\{Request, Response};

/**
 * Port of laravel/framework tests/Http/Middleware/VitePreloadingTest.php.
 *
 * The middleware is constructed with the Vite instance where Laravel reads
 * the facade, and each case's anonymous Vite subclass is
 * VitePreloadingTestVite, whose preloaded assets map each attribute name to
 * its value where Laravel keeps 'name="value"' strings.
 * $response->headers->get('Link') is the first value of headerValues('Link')
 * and ->all('Link') is headerValues('Link'). using(limit: 5) returns the
 * middleware closure rather than a middleware string, so
 * test_it_can_configure_the_middleware checks that the closure applies the
 * limit.
 *
 * Left out: testItDoesNotAttachHeadersToNonIlluminateResponses (every
 * response is an Illuminate response; there is no Symfony response).
 */
final class VitePreloadingTest extends TestCase {
    private static async function handle(
        dict<string, dict<string, string>> $assets,
        ?Response $response = null,
        ?int $limit = null,
    ): Awaitable<Response> {
        return await (
            new AddLinkHeadersForPreloadedAssets(
                new VitePreloadingTestVite($assets),
            )
        )->handle(
            Request::create('/'),
            async $_ ==> $response ?? new Response('Hello Laravel'),
            $limit,
        );
    }

    public async function testItDoesNotSetLinkTagWhenNoTagsHaveBeenPreloaded(
    ): Awaitable<void> {
        $response = await self::handle(dict[]);

        self::assertSame(vec[], $response->headerValues('Link'));
    }

    public async function testItAddsPreloadLinkHeader(): Awaitable<void> {
        $response = await self::handle(dict[
            'https://laravel.com/app.js' => dict[
                'rel' => 'modulepreload',
                'foo' => 'bar',
            ],
        ]);

        self::assertSame(
            vec['<https://laravel.com/app.js>; rel="modulepreload"; foo="bar"'],
            $response->headerValues('Link'),
        );
    }

    public async function testItDoesNotOverwriteOtherLinkHeaders(
    ): Awaitable<void> {
        $response = await self::handle(
            dict[
                'https://laravel.com/app.js' => dict[
                    'rel' => 'modulepreload',
                    'foo' => 'bar',
                ],
            ],
            new Response(
                'Hello Laravel',
                200,
                dict[
                    'Link' =>
                        '<https://laravel.com/logo.png>; rel="preload"; as="image"',
                ],
            ),
        );

        self::assertSame(
            vec[
                '<https://laravel.com/logo.png>; rel="preload"; as="image"',
                '<https://laravel.com/app.js>; rel="modulepreload"; foo="bar"',
            ],
            $response->headerValues('Link'),
        );
    }

    public async function testItCanLimitNumberOfAssetsPreloaded(
    ): Awaitable<void> {
        $response = await self::handle(
            dict[
                'https://laravel.com/first.js' =>
                    dict['rel' => 'modulepreload'],
                'https://laravel.com/second.js' => dict[
                    'rel' => 'modulepreload',
                ],
            ],
            new Response('Hello Laravel'),
            1,
        );

        self::assertSame(
            vec['<https://laravel.com/first.js>; rel="modulepreload"'],
            $response->headerValues('Link'),
        );
    }

    public async function testFontPreloadEntriesResultInLinkHeaders(
    ): Awaitable<void> {
        $response = await self::handle(dict[
            'https://example.com/build/assets/inter-400.woff2' => self::font(),
        ]);

        self::assertSame(
            '<https://example.com/build/assets/inter-400.woff2>; rel="preload"; as="font"; type="font/woff2"; crossorigin="anonymous"',
            $response->headerValues('Link')[0] ?? null,
        );
    }

    public async function testFontPreloadsDoNotOverwriteExistingJsPreloads(
    ): Awaitable<void> {
        $response = await self::handle(dict[
            'https://example.com/build/assets/app.js' => dict[
                'rel' => 'modulepreload',
            ],
            'https://example.com/build/assets/inter-400.woff2' => self::font(),
        ]);

        self::assertSame(
            vec[
                '<https://example.com/build/assets/app.js>; rel="modulepreload", <https://example.com/build/assets/inter-400.woff2>; rel="preload"; as="font"; type="font/woff2"; crossorigin="anonymous"',
            ],
            $response->headerValues('Link'),
        );
    }

    public async function testLimitAppliesToCombinedJsAndFontPreloads(
    ): Awaitable<void> {
        $response = await self::handle(
            dict[
                'https://example.com/build/assets/app.js' => dict[
                    'rel' => 'modulepreload',
                ],
                'https://example.com/build/assets/inter-400.woff2' => dict[
                    'rel' => 'preload',
                    'as' => 'font',
                ],
                'https://example.com/build/assets/inter-700.woff2' => dict[
                    'rel' => 'preload',
                    'as' => 'font',
                ],
            ],
            new Response('ok'),
            2,
        );

        self::assertSame(
            vec[
                '<https://example.com/build/assets/app.js>; rel="modulepreload", <https://example.com/build/assets/inter-400.woff2>; rel="preload"; as="font"',
            ],
            $response->headerValues('Link'),
        );
    }

    public async function test_it_can_configure_the_middleware(
    ): Awaitable<void> {
        $assets = dict[];
        for ($i = 1; $i <= 6; $i++)
            $assets['https://laravel.com/'.$i.'.js'] = dict[
                'rel' => 'modulepreload',
            ];
        $definition = (
            new AddLinkHeadersForPreloadedAssets(
                new VitePreloadingTestVite($assets),
            )
        )->using(5);

        $response = await $definition(
            Request::create('/'),
            async $_ ==> new Response('ok'),
        );

        self::assertCount(
            5,
            \explode(', ', $response->headerValues('Link')[0] ?? ''),
        );
    }

    private static function font(): dict<string, string> {
        return dict[
            'rel' => 'preload',
            'as' => 'font',
            'type' => 'font/woff2',
            'crossorigin' => 'anonymous',
        ];
    }
}

final class VitePreloadingTestVite extends Vite {
    public function __construct(dict<string, dict<string, string>> $assets) {
        parent::__construct('/build');
        $this->preloadedAssets = $assets;
    }
}

<<__EntryPoint>>
async function laravel_http_middleware_vite_preloading_test(): Awaitable<void> {
    await (new VitePreloadingTest())->run();
}
