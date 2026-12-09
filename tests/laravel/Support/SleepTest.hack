namespace Hacklar\Test\Laravel\Support;

use type HackCompat\Testing\AssertionFailedError;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\Sleep;

/**
 * Port of laravel/framework tests/Support/SleepTest.php.
 *
 * Laravel sleeps (or records a faked sleep) when the Sleep is destructed
 * at the end of the statement; here each sleep is awaited through
 * goodnight() or then(). Durations are whole microseconds, so
 * $sleep->duration stands for $sleep->duration->totalMicroseconds and
 * assertSlept() callbacks take microseconds. A DateInterval counts whole
 * seconds. until() measures from microtime(), so its cases check the
 * duration to within a delta instead of freezing Carbon. assertSequence()
 * takes a vec of sleeps.
 * Left out: testItCanCreateMacrosViaMacroable and
 * testItCanReplacePreviouslyDefinedDurations (Macroable needs __call),
 * the Carbon cases (testItCanSleepTillGivenTimestampAsStringWithMilliseconds,
 * testItDoesNotSyncCarbon, testItCanSyncCarbon,
 * testFakeCanSetSyncWithCarbon, testFakeDoesNotNeedToSyncWithCarbon) and
 * testItSleepsForSecondsWithMilliseconds's rounding check, which is the
 * same as testItSleepsForSeconds here.
 */
final class SleepTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Sleep::fake(false);
    }

    public async function testItSleepsForSeconds(): Awaitable<void> {
        $start = (float)\microtime(true);
        await Sleep::for(1)->seconds()->goodnight();
        $end = (float)\microtime(true);

        self::assertEqualsWithDelta(1.0, $end - $start, 0.05);
    }

    public async function testCallbacksMayBeExecutedUsingThen(
    ): Awaitable<void> {
        self::assertEquals(
            123,
            await Sleep::for(1)->milliseconds()->then(async () ==> 123),
        );
    }

    public async function testSleepRespectsWhile(): Awaitable<void> {
        $calls = new \HH\Lib\Ref(0);
        $results = new \HH\Lib\Ref(vec[true, true, false]);

        $result = await Sleep::for(10)
            ->milliseconds()
            ->while(() ==> {
                $calls->value++;
                $next = $results->value[0];
                $results->value = \HH\Lib\Vec\drop($results->value, 1);
                return $next;
            })
            ->then(async () ==> 100);

        self::assertEquals(3, $calls->value);
        self::assertEquals(100, $result);
    }

    public async function testItCanFakeSleeping(): Awaitable<void> {
        Sleep::fake();

        $start = (float)\microtime(true);
        await Sleep::for(1.5)->seconds()->goodnight();
        $end = (float)\microtime(true);

        self::assertEqualsWithDelta(0.0, $end - $start, 0.03);
    }

    public function testItCanSpecifyMinutes(): void {
        Sleep::fake();

        $sleep = Sleep::for(1.5)->minutes();

        self::assertSame(90000000, $sleep->duration);
    }

    public function testItCanSpecifyMinute(): void {
        Sleep::fake();

        $sleep = Sleep::for(1)->minute();

        self::assertSame(60000000, $sleep->duration);
    }

    public function testItCanSpecifySeconds(): void {
        Sleep::fake();

        $sleep = Sleep::for(1.5)->seconds();

        self::assertSame(1500000, $sleep->duration);
    }

    public function testItCanSpecifySecond(): void {
        Sleep::fake();

        $sleep = Sleep::for(1)->second();

        self::assertSame(1000000, $sleep->duration);
    }

    public function testItCanSpecifyMilliseconds(): void {
        Sleep::fake();

        $sleep = Sleep::for(1.5)->milliseconds();

        self::assertSame(1500, $sleep->duration);
    }

    public function testItCanSpecifyMillisecond(): void {
        Sleep::fake();

        $sleep = Sleep::for(1)->millisecond();

        self::assertSame(1000, $sleep->duration);
    }

    public function testItCanSpecifyMicroseconds(): void {
        Sleep::fake();

        $sleep = Sleep::for(1.5)->microseconds();

        // rounded as microseconds is the smallest unit supported...
        self::assertSame(1, $sleep->duration);
    }

    public function testItCanSpecifyMicrosecond(): void {
        Sleep::fake();

        $sleep = Sleep::for(1)->microsecond();

        self::assertSame(1, $sleep->duration);
    }

    public function testItCanChainDurations(): void {
        Sleep::fake();

        $sleep = Sleep::for(1)->second()->and(500)->microseconds();

        self::assertSame(1000500, $sleep->duration);
    }

    public function testItCanUseDateInterval(): void {
        Sleep::fake();

        $sleep = Sleep::for(new \DateInterval('PT1M5S'));

        self::assertSame(65000000, $sleep->duration);
    }

    public async function testItThrowsForUnknownTimeUnit(): Awaitable<void> {
        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> Sleep::for(5)->goodnight(),
            'Unknown duration unit.',
        );
    }

    public async function testItCanAssertSequence(): Awaitable<void> {
        Sleep::fake();

        await Sleep::for(5)->seconds()->goodnight();
        await Sleep::for(1)->seconds()->and(5)->microsecond()->goodnight();

        Sleep::assertSequence(vec[
            Sleep::for(5)->seconds(),
            Sleep::for(1)->seconds()->and(5)->microsecond(),
        ]);
    }

    public async function testItFailsSequenceAssertion(): Awaitable<void> {
        Sleep::fake();

        await Sleep::for(5)->seconds()->goodnight();
        await Sleep::for(1)->seconds()->and(5)->microseconds()->goodnight();

        self::assertThrows(
            AssertionFailedError::class,
            () ==> Sleep::assertSequence(vec[
                Sleep::for(5)->seconds(),
                Sleep::for(9)->seconds()->and(8)->milliseconds(),
            ]),
            "Expected sleep duration of [9 seconds 8 milliseconds] but actually slept for [1 second 5 microseconds].\nFailed asserting that false is true.",
        );
    }

    public async function testItCanUseSleep(): Awaitable<void> {
        Sleep::fake();

        await Sleep::sleep(3)->goodnight();

        Sleep::assertSequence(vec[
            Sleep::for(3)->seconds(),
        ]);
    }

    public async function testItCanUseUSleep(): Awaitable<void> {
        Sleep::fake();

        await Sleep::usleep(3)->goodnight();

        Sleep::assertSequence(vec[
            Sleep::for(3)->microseconds(),
        ]);
    }

    public async function testItCanSleepTillGivenTime(): Awaitable<void> {
        Sleep::fake();

        await Sleep::until((new \DateTimeImmutable())->modify('+1 minute'))
            ->goodnight();

        Sleep::assertSlept(
            $duration ==> \HH\Lib\Math\abs($duration - 60000000) < 1100000,
        );
    }

    public async function testItCanSleepTillGivenTimestamp(): Awaitable<void> {
        Sleep::fake();

        await Sleep::until(\time() + 60)->goodnight();

        Sleep::assertSlept(
            $duration ==> \HH\Lib\Math\abs($duration - 60000000) < 1100000,
        );
    }

    public async function testItCanSleepTillGivenTimestampAsString(
    ): Awaitable<void> {
        Sleep::fake();

        await Sleep::until((string)(\time() + 60))->goodnight();

        Sleep::assertSlept(
            $duration ==> \HH\Lib\Math\abs($duration - 60000000) < 1100000,
        );
    }

    public async function testItSleepsForZeroTimeWithNegativeDateTime(
    ): Awaitable<void> {
        Sleep::fake();

        await Sleep::until((new \DateTimeImmutable())->modify('-100 minutes'))
            ->goodnight();

        Sleep::assertSequence(vec[
            Sleep::for(0)->seconds(),
        ]);
    }

    public async function testSleepingForZeroTime(): Awaitable<void> {
        Sleep::fake();

        await Sleep::for(0)->seconds()->goodnight();

        self::assertThrows(
            AssertionFailedError::class,
            () ==> Sleep::assertSequence(vec[
                Sleep::for(1)->seconds(),
            ]),
            "Expected sleep duration of [1 second] but actually slept for [0 microseconds].\nFailed asserting that false is true.",
        );
    }

    public async function testItFailsWhenSequenceContainsTooManySleeps(
    ): Awaitable<void> {
        Sleep::fake();

        await Sleep::for(1)->seconds()->goodnight();

        self::assertThrows(
            AssertionFailedError::class,
            () ==> Sleep::assertSequence(vec[
                Sleep::for(1)->seconds(),
                Sleep::for(1)->seconds(),
            ]),
            "Expected [2] sleeps but found [1].\nFailed asserting that 1 is identical to 2.",
        );
    }

    public async function testSilentlySetsDurationToZeroForNegativeValues(
    ): Awaitable<void> {
        Sleep::fake();

        await Sleep::for(-1)->seconds()->goodnight();

        Sleep::assertSequence(vec[
            Sleep::for(0)->seconds(),
        ]);
    }

    public async function testItDoesntCaptureAssertionInstances(
    ): Awaitable<void> {
        Sleep::fake();

        await Sleep::for(1)->second()->goodnight();

        Sleep::assertSequence(vec[
            Sleep::for(1)->second(),
        ]);

        self::assertThrows(
            AssertionFailedError::class,
            () ==> Sleep::assertSequence(vec[
                Sleep::for(1)->second(),
                Sleep::for(1)->second(),
            ]),
            "Expected [2] sleeps but found [1].\nFailed asserting that 1 is identical to 2.",
        );
    }

    public async function testAssertNeverSlept(): Awaitable<void> {
        Sleep::fake();

        Sleep::assertNeverSlept();

        await Sleep::for(1)->seconds()->goodnight();

        self::assertThrows(
            AssertionFailedError::class,
            () ==> Sleep::assertNeverSlept(),
            "Expected [0] sleeps but found [1].\nFailed asserting that 1 is identical to 0.",
        );
    }

    public async function testAssertNeverAgainstZeroSecondSleep(
    ): Awaitable<void> {
        Sleep::fake();

        Sleep::assertNeverSlept();

        await Sleep::for(0)->seconds()->goodnight();

        self::assertThrows(
            AssertionFailedError::class,
            () ==> Sleep::assertNeverSlept(),
            "Expected [0] sleeps but found [1].\nFailed asserting that 1 is identical to 0.",
        );
    }

    public async function testItCanAssertNoSleepingOccurred(): Awaitable<void> {
        Sleep::fake();

        Sleep::assertInsomniac();

        await Sleep::for(0)->second()->goodnight();

        // we still have not slept...
        Sleep::assertInsomniac();

        await Sleep::for(1)->second()->goodnight();

        self::assertThrows(
            AssertionFailedError::class,
            () ==> Sleep::assertInsomniac(),
            "Unexpected sleep duration of [1 second] found.\nFailed asserting that 1000000 is identical to 0.",
        );
    }

    public async function testItCanAssertSleepCount(): Awaitable<void> {
        Sleep::fake();

        Sleep::assertSleptTimes(0);

        await Sleep::for(1)->second()->goodnight();

        Sleep::assertSleptTimes(1);

        self::assertThrows(
            AssertionFailedError::class,
            () ==> Sleep::assertSleptTimes(0),
            "Expected [0] sleeps but found [1].\nFailed asserting that 1 is identical to 0.",
        );

        self::assertThrows(
            AssertionFailedError::class,
            () ==> Sleep::assertSleptTimes(2),
            "Expected [2] sleeps but found [1].\nFailed asserting that 1 is identical to 2.",
        );
    }

    public async function testAssertSlept(): Awaitable<void> {
        Sleep::fake();

        Sleep::assertSlept($_ ==> true, 0);

        self::assertThrows(
            AssertionFailedError::class,
            () ==> Sleep::assertSlept($_ ==> true),
            "The expected sleep was found [0] times instead of [1].\nFailed asserting that 0 is identical to 1.",
        );

        await Sleep::for(5)->seconds()->goodnight();

        Sleep::assertSlept($duration ==> $duration === 5000000);

        self::assertThrows(
            AssertionFailedError::class,
            () ==> Sleep::assertSlept($duration ==> $duration === 5000000, 2),
            "The expected sleep was found [1] times instead of [2].\nFailed asserting that 1 is identical to 2.",
        );

        self::assertThrows(
            AssertionFailedError::class,
            () ==> Sleep::assertSlept($duration ==> $duration === 6000000),
            "The expected sleep was found [0] times instead of [1].\nFailed asserting that 0 is identical to 1.",
        );
    }

    public async function testItCanSleepConditionallyWhen(): Awaitable<void> {
        Sleep::fake();

        // Control test
        Sleep::assertSlept($_ ==> true, 0);
        await Sleep::for(1)->second()->goodnight();
        Sleep::assertSlept($_ ==> true, 1);
        Sleep::fake();
        Sleep::assertSlept($_ ==> true, 0);

        // Reset
        Sleep::fake();

        // Will not sleep if `when()` yields `false`
        await Sleep::for(1)->second()->when(false)->goodnight();
        await Sleep::for(1)->second()->when($_ ==> false)->goodnight();

        // Will not sleep if `unless()` yields `true`
        await Sleep::for(1)->second()->unless(true)->goodnight();
        await Sleep::for(1)->second()->unless($_ ==> true)->goodnight();

        // Finish 'do not sleep' tests - assert no sleeping occurred
        Sleep::assertSlept($_ ==> true, 0);

        // Will sleep if `when()` yields `true`
        await Sleep::for(1)->second()->when(true)->goodnight();
        Sleep::assertSlept($_ ==> true, 1);
        await Sleep::for(1)->second()->when($_ ==> true)->goodnight();
        Sleep::assertSlept($_ ==> true, 2);

        // Will sleep if `unless()` yields `false`
        await Sleep::for(1)->second()->unless(false)->goodnight();
        Sleep::assertSlept($_ ==> true, 3);
        await Sleep::for(1)->second()->unless($_ ==> false)->goodnight();
        Sleep::assertSlept($_ ==> true, 4);
    }

    public async function testItCanRegisterCallbacksToRunInTests(
    ): Awaitable<void> {
        $countA = new \HH\Lib\Ref(0);
        $countB = new \HH\Lib\Ref(0);
        Sleep::fake();
        Sleep::whenFakingSleep(async $duration ==> {
            $countA->value += \HH\Lib\Math\int_div($duration, 1000);
        });
        Sleep::whenFakingSleep(async $duration ==> {
            $countB->value += \HH\Lib\Math\int_div($duration, 1000);
        });

        await Sleep::for(1)->millisecond()->goodnight();
        await Sleep::for(2)->millisecond()->goodnight();

        Sleep::assertSequence(vec[
            Sleep::for(1)->millisecond(),
            Sleep::for(2)->millisecond(),
        ]);

        self::assertSame(3, $countA->value);
        self::assertSame(3, $countB->value);
    }

    public async function testItDoesntRunCallbacksWhenNotFaking(
    ): Awaitable<void> {
        Sleep::whenFakingSleep(async $_ ==> {
            throw new \Exception('Should not run without faking.');
        });

        await Sleep::for(1)->millisecond()->goodnight();

        self::assertTrue(true);
    }
}

<<__EntryPoint>>
async function laravel_support_sleep_test(): Awaitable<void> {
    await (new SleepTest())->run();
}
