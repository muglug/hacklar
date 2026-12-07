namespace Hacklar\Test\Laravel;

use namespace HH\Lib\{C, Str};

type TestCaseList = vec<(string, (function(): Awaitable<void>))>;

/**
 * The subset of PHPUnit's assertions the ported laravel/framework tests
 * use; add more as ported tests need them. Each ported class lists its
 * test methods in tests(), since Hack has no annotation-driven discovery
 * without reflection, and its entry point calls run(), which runs every
 * test, reports each failure and then fails the process.
 */
abstract class TestCase {
    abstract public function tests(): TestCaseList;

    // Runs after each test, even when it fails, like PHPUnit's tearDown.
    protected function tearDown(): void {}

    final public async function run(): Awaitable<void> {
        $failures = vec[];
        $tests = $this->tests();
        foreach ($tests as list($name, $test)) {
            try {
                await $test();
            } catch (\Throwable $error) {
                $failures[] =
                    $name.': '.\get_class($error).': '.$error->getMessage();
            } finally {
                $this->tearDown();
            }
        }
        $class = \get_class($this);
        if (!C\is_empty($failures))
            throw new \RuntimeException(Str\format(
                "%s failed %d of %d:\n%s",
                $class,
                C\count($failures),
                C\count($tests),
                Str\join($failures, "\n"),
            ));
        echo $class.': '.C\count($tests)." tests passed\n";
    }

    final protected static function assertSame(
        mixed $expected,
        mixed $actual,
    ): void {
        if ($expected !== $actual)
            self::fail(
                'Failed asserting that '.
                self::export($actual).
                ' is identical to '.
                self::export($expected).
                '.',
            );
    }

    // PHP's loose == comparison, which ignores dict key order.
    final protected static function assertEquals(
        mixed $expected,
        mixed $actual,
    ): void {
        if (!\HH\Lib\Legacy_FIXME\eq($expected, $actual))
            self::fail(
                'Failed asserting that '.
                self::export($actual).
                ' matches expected '.
                self::export($expected).
                '.',
            );
    }

    final protected static function assertNull(mixed $actual): void {
        self::assertSame(null, $actual);
    }

    final protected static function assertTrue(mixed $actual): void {
        self::assertSame(true, $actual);
    }

    final protected static function assertFalse(mixed $actual): void {
        self::assertSame(false, $actual);
    }

    // PHPUnit's expectException and expectExceptionMessage, scoped to the
    // callback rather than the rest of the test.
    final protected static function assertThrows(
        classname<\Throwable> $class,
        (function(): mixed) $callback,
        ?string $message = null,
    ): void {
        try {
            $callback();
        } catch (\Throwable $error) {
            if (!\is_a($error, $class))
                self::fail(
                    'Expected '.
                    $class.
                    ', got '.
                    \get_class($error).
                    ': '.
                    $error->getMessage(),
                );
            if ($message is nonnull)
                self::assertSame($message, $error->getMessage());
            return;
        }
        self::fail(
            'Failed asserting that exception of type '.$class.' is thrown.',
        );
    }

    final protected static function fail(string $message): noreturn {
        throw new AssertionFailed($message);
    }

    private static function export(mixed $value): string {
        return Str\slice(\var_export($value, true) as string, 0, 400);
    }
}
