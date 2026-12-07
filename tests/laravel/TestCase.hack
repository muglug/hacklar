namespace Hacklar\Test\Laravel;

use namespace HH\Lib\{C, Math, Str};

/**
 * The subset of PHPUnit's assertions the ported laravel/framework tests
 * use; add more as ported tests need them. Like PHPUnit, run() finds the
 * tests by reflection: public instance methods whose names start with
 * "test" and that return void or Awaitable<void>. A <<DataProvider>>
 * attribute names an instance method whose rows the test runs
 * once each. Each test file's entry point
 * calls run(), which runs every test, reports each failure and then fails
 * the process.
 */
abstract class TestCase {
    private static ?TestCase $running = null;

    // Runs before each test, like PHPUnit's setUp.
    protected function setUp(): void {}

    // Runs after each test, even when it fails, like PHPUnit's tearDown.
    protected function tearDown(): void {}

    final public async function run(): Awaitable<void> {
        $failures = vec[];
        $count = 0;
        foreach ($this->discover() as list($name, $method, $arguments)) {
            $count++;
            try {
                $this->setUp();
                $result = $this->callByName($method, $arguments);
                if ($result is Awaitable<_>) await $result;
            } catch (\Throwable $error) {
                $failures[] =
                    $name.': '.\get_class($error).': '.$error->getMessage();
            } finally {
                $this->tearDown();
            }
        }
        $class = \get_class($this);
        invariant($count > 0, '%s has no test methods', $class);
        if (!C\is_empty($failures))
            throw new \RuntimeException(Str\format(
                "%s failed %d of %d:\n%s",
                $class,
                C\count($failures),
                $count,
                Str\join($failures, "\n"),
            ));
        echo $class.': '.(string)$count." tests passed\n";
    }

    // Each test run as (label, method, arguments); a data set's label is
    // "method with data set <key>", as PHPUnit names it.
    private function discover(): vec<(string, string, vec<dynamic>)> {
        $runs = vec[];
        $class = new \ReflectionClass(static::class);
        foreach ($class->getMethods() as $method) {
            $name = $method->getName();
            if (!Str\starts_with($name, 'test')) continue;
            $returns = $method->getReturnTypeText();
            // HHVM reports builtin types qualified, as HH\void.
            if ($returns !== 'HH\void' && $returns !== 'HH\Awaitable<HH\void>')
                continue;
            invariant(
                $method->isPublic() && !$method->isStatic(),
                'Test method %s must be public and non-static',
                $name,
            );
            $provider = $method->getAttributeClass(DataProvider::class);
            if ($provider is null) {
                $runs[] = tuple($name, $name, vec[]);
                continue;
            }
            // Unlike PHPUnit's, providers are instance methods: Hack bans
            // dynamic calls to static methods.
            $rows = $this->callByName($provider->method, vec[]);
            foreach ($rows as $key => $row) {
                $arguments = vec[];
                foreach ($row as $argument)
                    $arguments[] = $argument;
                $runs[] = tuple(
                    $name.' with data set '.(string)$key,
                    $name,
                    $arguments,
                );
            }
        }
        return $runs;
    }

    // Tests and providers are found by name, so they are called by name,
    // as HackTest does: the running test is fetched as a dynamic value
    // through running(), and the method is called on that.
    private function callByName(
        string $method,
        /* HAKANA_IGNORE[UnusedParameter] Spread into the dynamic call. */
        vec<dynamic> $arguments,
    ): dynamic {
        self::$running = $this;
        /* HH_IGNORE[12039] Fetched by name. */
        $test = \HH\dynamic_class_meth(static::class, 'running')();
        /* HH_IGNORE[12038] Called by name. */
        /* HAKANA_IGNORE[MixedAnyMethodCall] Called by name. */
        return $test->$method(...$arguments);
    }

    <<__DynamicallyCallable>>
    public static function running(): TestCase {
        return self::$running as nonnull;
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

    // PHP's loose != comparison.
    final protected static function assertNotEquals(
        mixed $expected,
        mixed $actual,
    ): void {
        if (\HH\Lib\Legacy_FIXME\eq($expected, $actual))
            self::fail(
                'Failed asserting that '.
                self::export($actual).
                ' is not equal to '.
                self::export($expected).
                '.',
            );
    }

    final protected static function assertNull(mixed $actual): void {
        self::assertSame(null, $actual);
    }

    final protected static function assertNotNull(mixed $actual): void {
        if ($actual is null)
            self::fail('Failed asserting that null is not null.');
    }

    final protected static function assertTrue(mixed $actual): void {
        self::assertSame(true, $actual);
    }

    final protected static function assertFalse(mixed $actual): void {
        self::assertSame(false, $actual);
    }

    final protected static function assertNotSame(
        mixed $expected,
        mixed $actual,
    ): void {
        if ($expected === $actual)
            self::fail(
                'Failed asserting that '.
                self::export($actual).
                ' is not identical to '.
                self::export($expected).
                '.',
            );
    }

    // PHP's empty(): null, false, 0, 0.0, '', '0', or an empty container
    // or Countable.
    final protected static function assertEmpty(mixed $actual): void {
        if (!self::isEmpty($actual))
            self::fail(
                'Failed asserting that '.self::export($actual).' is empty.',
            );
    }

    final protected static function assertNotEmpty(mixed $actual): void {
        if (self::isEmpty($actual))
            self::fail(
                'Failed asserting that '.self::export($actual).' is not empty.',
            );
    }

    private static function isEmpty(mixed $value): bool {
        if ($value is Container<_>) return C\is_empty($value);
        if ($value is \Countable) return $value->count() === 0;
        return $value is null ||
            $value === false ||
            $value === 0 ||
            $value === 0.0 ||
            $value === '' ||
            $value === '0';
    }

    final protected static function assertStringContainsString(
        string $needle,
        string $haystack,
    ): void {
        if (!Str\contains($haystack, $needle))
            self::fail(
                'Failed asserting that '.
                self::export($haystack).
                ' contains "'.
                $needle.
                '".',
            );
    }

    final protected static function assertStringNotContainsString(
        string $needle,
        string $haystack,
    ): void {
        if (Str\contains($haystack, $needle))
            self::fail(
                'Failed asserting that '.
                self::export($haystack).
                ' does not contain "'.
                $needle.
                '".',
            );
    }

    final protected static function assertEqualsWithDelta(
        num $expected,
        num $actual,
        num $delta,
    ): void {
        if (Math\abs($expected - $actual) > $delta)
            self::fail(
                'Failed asserting that '.
                (string)$actual.
                ' matches expected '.
                (string)$expected.
                ' within '.
                (string)$delta.
                '.',
            );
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

    // assertThrows for an async callback, awaited inside the check.
    final protected static async function assertThrowsAsync(
        classname<\Throwable> $class,
        (function(): Awaitable<mixed>) $callback,
        ?string $message = null,
    ): Awaitable<void> {
        try {
            await $callback();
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

    // PHPUnit's assertContains: an identical value among the haystack's.
    final protected static function assertContains(
        mixed $needle,
        Traversable<mixed> $haystack,
    ): void {
        foreach ($haystack as $value) {
            if ($value === $needle) return;
        }
        self::fail(
            'Failed asserting that '.
            self::export($haystack).
            ' contains '.
            self::export($needle).
            '.',
        );
    }

    // PHPUnit's assertNotContains: no identical value among the haystack's.
    final protected static function assertNotContains(
        mixed $needle,
        Traversable<mixed> $haystack,
    ): void {
        foreach ($haystack as $value) {
            if ($value === $needle)
                self::fail(
                    'Failed asserting that '.
                    self::export($haystack).
                    ' does not contain '.
                    self::export($needle).
                    '.',
                );
        }
    }

    // PHPUnit's assertArrayHasKey.
    final protected static function assertArrayHasKey(
        arraykey $key,
        KeyedContainer<arraykey, mixed> $array,
    ): void {
        if (C\contains_key($array, $key)) return;
        self::fail(
            'Failed asserting that an array has the key '.
            self::export($key).
            '.',
        );
    }

    // A Container's or Countable's count.
    final protected static function assertCount(
        int $expected,
        mixed $haystack,
    ): void {
        if ($haystack is Container<_>) {
            self::assertSame($expected, C\count($haystack));
            return;
        }
        if ($haystack is \Countable) {
            self::assertSame($expected, $haystack->count());
            return;
        }
        self::fail(self::export($haystack).' is not countable.');
    }

    final protected static function assertInstanceOf(
        classname<nonnull> $expected,
        mixed $actual,
    ): void {
        if (!\is_a($actual, $expected))
            self::fail(
                'Failed asserting that '.
                self::export($actual).
                ' is an instance of '.
                $expected.
                '.',
            );
    }

    final protected static function assertLessThan(
        num $expected,
        num $actual,
    ): void {
        if (!($actual < $expected))
            self::fail(
                'Failed asserting that '.
                (string)$actual.
                ' is less than '.
                (string)$expected.
                '.',
            );
    }

    final protected static function assertGreaterThan(
        num $expected,
        num $actual,
    ): void {
        if (!($actual > $expected))
            self::fail(
                'Failed asserting that '.
                (string)$actual.
                ' is greater than '.
                (string)$expected.
                '.',
            );
    }

    final protected static function assertFileExists(string $path): void {
        if (!\file_exists($path))
            self::fail('Failed asserting that file "'.$path.'" exists.');
    }

    final protected static function assertFileDoesNotExist(string $path): void {
        if (\file_exists($path))
            self::fail(
                'Failed asserting that file "'.$path.'" does not exist.',
            );
    }

    final protected static function assertDirectoryExists(string $path): void {
        if (!\is_dir($path))
            self::fail('Failed asserting that directory "'.$path.'" exists.');
    }

    final protected static function assertDirectoryDoesNotExist(
        string $path,
    ): void {
        if (\is_dir($path))
            self::fail(
                'Failed asserting that directory "'.$path.'" does not exist.',
            );
    }

    // PHPUnit's assertStringEqualsFile: the file's contents are $actual.
    final protected static function assertStringEqualsFile(
        string $expectedFile,
        string $actual,
    ): void {
        self::assertFileExists($expectedFile);
        self::assertSame(\file_get_contents($expectedFile), $actual);
    }

    final protected static function assertContainsOnlyInstancesOf(
        classname<nonnull> $class,
        Traversable<mixed> $haystack,
    ): void {
        foreach ($haystack as $value)
            self::assertInstanceOf($class, $value);
    }

    final protected static function fail(string $message): noreturn {
        throw new AssertionFailed($message);
    }

    private static function export(mixed $value): string {
        return Str\slice(\var_export($value, true) as string, 0, 400);
    }
}
