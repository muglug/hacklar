namespace Hacklar\Test\Laravel\Integration\Routing;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Contracts\Support\Responsable;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Router;

final class ResponsableTestResponse implements Responsable {
    public function toResponse(Request $_request): Response {
        return
            new Response('hello world', 201, dict['X-Test-Header' => 'Taylor']);
    }
}

/**
 * Port of laravel/framework tests/Integration/Routing/ResponsableTest.php.
 *
 * Route handlers return responses, so the handler turns the Responsable
 * into one with Router::toResponse(), as Laravel's router does with a
 * returned Responsable.
 */
final class ResponsableTest extends ApplicationTestCase {
    public async function testResponsableObjectsAreRendered(): Awaitable<void> {
        $this->app->router()->get(
            '/responsable',
            async $request ==>
                Router::toResponse($request, new ResponsableTestResponse()),
        );

        $response = await $this->get('/responsable');

        self::assertEquals(201, $response->status());
        self::assertSame(
            'Taylor',
            $response->headers()['X-Test-Header'] ?? null,
        );
        self::assertSame('hello world', $response->getContent());
    }
}

<<__EntryPoint>>
async function laravel_integration_routing_responsable_test(): Awaitable<void> {
    await (new ResponsableTest())->run();
}
