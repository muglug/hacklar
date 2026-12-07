namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\Benchmark;

/**
 * Port of laravel/framework tests/Support/SupportBenchmarkTest.php.
 * testMacroable is left out: Macroable is runtime magic and not ported.
 * assertIsNumeric and assertIsArray check the measure's float and dict,
 * and value's (result, milliseconds) tuple: its result and a duration
 * that is not negative.
 */
final class SupportBenchmarkTest extends TestCase {
    public function testMeasure(): void {
        self::assertTrue(Benchmark::measure(() ==> 1 + 1) is num);

        self::assertTrue(
            Benchmark::measure(
                dict[
                    'first' => () ==> 1 + 1,
                    'second' => () ==> 2 + 2,
                ],
                3,
            ) is dict<_, _>,
        );
    }

    public function testValue(): void {
        list($result, $duration) = Benchmark::value(() ==> 1 + 1);
        self::assertSame(2, $result);
        self::assertFalse($duration < 0.0);
    }
}

<<__EntryPoint>>
async function laravel_support_benchmark_test(): Awaitable<void> {
    await (new SupportBenchmarkTest())->run();
}
