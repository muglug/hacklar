namespace Hacklar\Test\Laravel\Routing;

use namespace HH\Lib\{Str, Vec};
use type HackCompat\View\ViewRegistry;
use type HackCompat\View\Engines\CallbackEngine;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{Redirector, ResponseFactory};
use type Illuminate\View\Factory;
use type Illuminate\View\Engines\EngineResolver;

/**
 * Port of laravel/framework tests/Routing/RoutingResponseFactoryTest.php.
 *
 * The factory is built over a callback-view factory and a real redirector
 * in place of Mockery doubles. Streamed bodies come from a callback that
 * returns the chunks, and view() is async; the cases after the ported one
 * check those Hack shapes.
 */
final class RoutingResponseFactoryTest extends TestCase {
    public function testStreamDownloadFilenameWithoutAsciiEquivalent(): void {
        $factory = self::factory();

        $response = $factory->streamDownload(() ==> vec[], '請求書');

        self::assertSame(
            'attachment; filename=___; filename*=utf-8\'\'%E8%AB%8B%E6%B1%82%E6%9B%B8',
            $response->headers['Content-Disposition'] ?? null,
        );
    }

    public async function testViewRendersTheFirstExistingView(
    ): Awaitable<void> {
        $response = await self::factory()
            ->view(
                vec['missing', 'view'],
                dict['foo' => 'bar'],
                418,
                dict[
                    'Framework' => 'Laravel',
                ],
            );

        self::assertSame('Test bar', $response->getContent());
        self::assertSame(418, $response->getStatusCode());
        self::assertSame('Laravel', $response->headers['Framework'] ?? null);
    }

    public function testStreamJsonWritesTraversableValuesAsLists(): void {
        $response = self::factory()->streamJson(dict[
            'name' => 'taylor',
            'items' => self::items(),
        ]);

        self::assertSame(
            'application/json',
            $response->headers['Content-Type'] ?? null,
        );
        self::assertSame(
            '{"name":"taylor","items":[1,2]}',
            self::body($response),
        );
    }

    public function testNoContentAndJson(): void {
        $factory = self::factory();

        self::assertSame(204, $factory->noContent()->getStatusCode());
        self::assertSame(
            '/**/callback({"foo":"bar"});',
            $factory->jsonp('callback', dict['foo' => 'bar'])->getContent(),
        );
    }

    private static function items(): \Generator<int, int, void> {
        yield 1;
        yield 2;
    }

    private static function body(Response $response): string {
        $chunks = $response->getCallback();
        return $chunks is null
            ? $response->getContent()
            : Str\join(Vec\map($chunks(), $chunk ==> $chunk), '');
    }

    private static function factory(): ResponseFactory {
        $views = new ViewRegistry();
        $views->callback(
            'view',
            async $data ==>
                'Test '.\HackCompat\View\string_value($data['foo'] ?? null),
        );
        $resolver = new EngineResolver();
        $resolver->register('callback', () ==> new CallbackEngine($views));
        return new ResponseFactory(
            new Factory($resolver, $views),
            new Redirector(new Request('GET', '/')),
        );
    }
}

<<__EntryPoint>>
async function laravel_routing_response_factory_test(): Awaitable<void> {
    await (new RoutingResponseFactoryTest())->run();
}
