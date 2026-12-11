namespace Hacklar\Test\Laravel\Foundation;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\{
    MultipleRecordsFoundException,
    RecordsNotFoundException,
};
use type HackCompat\View\Engines\CallbackEngine;
use type HackCompat\View\ViewRegistry;
use type Illuminate\Container\Container;
use type Illuminate\Foundation\Exceptions\Handler;
use type Illuminate\View\Engines\EngineResolver;
use type Illuminate\View\Factory;
use type Illuminate\Http\Request;
use type Illuminate\Session\{ArraySessionHandler, Store};
use type Illuminate\Support\Lottery;
use type Illuminate\Validation\ValidationException;

final class FoundationExceptionsHandlerTestCustomException extends \Exception {}

/**
 * Port of cases from laravel/framework
 * tests/Foundation/FoundationExceptionsHandlerTest.php.
 *
 * Hack differences:
 * - The handler takes the debug flag and a logger rather than a container,
 *   and report() and render() take the request. The logger writes JSON
 *   lines, which the tests decode in place of Laravel's LoggerSpy.
 * - shouldReturnJson() is protected, so the JSON cases check the rendered
 *   response's Content-Type; the request's Accept header decides it.
 * - dontRetry takes a vec of class names, and dontRetryWhen and
 *   throttleUsing callbacks take any Throwable where Laravel reads the
 *   type from the closure. Throttle callbacks return a Lottery or null.
 * - JSON error bodies are not pretty-printed.
 *
 * Left out:
 * - Exceptions with their own report(), context() or render() methods,
 *   reportable/renderable checks through them, and Responsable exceptions
 *   (Hack does not look these up without reflection):
 *   testHandlerCallsContextMethodIfPresent,
 *   testHandlerReportsExceptionWhenUnReportable,
 *   testHandlerCallsReportMethodWithDependencies,
 *   testReturnsResponseFromRenderableException,
 *   testReturnsResponseFromMappedRenderableException,
 *   testReturnsCustomResponseWhenExceptionImplementsResponsable.
 * - Callable-class callbacks (invokable objects resolved by class name):
 *   testHandlerReportsExceptionUsingCallableClass,
 *   testReturnsCustomResponseFromCallableClass.
 * - Debug stack traces in JSON (PHP trace frames):
 *   testReturnsJsonWithStackTraceWhenAjaxRequestAndDebugTrue.
 * - Symfony's SuspiciousOperationException is not ported:
 *   testSuspiciousOperationReturns400WithoutReporting.
 * - The error-view cases register "errors::<status>" callback views in a
 *   view factory bound in the global container, in place of Laravel's
 *   FakeErrorViewFactory; there are no error view paths to register. The
 *   handler is final, so they render through handle() and check the page
 *   rather than call getHttpExceptionView() from a subclass.
 *   testRendersRegisteredErrorView is a Hack addition.
 * - The PHPUnit assertThrows/assertDoesntThrow cases, which test PHPUnit's
 *   own failure messages: testAssertExceptionIsThrown,
 *   testAssertNoExceptionIsThrown.
 * - File validation through a mocked uploaded file: testValidateFileMethod.
 * - The RateLimiter throttle cases (the rate limiter is asynchronous and
 *   the handler's report() is not): testItDoesNotThrottleExceptionsWhenUnlimitedLimit,
 *   testItRescuesExceptionsIfThereIsAnIssueResolvingTheRateLimiter,
 *   testItRescuesExceptionsIfThereIsAnIssueWithTheRateLimiter,
 *   testItCanRateLimitExceptions, testRateLimitExpiresOnBoundary.
 */
final class FoundationExceptionsHandlerTest extends TestCase {
    private vec<dict<arraykey, mixed>> $logs = vec[];
    private Handler $handler;

    public function __construct() {
        $this->handler = new Handler();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->logs = vec[];
        $this->handler = $this->newHandler(false);
    }

    private function newHandler(bool $debug): Handler {
        return new Handler(
            $debug,
            new \Illuminate\Log\Logger(\Hacklar\LogLevel::DEBUG, $line ==> {
                $this->logs[] = dict<arraykey, mixed>(
                    \json_decode($line, true, 512, \JSON_FB_HACK_ARRAYS)
                        as dict<_, _>,
                );
            }),
        );
    }

    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
    }

    // Binds a view factory with the given callback views in the global
    // container, where getHttpExceptionView() looks.
    private static function bindErrorViews(
        dict<string, \HackCompat\View\ViewRenderer> $views,
    ): void {
        $registry = new ViewRegistry();
        foreach ($views as $name => $renderer)
            $registry->callback($name, $renderer);
        $resolver = new EngineResolver();
        $resolver->register('callback', () ==> new CallbackEngine($registry));
        $container = new Container();
        $container->instance<Factory>(new Factory($resolver, $registry));
        Container::setInstance($container);
    }

    public function testItReturnsSpecificErrorViewIfExists(): void {
        self::bindErrorViews(dict[
            'errors::502' => async $_ ==> 'specific',
            'errors::5xx' => async $_ ==> 'fallback',
        ]);

        self::assertSame('specific', $this->errorPage(502)->body);
    }

    public function testItReturnsFallbackErrorViewIfExists(): void {
        self::bindErrorViews(dict['errors::5xx' => async $_ ==> 'fallback']);

        self::assertSame('fallback', $this->errorPage(502)->body);
    }

    public function testItReturnsNullIfNoErrorViewExists(): void {
        self::bindErrorViews(dict['errors::5xx' => async $_ ==> 'fallback']);

        // Without an errors::404 or errors::4xx view, the built-in page.
        self::assertTrue(
            Str\contains($this->errorPage(404)->body, '<h1>404</h1>'),
        );
    }

    public function testRendersRegisteredErrorView(): void {
        self::bindErrorViews(dict[
            'errors::404' => async $data ==> {
                $e = $data['exception'] ?? null;
                $errors = $data['errors'] ?? null;
                return 'Custom '.
                    ($e is \Throwable ? $e->getMessage() : '').
                    ($errors is \Illuminate\Support\ViewErrorBag ? ' bag' : '');
            },
        ]);

        $response = $this->errorPage(404, 'missing');

        self::assertSame(404, $response->status);
        self::assertSame('Custom missing bag', $response->body);
        self::assertSame('no-store', $response->headers['Cache-Control'] ?? '');
    }

    public function testItDoesNotCrashIfErrorViewThrowsWhileRenderingAndDebugFalse(
    ): void {
        // When debug is false, the exception thrown while rendering the
        // error view should not bubble as this may trigger an infinite loop.
        self::bindErrorViews(dict[
            'errors::404' => async $_ ==> {
                throw new \Exception('Rendering this view throws an exception');
            },
        ]);

        $response = $this->errorPage(404);

        self::assertSame(404, $response->status);
        self::assertSame('error', $this->log(0)['level'] ?? null);
    }

    public function testItDoesNotCrashIfErrorViewThrowsWhileRenderingAndDebugTrue(
    ): void {
        // When debug is true, it is OK to bubble the exception thrown while
        // rendering the error view.
        self::bindErrorViews(dict[
            'errors::404' => async $_ ==> {
                throw new \Exception('Rendering this view throws an exception');
            },
        ]);
        $this->handler = $this->newHandler(true);

        self::assertThrows(
            \Exception::class,
            () ==> $this->errorPage(404),
            'Rendering this view throws an exception',
        );
    }

    private function errorPage(
        int $status,
        string $message = '',
    ): \Illuminate\Http\Response {
        return $this->handler
            ->handle(
                self::request(),
                new \Hacklar\HttpError($status, $message),
            );
    }

    private static function request(string $accept = 'text/html'): Request {
        return new Request('GET', '/', '', dict['accept' => $accept]);
    }

    private function log(int $index): dict<arraykey, mixed> {
        return $this->logs[$index] ?? dict[];
    }

    private function context(int $index): dict<arraykey, mixed> {
        $context = $this->log($index)['context'] ?? null;
        return $context is dict<_, _> ? dict($context) : dict[];
    }

    // Not upstream: the text log format writes the reported exception as
    // Monolog's LineFormatter does, since the context holds the Throwable.
    public function testTextLogLineWritesTheReportedException(): void {
        $lines = new \HH\Lib\Ref<vec<string>>(vec[]);
        $handler = new Handler(
            false,
            \Illuminate\Log\Logger::channels(vec[shape(
                'level' => \Hacklar\LogLevel::DEBUG,
                'format' => \Hacklar\LogFormat::TEXT,
                'write' => (string $line) ==> {
                    $lines->value[] = $line;
                },
            )]),
        );

        $handler->report(
            self::request(),
            new \RuntimeException(
                'Exception message',
                3,
                new \LogicException('Root cause'),
            ),
        );

        $line = C\onlyx($lines->value);
        self::assertStringContainsString(
            '"exception":"[object] (RuntimeException(code: 3): Exception message at ',
            $line,
        );
        self::assertStringContainsString(
            '[previous exception] [object] (LogicException(code: 0): Root cause at ',
            $line,
        );
    }

    public function testHandlerReportsExceptionAsContext(): void {
        $this->handler
            ->report(
                self::request(),
                new \RuntimeException('Exception message'),
            );

        self::assertSame('error', $this->log(0)['level'] ?? null);
        self::assertSame('Exception message', $this->log(0)['message'] ?? null);
        self::assertArrayHasKey('exception', $this->context(0));
    }

    public function testHandlerReportsExceptionWithCustomLogLevel(): void {
        $this->handler->level(
            \InvalidArgumentException::class,
            \Hacklar\LogLevel::CRITICAL,
        );
        $this->handler
            ->level(\OutOfRangeException::class, \Hacklar\LogLevel::NOTICE);

        $this->handler->report(
            self::request(),
            new \InvalidArgumentException('Critical message'),
        );
        $this->handler
            ->report(self::request(), new \RuntimeException('Error message'));
        $this->handler
            ->report(
                self::request(),
                new \OutOfRangeException('Custom message'),
            );

        self::assertSame('critical', $this->log(0)['level'] ?? null);
        self::assertSame('Critical message', $this->log(0)['message'] ?? null);
        self::assertSame('error', $this->log(1)['level'] ?? null);
        self::assertSame('Error message', $this->log(1)['message'] ?? null);
        self::assertSame('notice', $this->log(2)['level'] ?? null);
        self::assertSame('Custom message', $this->log(2)['message'] ?? null);
        self::assertArrayHasKey('exception', $this->context(2));
    }

    public function testHandlerIgnoresNotReportableExceptions(): void {
        $this->handler->ignore(\RuntimeException::class);

        $this->handler
            ->report(
                self::request(),
                new \RuntimeException('Exception message'),
            );

        self::assertCount(0, $this->logs);
    }

    public function testShouldReturnJsonWhen(): void {
        $exception = new \Exception('My custom error message');
        $request = self::request();
        $seen = new \HH\Lib\Ref(vec[]);
        $this->handler->shouldRenderJsonWhen(($r, $e) ==> {
            $seen->value[] = $r === $request && $e === $exception;
            return true;
        });

        $response = $this->handler->handle($request, $exception);

        self::assertSame(vec[true], $seen->value);
        self::assertStringStartsWith(
            'application/json',
            $response->headers['Content-Type'] ?? '',
        );
    }

    public function testReturnsCustomResponseFromRenderableCallback(): void {
        $request = self::request();
        $this->handler->renderable(
            ($r, $e) ==> $r === $request &&
                $e is FoundationExceptionsHandlerTestCustomException
                ? new \Illuminate\Http\Response(
                    '{"response":"My custom exception response"}',
                )
                : null,
        );

        $response = $this->handler->handle(
            $request,
            new FoundationExceptionsHandlerTestCustomException(),
        );

        self::assertSame(
            '{"response":"My custom exception response"}',
            $response->body,
        );
    }

    public function testShouldntRetryDefaultsToFalse(): void {
        self::assertFalse(
            $this->handler->shouldStopRetries(
                new FoundationExceptionsHandlerTestCustomException(),
            ),
        );
    }

    public function testShouldntRetryUsesRegisteredExceptionClass(): void {
        $this->handler
            ->dontRetry(
                vec[FoundationExceptionsHandlerTestCustomException::class],
            );

        self::assertTrue(
            $this->handler->shouldStopRetries(
                new FoundationExceptionsHandlerTestCustomException(),
            ),
        );
        self::assertFalse(
            $this->handler->shouldStopRetries(new \RuntimeException()),
        );
    }

    public function testShouldntRetryUsesRegisteredCallback(): void {
        $this->handler->dontRetryWhen(
            $e ==> $e is FoundationExceptionsHandlerTestCustomException,
        );

        self::assertTrue(
            $this->handler->shouldStopRetries(
                new FoundationExceptionsHandlerTestCustomException(),
            ),
        );
    }

    public function testShouldntRetryIgnoresFalseCallbackResult(): void {
        $this->handler->dontRetryWhen($_ ==> false);

        self::assertFalse(
            $this->handler->shouldStopRetries(
                new FoundationExceptionsHandlerTestCustomException(),
            ),
        );
    }

    public function testReturnsJsonWithoutStackTraceWhenAjaxRequestAndDebugFalseAndExceptionMessageIsMasked(
    ): void {
        $response = $this->handler
            ->handle(
                self::request('application/json'),
                new \Exception('This error message should not be visible'),
            )
            ->body;

        self::assertStringContainsString('"message":"Server Error"', $response);
        self::assertStringNotContainsString('<!DOCTYPE html>', $response);
        self::assertStringNotContainsString(
            'This error message should not be visible',
            $response,
        );
        self::assertStringNotContainsString('"trace":', $response);
    }

    public function testReturnsJsonWithoutStackTraceWhenAjaxRequestAndDebugFalseAndHttpExceptionErrorIsShown(
    ): void {
        $response = $this->handler
            ->handle(
                self::request('application/json'),
                new \Hacklar\HttpError(403, 'My custom error message'),
            )
            ->body;

        self::assertStringContainsString(
            '"message":"My custom error message"',
            $response,
        );
        self::assertStringNotContainsString(
            '"message":"Server Error"',
            $response,
        );
    }

    public function testReturnsJsonWithoutStackTraceWhenAjaxRequestAndDebugFalseAndAccessDeniedHttpExceptionErrorIsShown(
    ): void {
        $response = $this->handler->handle(
            self::request('application/json'),
            new \Illuminate\Auth\Access\AuthorizationException(
                'My custom error message',
            ),
        );

        self::assertSame(403, $response->status);
        self::assertStringContainsString(
            '"message":"My custom error message"',
            $response->body,
        );
    }

    public async function testInvalidUsesErrorBagWhenStringAndFallsBackWhenNotString(
    ): Awaitable<void> {
        $exception = ValidationException::withMessages(dict[
            'error' => 'My custom validation exception',
        ]);
        $exception->redirectTo = '/';
        $exception->errorBag = 'default_bag';

        $request = new Request('POST', '/', '', dict['accept' => 'text/html']);
        $request->session =
            await Store::open(new ArraySessionHandler(1), $request);
        $request->merge(dict['_error_bag' => 'custom_bag']);
        $response = $this->handler->handle($request, $exception);
        self::assertSame(302, $response->status);
        self::assertSame(vec['custom_bag'], Vec\keys(self::bags($request)));

        $request = new Request('POST', '/', '', dict['accept' => 'text/html']);
        $request->session =
            await Store::open(new ArraySessionHandler(1), $request);
        $request->merge(dict['_error_bag' => vec['invalid_array_bag']]);
        $this->handler->handle($request, $exception);
        self::assertSame(vec['default_bag'], Vec\keys(self::bags($request)));
    }

    private static function bags(Request $request): dict<arraykey, mixed> {
        $bags = $request->session?->get('errors');
        return $bags is dict<_, _> ? dict($bags) : dict[];
    }

    public function testRecordsNotFoundReturns404WithoutReporting(): void {
        $handler = $this->newHandler(true);
        $response = $handler->handle(
            self::request('application/json'),
            new RecordsNotFoundException(),
        );

        self::assertSame(404, $response->status);
        self::assertStringContainsString(
            '"message":"Not found."',
            $response->body,
        );

        $handler->report(self::request(), new RecordsNotFoundException());
        self::assertCount(0, $this->logs);
    }

    public function testMultipleRecordsFoundIsReported(): void {
        $this->handler
            ->report(self::request(), new MultipleRecordsFoundException(2));

        self::assertSame('error', $this->log(0)['level'] ?? null);
        self::assertSame(
            '2 records were found.',
            $this->log(0)['message'] ?? null,
        );
        self::assertArrayHasKey('exception', $this->context(0));
    }

    private function collectReported(): \HH\Lib\Ref<vec<\Throwable>> {
        $reported = new \HH\Lib\Ref(vec[]);
        $this->handler->reportable<\Throwable>((\Throwable $e) ==> {
            $reported->value[] = $e;
            return false;
        });
        return $reported;
    }

    public function testItReportsDuplicateExceptions(): void {
        $reported = $this->collectReported();

        $one = new \RuntimeException('foo');
        $two = new \RuntimeException('foo');
        $this->handler->report(self::request(), $one);
        $this->handler->report(self::request(), $one);
        $this->handler->report(self::request(), $two);

        self::assertTrue($reported->value === vec[$one, $one, $two]);
    }

    public function testItCanDedupeExceptions(): void {
        $reported = $this->collectReported();

        $this->handler->dontReportDuplicates();
        $one = new \RuntimeException('foo');
        $two = new \RuntimeException('foo');
        $this->handler->report(self::request(), $one);
        $this->handler->report(self::request(), $one);
        $this->handler->report(self::request(), $two);

        self::assertTrue($reported->value === vec[$one, $two]);
    }

    public function testItCanSkipExceptionReportingUsingCallback(): void {
        $reported = $this->collectReported();
        $e1 = new \RuntimeException('foo');
        $e2 = new \RuntimeException('bar');

        $this->handler->dontReportWhen($e ==> $e->getMessage() === 'foo');

        $this->handler->report(self::request(), $e1);
        $this->handler->report(self::request(), $e2);
        $this->handler->report(self::request(), $e1);

        self::assertTrue($reported->value === vec[$e2]);
    }

    public function testItDoesNotThrottleExceptionsByDefault(): void {
        $reported = $this->collectReported();

        for ($i = 0; $i < 100; $i++) {
            $this->handler->report(
                self::request(),
                new \RuntimeException('Exception '.$i),
            );
        }

        self::assertCount(100, $reported->value);
    }

    public function testItDoesNotThrottleExceptionsWhenNullReturned(): void {
        $this->handler->throttleUsing($_ ==> null);
        $reported = $this->collectReported();

        for ($i = 0; $i < 100; $i++) {
            $this->handler->report(
                self::request(),
                new \RuntimeException('Exception '.$i),
            );
        }

        self::assertCount(100, $reported->value);
    }

    public function testItCanSampleExceptionsByClass(): void {
        $this->handler->throttleUsing(
            $e ==> $e is \RuntimeException ? Lottery::odds(2, 10) : null,
        );
        Lottery::forceResultWithSequence(vec[
            true,
            false,
            false,
            false,
            false,
            true,
            false,
            false,
            false,
            false,
        ]);
        $reported = $this->collectReported();

        try {
            for ($i = 0; $i < 10; $i++) {
                $this->handler
                    ->report(self::request(), new \Exception('Exception '.$i));
                $this->handler->report(
                    self::request(),
                    new \RuntimeException('RuntimeException '.$i),
                );
            }
        } finally {
            Lottery::determineResultsNormally();
        }

        $runtime = C\count(
            Vec\filter($reported->value, $e ==> $e is \RuntimeException),
        );
        self::assertSame(10, C\count($reported->value) - $runtime);
        self::assertSame(2, $runtime);
    }

    public function testItRescuesExceptionsWhileThrottlingAndReports(): void {
        $this->handler->throttleUsing($_ ==> {
            throw new \RuntimeException(
                'Something went wrong in the throttle method.',
            );
        });
        $reported = $this->collectReported();

        $this->handler->report(
            self::request(),
            new \Exception('Something in the app went wrong.'),
        );

        self::assertCount(1, $reported->value);
        self::assertSame(
            'Something in the app went wrong.',
            $reported->value[0]->getMessage(),
        );
    }

    public function testIsReportingWhileLogging(): void {
        $error = new \RuntimeException('watched');
        $during = new \HH\Lib\Ref(false);
        $this->handler->reportUsing(($_, $e) ==> {
            $during->value = $this->handler->isReporting($e);
        });

        $this->handler->report(self::request(), $error);

        self::assertTrue($during->value);
        self::assertFalse($this->handler->isReporting($error));
    }

    public function testRendersHtmlErrorPages(): void {
        $response = $this->handler
            ->handle(self::request(), new \Hacklar\HttpError(418, '<teapot>'));

        self::assertSame(418, $response->status);
        self::assertStringContainsString('&lt;teapot&gt;', $response->body);
        self::assertSame('no-store', $response->headers['Cache-Control'] ?? '');
        self::assertTrue(Str\contains($response->body, '<h1>418</h1>'));
    }
}

<<__EntryPoint>>
async function laravel_foundation_exceptions_handler_test(): Awaitable<void> {
    await (new FoundationExceptionsHandlerTest())->run();
}
