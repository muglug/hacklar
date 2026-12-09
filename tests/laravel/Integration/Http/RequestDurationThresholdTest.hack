namespace Hacklar\Test\Laravel\Integration\Http;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type HH\Lib\Ref;
use type Illuminate\Foundation\Http\Kernel;
use type Illuminate\Http\{Request, Response};

/**
 * Port of laravel/framework tests/Integration/Http/RequestDurationThresholdTest.php.
 *
 * The HTTP kernel times the request lifecycle with the application's
 * Hacklar\Clock, which the test freezes and advances where Laravel calls
 * Carbon::setTestNow(); the clock's zone stands in for app.timezone.
 * Thresholds are in milliseconds (CarbonInterval::second() is 1000).
 * Requests run concurrently in Hack, so requestStartedAt() takes the
 * request.
 *
 * Left out:
 * - testItCanExceedThresholdWhenSpecifyingDurationAsDateTime and
 *   testItCanStayUnderThresholdWhenSpecifyingDurationAsDateTime: the
 *   threshold is a number of milliseconds; Hack has no
 *   DateTimeInterface|CarbonInterval|int union to accept.
 */
final class RequestDurationThresholdTest extends ApplicationTestCase {
    public async function testItCanHandleExceedingRequestDuration(
    ): Awaitable<void> {
        self::assertTrue(await $this->calledAfter(1001));
    }

    public async function testItDoesntCallWhenExactlyThresholdDuration(
    ): Awaitable<void> {
        self::assertFalse(await $this->calledAfter(1000));
    }

    public async function testItProvidesRequestToHandler(): Awaitable<void> {
        list($kernel, $clock) = $this->kernel();
        $request = Request::create('http://localhost/test-route');
        $url = new Ref(null);
        $kernel->whenRequestLifecycleIsLongerThan(
            1000,
            ($_startedAt, $request, $_) ==> {
                $url->value = $request->url();
            },
        );

        await $kernel->handle($request);
        $clock->advanceMicroseconds(2000000);
        await $kernel->terminate($request, new Response());

        self::assertSame('http://localhost/test-route', $url->value);
    }

    public async function testUsesTheConfiguredDateTimezone(): Awaitable<void> {
        list($kernel, $clock) = $this->kernel('Australia/Melbourne');
        $startedAt = new Ref(null);
        $kernel->whenRequestLifecycleIsLongerThan(1000, ($started, $_, $_) ==> {
            $startedAt->value = $started;
        });
        $request = Request::create('http://localhost/test-route');

        await $kernel->handle($request);
        $clock->advanceMicroseconds(60000000);
        await $kernel->terminate($request, new Response());

        self::assertSame(
            'Australia/Melbourne',
            ($startedAt->value as nonnull)->format('e'),
        );
    }

    public async function testItCanExceedThresholdWhenSpecifyingDurationAsMilliseconds(
    ): Awaitable<void> {
        self::assertTrue(await $this->calledAfter(1001));
    }

    public async function testItCanStayUnderThresholdWhenSpecifyingDurationAsMilliseconds(
    ): Awaitable<void> {
        self::assertFalse(await $this->calledAfter(1000));
    }

    public async function testItClearsStartTimeAfterHandlingRequest(
    ): Awaitable<void> {
        list($kernel, $clock) = $this->kernel();
        $request = Request::create('http://localhost/test-route');
        self::assertNull($kernel->requestStartedAt($request));
        $now = $clock->preciseNow();

        await $kernel->handle($request);
        self::assertEquals(
            $now->format('U.u'),
            ($kernel->requestStartedAt($request) as nonnull)->format('U.u'),
        );

        await $kernel->terminate($request, new Response());
        self::assertNull($kernel->requestStartedAt($request));
    }

    public async function testItHandlesCallingTerminateWithoutHandle(
    ): Awaitable<void> {
        list($kernel, $_clock) = $this->kernel();
        await $kernel->terminate(
            Request::create('http://localhost/test-route'),
            new Response(),
        );

        // this is a placeholder just to show that the above did not throw
        // an exception.
        self::assertTrue(true);
    }

    private async function calledAfter(
        int $elapsedMilliseconds,
    ): Awaitable<bool> {
        list($kernel, $clock) = $this->kernel();
        $request = Request::create('http://localhost/test-route');
        $called = new Ref(false);
        $kernel->whenRequestLifecycleIsLongerThan(1000, ($_, $_, $_) ==> {
            $called->value = true;
        });

        await $kernel->handle($request);
        $clock->advanceMicroseconds($elapsedMilliseconds * 1000);
        await $kernel->terminate($request, new Response());

        return $called->value;
    }

    private function kernel(string $timezone = 'UTC'): (Kernel, Clock) {
        $app = $this->app();
        $clock = new Clock($timezone, 1704725100);
        $app->instance<Clock>($clock);
        $app->router()->get('test-route', async $_ ==> new Response('ok'));
        return tuple($app->make<Kernel>(), $clock);
    }
}

<<__EntryPoint>>
async function laravel_integration_http_request_duration_threshold_test(
): Awaitable<void> {
    await (new RequestDurationThresholdTest())->run();
}
