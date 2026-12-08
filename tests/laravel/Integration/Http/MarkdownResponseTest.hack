namespace Hacklar\Test\Laravel\Integration\Http;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{Redirector, ResponseFactory};
use type HackCompat\View\ViewRegistry;
use type Illuminate\View\Factory;
use type Illuminate\View\Engines\EngineResolver;

/**
 * Port of laravel/framework tests/Integration/Http/MarkdownResponseTest.php.
 *
 * response() is a ResponseFactory.
 */
final class MarkdownResponseTest extends ApplicationTestCase {
    public async function testMarkdownResponse(): Awaitable<void> {
        $this->app
            ->router()
            ->get(
                '/markdown',
                async $_ ==> $this->response()->markdown("# Hello\n\nWorld"),
            );

        $response = await $this->get('/markdown');

        $response->assertOk();
        $response->assertHeader('Content-Type', 'text/markdown; charset=utf-8');
        $response->assertContent("# Hello\n\nWorld");
    }

    public async function testMarkdownResponseWithStatusAndHeaders(
    ): Awaitable<void> {
        $this->app
            ->router()
            ->get(
                '/markdown',
                async $_ ==> $this->response()->markdown(
                    '# Not Found',
                    404,
                    dict['Content-Type' => 'text/html', 'X-Foo' => 'bar'],
                ),
            );

        $response = await $this->get('/markdown');

        $response->assertNotFound();
        $response->assertHeader('Content-Type', 'text/markdown; charset=utf-8');
        $response->assertHeader('X-Foo', 'bar');
        $response->assertContent('# Not Found');
    }

    public async function testMarkdownResponseCanBeNegotiated(
    ): Awaitable<void> {
        $this->app
            ->router()
            ->get(
                '/markdown',
                async (Request $request) ==> $request->wantsMarkdown()
                    ? $this->response()->markdown('# Hello')
                    : new Response('<h1>Hello</h1>'),
            );

        (await $this->get('/markdown', dict['Accept' => 'text/markdown']))
            ->assertHeader('Content-Type', 'text/markdown; charset=utf-8')
            ->assertContent('# Hello');

        (await $this->get('/markdown', dict['Accept' => 'text/html']))
            ->assertHeader('Content-Type', 'text/html; charset=utf-8')
            ->assertContent('<h1>Hello</h1>');
    }

    // The application registers no routing service provider, so the
    // factory is built here; markdown() renders no views.
    private function response(): ResponseFactory {
        return new ResponseFactory(
            new Factory(new EngineResolver(), new ViewRegistry()),
            new Redirector(new Request('GET', '/')),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_http_markdown_response_test(
): Awaitable<void> {
    await (new MarkdownResponseTest())->run();
}
