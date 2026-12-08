namespace Illuminate\Support;

use namespace HH\Lib\{C, Dict, Str, Vec};

// One callback, or callbacks by name.
case type BenchmarkBenchmarkables = (function(): mixed)
    | dict<arraykey, (function(): mixed)>;

// The average milliseconds of one callback, or of each by name.
case type BenchmarkMeasurement = float | dict<arraykey, float>;

/**
 * Laravel's Illuminate\Support\Benchmark. Macroable is runtime magic and
 * is not ported; dd() writes with var_dump (Laravel's VarDumper).
 */
final abstract class Benchmark {
    // Measure a callable or array of callables over the given number of
    // iterations, returning the average milliseconds.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function measure(
        BenchmarkBenchmarkables $benchmarkables,
        int $iterations = 1,
    ): BenchmarkMeasurement {
        if ($benchmarkables is dict<_, _>) {
            return Dict\map(
                $benchmarkables,
                $callback ==> self::average($callback, $iterations),
            );
        }
        return self::average($benchmarkables, $iterations);
    }

    // Measure the callables, write each average as milliseconds with three
    // decimals, and exit.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Exits the process, so tests cannot call it. */
    public static function dd(
        BenchmarkBenchmarkables $benchmarkables,
        int $iterations = 1,
    ): noreturn {
        $format = (float $average) ==> Str\format_number($average, 3).'ms';
        $result = self::measure($benchmarkables, $iterations);
        \var_dump(
            $result is float ? $format($result) : Dict\map($result, $format),
        );
        exit(1);
    }

    // Measure a callable once and return the result and duration in
    // milliseconds.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function value<T>((function(): T) $callback): (T, float) {
        \gc_collect_cycles();

        $start = \clock_gettime_ns(\CLOCK_MONOTONIC);

        $result = $callback();

        return tuple(
            $result,
            (float)(\clock_gettime_ns(\CLOCK_MONOTONIC) - $start) / 1000000.0,
        );
    }

    // Laravel's Collection::range(1, $iterations), so as there an
    // iteration count below 1 counts down to it.
    private static function average(
        (function(): mixed) $callback,
        int $iterations,
    ): float {
        $runs = Vec\range(1, $iterations);
        $total = 0.0;
        foreach ($runs as $_) {
            \gc_collect_cycles();

            $start = \clock_gettime_ns(\CLOCK_MONOTONIC);

            $callback();

            $total += (float)(\clock_gettime_ns(\CLOCK_MONOTONIC) - $start) /
                1000000.0;
        }
        return $total / (float)C\count($runs);
    }
}
