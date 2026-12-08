namespace Hacklar\Test\Laravel\Integration\Foundation\Testing\Concerns;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Http\{JsonResponse, Request};
use type Illuminate\Support\Uri;

/**
 * Port of laravel/framework tests/Integration/Foundation/Testing/Concerns/MakeHttpRequestsTest.php.
 *
 * The decode route is registered on the application's router, and returns
 * its array as a JSON response. Request::fullUrl() keeps the query string
 * as it was sent (a deliberate choice, covered by tests/session.hack),
 * where Symfony sorts the parameters, so the expected URL lists them in
 * the order withQuery() wrote them.
 */
final class MakeHttpRequestsTest extends ApplicationTestCase {
    public async function test_it_can_use_uri_to_make_request(
    ): Awaitable<void> {
        $this->app
            ->router()
            ->get(
                'decode',
                async (Request $request) ==> new JsonResponse(dict[
                    'url' => $request->fullUrl(),
                    'query' => $request->query(),
                ]),
            );

        (
            await $this->getJson(
                Uri::of('decode')->withQuery(dict[
                    'editing' => true,
                    'editMode' => 'create',
                    'search' => 'Laravel',
                ]),
            )
        )
            ->assertSuccessful()
            ->assertJson(dict[
                'url' =>
                    'http://localhost/decode?editing=1&editMode=create&search=Laravel',
                'query' => dict[
                    'editing' => '1',
                    'editMode' => 'create',
                    'search' => 'Laravel',
                ],
            ]);
    }
}

<<__EntryPoint>>
async function laravel_integration_foundation_testing_concerns_make_http_requests_test(
): Awaitable<void> {
    await (new MakeHttpRequestsTest())->run();
}
