namespace Hacklar\Test\Laravel\Integration\Support;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Database\Eloquent\ModelNotFoundException;
use type Illuminate\Foundation\Exceptions\Handler;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Support\Facades\Exceptions;
use type Illuminate\Support\Testing\Fakes\ExceptionHandlerFake;
use type Illuminate\Validation\ValidationException;

/**
 * Port of laravel/framework tests/Integration/Support/ExceptionsFacadeTest.php.
 *
 * Hack differences: the handler's report() takes the request (for its
 * logger), so Laravel's report($e) helper is Exceptions::report($request,
 * $e) here. The fake's truth tests take any Throwable and check the class
 * themselves (Laravel filters by the closure's parameter type), and a
 * failed closure assertion names "Closure" rather than that type. Failed
 * fake assertions are invariant violations. Laravel's fake replaces the
 * ExceptionHandler binding; here the application's handler forwards its
 * reports to the active fake, so route errors reach it as in Laravel. A
 * validation failure is thrown as ValidationException::withMessages.
 *
 * Left out: the rescue() cases
 * (testThrowOnReportRegardlessOfTheCallingOrderOfWithoutExceptionHandling,
 * testThrowOnReportRegardlessOfTheCallingOrderOfWithExceptionHandling,
 * testFakingExceptionsThatShouldNotBeReportedWithRescueAndWithoutExceptionHandling,
 * testRescue, testRescueWithoutReport; the rescue() helper is not ported),
 * testFlowBetweenFakeAndTestExceptionHandling and
 * testFlowBetweenTestExceptionHandlingAndFake (they compare the anonymous
 * handler class Laravel swaps in through reflection; the handler here
 * records withoutHandling() instead), testResolvesExceptionHandler (no
 * ExceptionHandler contract), and testWithDeprecationHandling /
 * testWithoutDeprecationHandler (str_contains(null) is a type error in Hack,
 * not a deprecation).
 */
final class ExceptionsFacadeTest extends ApplicationTestCase {
    private static function request(): Request {
        return Request::create('/');
    }

    private static function report(\Throwable $e): void {
        Exceptions::report(self::request(), $e);
    }

    private function route(
        string $uri,
        (function(Request): mixed) $action,
    ): void {
        $this->app()
            ->router()
            ->get($uri, async (Request $request) ==> {
                $action($request);
                return new Response('');
            });
    }

    private static function message(
        classname<\Throwable> $class,
        string $message,
    ): (function(\Throwable): bool) {
        return (\Throwable $e) ==>
            \is_a($e, $class) && $e->getMessage() === $message;
    }

    private static function assertFails(
        string $message,
        (function(): mixed) $test,
    ): void {
        self::assertThrows(\HH\InvariantException::class, $test, $message);
    }

    public function testFakeAssertReported(): void {
        Exceptions::fake();

        $thrownException = new \RuntimeException('test 1');
        Exceptions::report(self::request(), $thrownException);
        self::report(new \RuntimeException('test 2'));

        Exceptions::assertReported(\RuntimeException::class);
        Exceptions::assertReported(
            self::message(\RuntimeException::class, 'test 1'),
        );
        Exceptions::assertReported(
            self::message(\RuntimeException::class, 'test 2'),
        );
        Exceptions::assertReportedCount(2);

        $reported = Exceptions::reported();
        self::assertCount(2, $reported);
        self::assertSame($thrownException, $reported[0]);
    }

    public function testFakeAssertReportedCount(): void {
        Exceptions::fake();

        self::report(new \RuntimeException('test 1'));
        self::report(new \RuntimeException('test 2'));

        Exceptions::assertReportedCount(2);
    }

    public function testFakeAssertReportedCountMayFail(): void {
        Exceptions::fake();

        self::report(new \RuntimeException('test 1'));
        self::report(new \RuntimeException('test 2'));

        self::assertFails(
            'The total number of exceptions reported was 2 instead of 1.',
            () ==> Exceptions::assertReportedCount(1),
        );
    }

    public function testFakeAssertReportedWithFakedExceptions(): void {
        Exceptions::fake(vec[\RuntimeException::class]);

        self::report(new \RuntimeException('test 1'));
        self::report(new \RuntimeException('test 2'));
        self::report(new \InvalidArgumentException('test 3'));

        Exceptions::assertReported(\RuntimeException::class);
        Exceptions::assertReported(
            self::message(\RuntimeException::class, 'test 1'),
        );
        Exceptions::assertReported(
            self::message(\RuntimeException::class, 'test 2'),
        );

        Exceptions::assertNotReported(\InvalidArgumentException::class);
        Exceptions::assertReportedCount(2);
    }

    public function testFakeAssertReportedAsStringMayFail(): void {
        Exceptions::fake();

        self::report(new \RuntimeException('test 1'));

        Exceptions::assertReportedCount(1);
        self::assertFails(
            'The expected [InvalidArgumentException] exception was not reported.',
            () ==> Exceptions::assertReported(\InvalidArgumentException::class),
        );
    }

    public function testFakeAssertReportedAsClosureMayFail(): void {
        Exceptions::fake();

        self::report(new \RuntimeException('test 1'));

        Exceptions::assertReportedCount(1);
        self::assertFails(
            'The expected [Closure] exception was not reported.',
            () ==> Exceptions::assertReported(
                self::message(\InvalidArgumentException::class, 'test 2'),
            ),
        );
    }

    public function testFakeAssertReportedWithFakedExceptionsMayFail(): void {
        Exceptions::fake(vec[\InvalidArgumentException::class]);

        self::report(new \InvalidArgumentException('test 1'));
        self::report(new \RuntimeException('test 2'));

        Exceptions::assertReported(\InvalidArgumentException::class);
        self::assertFails(
            'The expected [RuntimeException] exception was not reported.',
            () ==> Exceptions::assertReported(\RuntimeException::class),
        );
    }

    public function testFakeAssertNotReported(): void {
        Exceptions::fake();

        self::report(new \RuntimeException('test 1'));
        self::report(new \RuntimeException('test 2'));

        Exceptions::assertNotReported(\InvalidArgumentException::class);
        foreach (vec['test 1', 'test 2', 'test 3', 'test 4'] as $message) {
            Exceptions::assertNotReported(
                self::message(\InvalidArgumentException::class, $message),
            );
        }

        Exceptions::assertReportedCount(2);
    }

    public function testFakeAssertNotReportedWithFakedExceptions(): void {
        Exceptions::fake(vec[\InvalidArgumentException::class]);

        self::report(new \RuntimeException('test 2'));

        Exceptions::assertNotReported(\InvalidArgumentException::class);
        Exceptions::assertNotReported(\RuntimeException::class);
    }

    public function testFakeAssertNotReportedMayFail(): void {
        Exceptions::fake();

        self::report(new \RuntimeException('test 1'));

        self::assertFails(
            'The expected [RuntimeException] exception was reported.',
            () ==> Exceptions::assertNotReported(\RuntimeException::class),
        );
    }

    public function testFakeAssertNotReportedAsClosureMayFail(): void {
        Exceptions::fake();

        self::report(new \RuntimeException('test 1'));

        self::assertFails(
            'The expected [Closure] exception was reported.',
            () ==> Exceptions::assertNotReported(
                self::message(\RuntimeException::class, 'test 1'),
            ),
        );
    }

    public function testFakeAssertNothingReported(): void {
        Exceptions::fake();

        Exceptions::assertNothingReported();
    }

    public function testFakeAssertNothingReportedWithFakedExceptions(): void {
        Exceptions::fake(vec[\InvalidArgumentException::class]);

        self::report(new \RuntimeException('test 1'));

        Exceptions::assertNothingReported();
    }

    public function testFakeAssertNothingReportedMayFail(): void {
        Exceptions::fake();

        self::report(new \RuntimeException('test 1'));
        self::report(new \RuntimeException('test 2'));
        self::report(new \InvalidArgumentException('test 3'));

        self::assertFails(
            'The following exceptions were reported: RuntimeException, RuntimeException, InvalidArgumentException.',
            () ==> Exceptions::assertNothingReported(),
        );
    }

    public function testFakeMethodReturnsExceptionHandlerFake(): void {
        $fake = Exceptions::fake();
        self::assertInstanceOf(ExceptionHandlerFake::class, $fake);
        self::assertInstanceOf(Handler::class, $fake->handler());

        $fake = Exceptions::fake();
        self::assertInstanceOf(ExceptionHandlerFake::class, $fake);
        self::assertInstanceOf(Handler::class, $fake->handler());
    }

    public function testReportedExceptionsAreNotThrownByDefault(): void {
        self::report(new \Exception('Test exception'));

        self::assertTrue(true);
    }

    public async function testReportedExceptionsAreNotThrownByDefaultWithExceptionHandling(
    ): Awaitable<void> {
        $this->route(
            '/',
            $request ==>
                Exceptions::report($request, new \Exception('Test exception')),
        );

        (await $this->get('/'))->assertStatus(200);
    }

    public async function testReportedExceptionsAreNotThrownByDefaultWithoutExceptionHandling(
    ): Awaitable<void> {
        $this->withoutExceptionHandling();

        $this->route(
            '/',
            $request ==>
                Exceptions::report($request, new \Exception('Test exception')),
        );

        (await $this->get('/'))->assertStatus(200);
    }

    public function testThrowOnReport(): void {
        Exceptions::fake()->throwOnReport();

        self::assertThrows(
            \Exception::class,
            () ==> self::report(new \Exception('Test exception')),
            'Test exception',
        );
    }

    public async function testThrowOnReportDoesNotThrowExceptionsThatShouldNotBeReported(
    ): Awaitable<void> {
        Exceptions::fake()->throwOnReport();

        $this->route('/302', $_ ==> {
            throw ValidationException::withMessages(
                dict['name' => vec['The name field is required.']],
            );
        });

        (await $this->get('/302'))->assertStatus(302);

        $this->route('/404', $_ ==> {
            throw new ModelNotFoundException();
        });

        (await $this->get('/404'))->assertStatus(404);

        Exceptions::assertReportedCount(0);
    }

    public async function testThrowOnReportWithExceptionHandling(
    ): Awaitable<void> {
        Exceptions::fake()->throwOnReport();

        $this->route(
            '/',
            $request ==>
                Exceptions::report($request, new \Exception('Test exception')),
        );

        await self::assertThrowsAsync(
            \Exception::class,
            () ==> $this->get('/'),
            'Test exception',
        );
    }

    public async function testThrowOnReportWithoutExceptionHandling(
    ): Awaitable<void> {
        Exceptions::fake()->throwOnReport();

        $this->withoutExceptionHandling();

        $this->route(
            '/',
            $request ==>
                Exceptions::report($request, new \Exception('Test exception')),
        );

        await self::assertThrowsAsync(
            \Exception::class,
            () ==> $this->get('/'),
            'Test exception',
        );
    }

    public function testThrowOnReportWithFakedExceptions(): void {
        Exceptions::fake(vec[\InvalidArgumentException::class])
            ->throwOnReport();

        self::assertThrows(\InvalidArgumentException::class, () ==> {
            self::report(new \Exception('Test exception'));
            self::report(new \RuntimeException('Test exception'));
            self::report(new \InvalidArgumentException('Test exception'));
        });
    }

    public function testThrowOnReportWithFakedExceptionsFromFacade(): void {
        Exceptions::fake(vec[\InvalidArgumentException::class])
            ->throwOnReport();

        self::report(new \Exception('Test exception'));
        self::report(new \RuntimeException('Test exception'));
        Exceptions::assertReportedCount(0);

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==>
                self::report(new \InvalidArgumentException('Test exception')),
        );
    }

    public function testThrowOnReporEvenWhenAppReportablesReturnFalse(): void {
        $this->app()->errors->reportable<\Throwable>($_ ==> false);

        Exceptions::fake()->throwOnReport();

        self::assertThrows(
            \Exception::class,
            () ==> self::report(new \Exception('Test exception')),
            'Test exception',
        );
    }

    public function testAppReportablesAreNotCalledIfExceptionIsNotFaked(
    ): void {
        $this->app()->errors->reportable<\Throwable>((\Throwable $e) ==> {
            throw new \InvalidArgumentException($e->getMessage());
        });

        Exceptions::fake(vec[\RuntimeException::class, \Exception::class]);

        self::report(new \Exception('My exception message'));

        Exceptions::assertReported(\Exception::class);
    }

    public function testThrowOnReportLeaveAppReportablesUntouched(): void {
        $this->app()->errors->reportable<\Throwable>((\Throwable $e) ==> {
            throw new \InvalidArgumentException($e->getMessage());
        });

        Exceptions::fake(vec[\RuntimeException::class])->throwOnReport();

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> self::report(new \Exception('My exception message')),
            'My exception message',
        );
    }

    public function testThrowReportedExceptions(): void {
        Exceptions::fake();

        self::report(new \Exception('Test exception'));

        self::assertThrows(
            \Exception::class,
            () ==> Exceptions::throwFirstReported(),
            'Test exception',
        );
    }

    public function testThrowReportedExceptionsWithFakedExceptions(): void {
        Exceptions::fake(vec[\InvalidArgumentException::class]);

        self::report(new \RuntimeException('Test exception'));
        self::report(new \InvalidArgumentException('Test exception'));

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> Exceptions::throwFirstReported(),
            'Test exception',
        );
    }

    public function testThrowReportedExceptionsWhenThereIsNone(): void {
        Exceptions::fake();

        Exceptions::throwFirstReported();

        Exceptions::fake(vec[\InvalidArgumentException::class]);

        self::report(new \RuntimeException('Test exception'));

        Exceptions::throwFirstReported();

        self::assertTrue(true);
    }

    public async function testFakingExceptionsThatShouldNotBeReportedWithExceptionHandling(
    ): Awaitable<void> {
        Exceptions::fake();

        $this->route('/302', $_ ==> {
            throw ValidationException::withMessages(
                dict['name' => vec['The name field is required.']],
            );
        });

        (await $this->get('/302'))->assertStatus(302);

        $this->route('/404', $_ ==> {
            throw new ModelNotFoundException();
        });

        (await $this->get('/404'))->assertStatus(404);

        self::report(new ModelNotFoundException());

        Exceptions::assertNothingReported();
    }
}

<<__EntryPoint>>
async function laravel_integration_support_exceptions_facade_test(
): Awaitable<void> {
    await (new ExceptionsFacadeTest())->run();
}
