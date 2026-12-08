namespace Hacklar\Test\Laravel\Integration\Routing;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Http\Response;
use type Illuminate\Routing\ResourceActions;

/**
 * Port of laravel/framework tests/Integration/Routing/RouteApiResourceTest.php.
 *
 * The ApiResourceTestController and ApiResourceTaskController fixtures
 * become ResourceActions shapes whose handlers answer "I`m <action>", and
 * apiResource()->only() is the 'only' resource option.
 */
final class RouteApiResourceTest extends ApplicationTestCase {
    private static function actions(string $suffix = ''): ResourceActions {
        $answer = (string $action) ==> async $_ ==>
            new Response('I`m '.$action.$suffix);
        return shape(
            'index' => $answer('index'),
            'create' => $answer('create'),
            'store' => $answer('store'),
            'show' => $answer('show'),
            'edit' => $answer('edit'),
            'update' => $answer('update'),
            'destroy' => $answer('destroy'),
        );
    }

    public async function testApiResource(): Awaitable<void> {
        $this->app->router()->apiResource('tests', null, self::actions());

        await $this->assertApiResource('tests', '');
    }

    public async function testApiResourceWithOnly(): Awaitable<void> {
        $this->app
            ->router()
            ->apiResource(
                'tests',
                null,
                self::actions(),
                shape('only' => vec['index', 'store']),
            );

        $response = await $this->get('/tests');
        self::assertEquals(200, $response->getStatusCode());
        self::assertSame('I`m index', $response->getContent());

        $response = await $this->post('/tests');
        self::assertEquals(200, $response->getStatusCode());
        self::assertSame('I`m store', $response->getContent());

        self::assertEquals(
            404,
            (await $this->get('/tests/1'))->getStatusCode(),
        );
        self::assertEquals(
            404,
            (await $this->put('/tests/1'))->getStatusCode(),
        );
        self::assertEquals(
            404,
            (await $this->patch('/tests/1'))->getStatusCode(),
        );
        self::assertEquals(
            404,
            (await $this->delete('/tests/1'))->getStatusCode(),
        );
    }

    public async function testApiResources(): Awaitable<void> {
        $this->app
            ->router()
            ->apiResources(dict[
                'tests' => self::actions(),
                'tasks' => self::actions(' tasks'),
            ]);

        await $this->assertApiResource('tests', '');
        await $this->assertApiResource('tasks', ' tasks');
    }

    private async function assertApiResource(
        string $name,
        string $suffix,
    ): Awaitable<void> {
        $response = await $this->get('/'.$name);
        self::assertEquals(200, $response->getStatusCode());
        self::assertSame('I`m index'.$suffix, $response->getContent());

        $response = await $this->post('/'.$name);
        self::assertEquals(200, $response->getStatusCode());
        self::assertSame('I`m store'.$suffix, $response->getContent());

        $response = await $this->get('/'.$name.'/1');
        self::assertEquals(200, $response->getStatusCode());
        self::assertSame('I`m show'.$suffix, $response->getContent());

        $response = await $this->put('/'.$name.'/1');
        self::assertEquals(200, $response->getStatusCode());
        self::assertSame('I`m update'.$suffix, $response->getContent());
        $response = await $this->patch('/'.$name.'/1');
        self::assertEquals(200, $response->getStatusCode());
        self::assertSame('I`m update'.$suffix, $response->getContent());

        $response = await $this->delete('/'.$name.'/1');
        self::assertEquals(200, $response->getStatusCode());
        self::assertSame('I`m destroy'.$suffix, $response->getContent());
    }
}

<<__EntryPoint>>
async function laravel_integration_routing_route_api_resource_test(
): Awaitable<void> {
    await (new RouteApiResourceTest())->run();
}
