namespace Hacklar\Test\Laravel\Integration\Foundation;

use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Auth\Access\{
    AuthorizationException,
    Response as GateResponse,
};
use type Illuminate\Contracts\Debug\ShouldntReport;
use type Illuminate\Contracts\Support\Responsable;
use type Illuminate\Foundation\Http\Kernel;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Http\Middleware\PrefersJsonResponses;

/**
 * Port of laravel/framework tests/Integration/Foundation/ExceptionHandlerTest.php.
 *
 * The handler is the application's errors property, so no binding is
 * swapped in. Route closures that throw are async handlers.
 *
 * Left out:
 * - testItReturnsNonZeroExitCodesForUncaughtExceptions (runs a Testbench
 *   application in a child PHP process).
 * - test_it_handles_malformed_error_views_in_production and
 *   test_it_handles_malformed_error_views_in_development (Blade error
 *   views with undefined variables).
 * - test_it_use_custom_json_response_factory_in_exception_handler (the
 *   handler builds its JSON responses directly; it does not resolve a
 *   subclassed ResponseFactory from the container).
 * - test_it_reports_request_exceptions (Monolog TestHandler channel).
 */
final class ExceptionHandlerTest extends ApplicationTestCase {
    public async function testItRendersAuthorizationExceptions(
    ): Awaitable<void> {
        $this->route(() ==> {
            GateResponse::deny('expected message', 321)->authorize();
        });

        (await $this->get('test-route'))
            ->assertStatus(403)
            ->assertSeeText('expected message');

        (await $this->getJson('test-route'))
            ->assertStatus(403)
            ->assertExactJson(dict['message' => 'expected message']);
    }

    public async function testItDoesntReportExceptionsWithShouldntReportInterface(
    ): Awaitable<void> {
        $reported = new Ref(vec[]);
        $this->app->errors->reportable<\Throwable>((\Throwable $e) ==> {
            $reported->value[] = $e;
        });
        $exception = new ExceptionHandlerTestShouldntReportException();
        $this->route(() ==> {
            throw $exception;
        });

        (await $this->getJson('test-route'))
            ->assertStatus(500)
            ->assertSee('shouldnt report');

        self::assertSame(vec[], $reported->value);
    }

    public async function testItRendersAuthorizationExceptionsWithCustomStatusCode(
    ): Awaitable<void> {
        $this->route(() ==> {
            GateResponse::deny('expected message', 321)
                ->withStatus(404)
                ->authorize();
        });

        (await $this->get('test-route'))
            ->assertStatus(404)
            ->assertSeeText('Not Found');

        (await $this->getJson('test-route'))
            ->assertStatus(404)
            ->assertExactJson(dict['message' => 'expected message']);
    }

    public async function testItRendersAuthorizationExceptionsWithStatusCodeTextWhenNoMessageIsSet(
    ): Awaitable<void> {
        $this->route(() ==> {
            GateResponse::denyWithStatus(404)->authorize();
        });

        (await $this->get('test-route'))
            ->assertStatus(404)
            ->assertSeeText('Not Found');

        (await $this->getJson('test-route'))
            ->assertStatus(404)
            ->assertExactJson(dict['message' => 'Not Found']);

        $this->route(() ==> {
            GateResponse::denyWithStatus(418)->authorize();
        });

        (await $this->get('test-route'))
            ->assertStatus(418)
            ->assertSeeText("I'm a teapot", false);

        (await $this->getJson('test-route'))
            ->assertStatus(418)
            ->assertExactJson(dict['message' => "I'm a teapot"]);
    }

    public async function testItRendersAuthorizationExceptionsWithStatusButWithoutResponse(
    ): Awaitable<void> {
        $this->route(() ==> {
            throw (new AuthorizationException())->withStatus(418);
        });

        (await $this->get('test-route'))
            ->assertStatus(418)
            ->assertSeeText("I'm a teapot", false);

        (await $this->getJson('test-route'))
            ->assertStatus(418)
            ->assertExactJson(dict['message' => "I'm a teapot"]);
    }

    public async function testItHasFallbackErrorMessageForUnknownStatusCodes(
    ): Awaitable<void> {
        $this->route(() ==> {
            throw (new AuthorizationException())->withStatus(399);
        });

        (await $this->get('test-route'))
            ->assertStatus(399)
            ->assertSeeText('Whoops, looks like something went wrong.');

        (await $this->getJson('test-route'))
            ->assertStatus(399)
            ->assertExactJson(dict[
                'message' => 'Whoops, looks like something went wrong.',
            ]);
    }

    public async function testItReturns400CodeOnMalformedRequests(
    ): Awaitable<void> {
        (await $this->post('test-route', dict['_method' => '__construct']))
            ->assertStatus(400)
            ->assertSeeText('Bad Request');

        (await $this->postJson('test-route', dict['_method' => '__construct']))
            ->assertStatus(400)
            ->assertExactJson(dict['message' => 'Bad request.']);
    }

    public async function testItRendersAuthorizationExceptionsAsJsonUnderPrefersJsonForBroadAccept(
    ): Awaitable<void> {
        $this->preferJson();
        $this->route(() ==> {
            GateResponse::deny('expected message', 321)->authorize();
        });

        (await $this->get('test-route', dict['Accept' => '*/*']))
            ->assertForbidden()
            ->assertExactJson(dict['message' => 'expected message']);
    }

    public async function testItStillRendersAuthorizationExceptionsAsHtmlForExplicitHtmlAcceptUnderPrefersJson(
    ): Awaitable<void> {
        $this->preferJson();
        $this->route(() ==> {
            GateResponse::deny('expected message', 321)->authorize();
        });

        (await $this->get('test-route', dict['Accept' => 'text/html']))
            ->assertForbidden()
            ->assertSeeText('expected message')
            ->assertHeader('Content-Type', 'text/html; charset=UTF-8');
    }

    private function route((function(): void) $action): void {
        $this->app
            ->router()
            ->get('test-route', async (Request $_): Awaitable<Response> ==> {
                $action();
                return new Response('');
            });
    }

    private function preferJson(): void {
        $middleware = new PrefersJsonResponses();
        $this->app
            ->get<Kernel>()
            ->prependMiddleware(
                ($request, $next) ==> $middleware->handle($request, $next),
            );
    }
}

final class ExceptionHandlerTestShouldntReportException
    extends \Exception
    implements ShouldntReport, Responsable {
    public function toResponse(Request $_request): Response {
        return new Response('shouldnt report', 500);
    }
}

<<__EntryPoint>>
async function laravel_integration_foundation_exception_handler_test(
): Awaitable<void> {
    await (new ExceptionHandlerTest())->run();
}
