namespace Hacklar\Test\Laravel\Integration\Http;

use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Client\{Factory, HttpClientEvent, Request, Response};
use type Illuminate\Http\Client\Events\RequestSending;
use type Illuminate\Support\Testing\Fakes\EventFake;

/**
 * Port of laravel/framework tests/Integration/Http/HttpClientTest.php.
 *
 * Each case uses its own Factory (the Http facade's service); the event
 * fake is the factory's dispatcher in place of Event::fake(). Laravel's
 * getGlobalMiddleware macro reads the factory's global middleware, which
 * the Hack Factory exposes as getGlobalMiddleware(), and the facade flush
 * is a second read from the same factory instance.
 * testAsyncCanHandleThrownException awaits the async request, so the
 * exception thrown by afterResponse() is caught where Guzzle's wait()
 * returns it. Requests without a base URL take an absolute URL, so
 * Http::get('laravel.com') is a get of http://laravel.com.
 *
 * Left out: testPoolCanForwardToUnderlyingPromise and
 * testForwardsCallsToPromise chain then() on Guzzle promises; pooled and
 * async requests here are Awaitables, which the caller awaits.
 */
final class HttpClientTest extends TestCase {
    public async function testGlobalMiddlewarePersistsBeforeWeDispatchEvent(
    ): Awaitable<void> {
        $events = new EventFake<HttpClientEvent>();
        $http = new Factory(null, $events);
        $http->fake();

        $http->globalRequestMiddleware(
            $request ==> $request->withHeader('User-Agent', 'Facade/1.0'),
        );

        await $http->get('http://laravel.com');

        $events->assertDispatched<RequestSending>(
            $event ==>
                C\contains($event->request->header('User-Agent'), 'Facade/1.0'),
        );
    }

    public function testGlobalMiddlewarePersistsAfterFacadeFlush(): void {
        $http = new Factory();
        $http->globalRequestMiddleware(
            $request ==>
                $request->withHeader('User-Agent', 'Example Application/1.0'),
        );
        $http->globalRequestMiddleware(
            $request ==>
                $request->withHeader('User-Agent', 'Example Application/1.0'),
        );

        self::assertCount(2, $http->getGlobalMiddleware());
        self::assertCount(2, $http->getGlobalMiddleware());
    }

    public async function testCanSetRequestAttributes(): Awaitable<void> {
        $http = new Factory();
        $http->fake(dict[
            '*' => async (Request $request) ==> {
                switch ($request->attributes()['name'] ?? null) {
                    case 'first':
                        return Factory::response('first response');
                    case 'second':
                        return Factory::response('second response');
                    default:
                        return Factory::response('unnamed');
                }
            },
        ]);

        $url =
            'https://some-store.myshopify.com/admin/api/2025-10/graphql.json';
        $response1 =
            await $http->withAttributes(dict['name' => 'first'])->get($url);
        $response2 =
            await $http->withAttributes(dict['name' => 'second'])->get($url);
        $response3 = await $http->get($url);
        $response4 =
            await $http->withAttributes(dict['name' => 'fourth'])->get($url);

        self::assertSame('first response', $response1->body());
        self::assertSame('second response', $response2->body());
        self::assertSame('unnamed', $response3->body());
        self::assertSame('unnamed', $response4->body());
    }

    public async function testAsyncCanHandleThrownException(): Awaitable<void> {
        $http = new Factory();
        $http->fake(dict['*' => Factory::response(dict['luke' => 'kuzmish'])]);

        $thrown = new \RuntimeException();
        $actual = null;
        try {
            await $http->async()
                ->afterResponse(
                    (Response $response) ==> {
                        if ($response->json('luke') === 'kuzmish')
                            throw $thrown;
                        return null;
                    },
                )
                ->get('https://cosmastech.com');
        } catch (\RuntimeException $e) {
            $actual = $e;
        }

        self::assertSame($thrown, $actual);
    }
}

<<__EntryPoint>>
async function laravel_integration_http_http_client_test(): Awaitable<void> {
    await (new HttpClientTest())->run();
}
