namespace HackCompat\Testing;

use namespace HH\Lib\{C, Math, Str, Vec};

/**
 * PHPUnit's Assert: the static assertions Illuminate\Testing\Assert and the
 * test cases extend. PHPUnit is not available on HHVM, so this holds the
 * subset the ported framework and its tests use; add more as they need
 * them. A failure throws AssertionFailedError with PHPUnit's message,
 * after the caller's own message when one is given.
 */
abstract class Assert {
    final public static function assertThat(
        mixed $value,
        Constraint $constraint,
        string $message = '',
    ): void {
        $constraint->evaluate($value, $message);
    }

    final public static function assertSame(
        mixed $expected,
        mixed $actual,
        string $message = '',
    ): void {
        if ($expected !== $actual)
            self::failWith(
                $message,
                'Failed asserting that '.
                self::export($actual).
                ' is identical to '.
                self::export($expected).
                '.',
            );
    }

    final public static function assertNotSame(
        mixed $expected,
        mixed $actual,
        string $message = '',
    ): void {
        if ($expected === $actual)
            self::failWith(
                $message,
                'Failed asserting that '.
                self::export($actual).
                ' is not identical to '.
                self::export($expected).
                '.',
            );
    }

    // PHP's loose == comparison, which ignores dict key order.
    final public static function assertEquals(
        mixed $expected,
        mixed $actual,
        string $message = '',
    ): void {
        if (!\HH\Lib\Legacy_FIXME\eq($expected, $actual))
            self::failWith(
                $message,
                'Failed asserting that '.
                self::export($actual).
                ' matches expected '.
                self::export($expected).
                '.',
            );
    }

    // assertEquals for strings, ignoring case.
    final public static function assertEqualsIgnoringCase(
        string $expected,
        string $actual,
        string $message = '',
    ): void {
        if (Str\lowercase($expected) !== Str\lowercase($actual))
            self::failWith(
                $message,
                'Failed asserting that '.
                self::export($actual).
                ' is equal to '.
                self::export($expected).
                '.',
            );
    }

    // PHP's loose != comparison.
    final public static function assertNotEquals(
        mixed $expected,
        mixed $actual,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        if (\HH\Lib\Legacy_FIXME\eq($expected, $actual))
            self::failWith(
                $message,
                'Failed asserting that '.
                self::export($actual).
                ' is not equal to '.
                self::export($expected).
                '.',
            );
    }

    // assertEquals after sorting both values, recursively, as PHPUnit's
    // canonicalizing comparison does.
    final public static function assertEqualsCanonicalizing(
        mixed $expected,
        mixed $actual,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        self::assertEquals(
            self::canonicalize($expected),
            self::canonicalize($actual),
            $message,
        );
    }

    private static function canonicalize(mixed $value): mixed {
        if (!($value is Container<_>)) return $value;
        return Vec\sort_by(
            Vec\map($value, $v ==> self::canonicalize($v)),
            $v ==> \var_export($v, true) as string,
        );
    }

    final public static function assertNull(
        mixed $actual,
        string $message = '',
    ): void {
        if ($actual is nonnull)
            self::failWith(
                $message,
                'Failed asserting that '.self::export($actual).' is null.',
            );
    }

    final public static function assertNotNull(
        mixed $actual,
        string $message = '',
    ): void {
        if ($actual is null)
            self::failWith($message, 'Failed asserting that null is not null.');
    }

    final public static function assertTrue(
        mixed $actual,
        string $message = '',
    ): void {
        if ($actual !== true)
            self::failWith(
                $message,
                'Failed asserting that '.self::export($actual).' is true.',
            );
    }

    final public static function assertFalse(
        mixed $actual,
        string $message = '',
    ): void {
        if ($actual !== false)
            self::failWith(
                $message,
                'Failed asserting that '.self::export($actual).' is false.',
            );
    }

    // PHP's empty(): null, false, 0, 0.0, '', '0', or an empty container
    // or Countable.
    final public static function assertEmpty(
        mixed $actual,
        string $message = '',
    ): void {
        if (!self::isEmpty($actual))
            self::failWith(
                $message,
                'Failed asserting that '.self::export($actual).' is empty.',
            );
    }

    final public static function assertNotEmpty(
        mixed $actual,
        string $message = '',
    ): void {
        if (self::isEmpty($actual))
            self::failWith(
                $message,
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

    final public static function assertStringContainsString(
        string $needle,
        string $haystack,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        if (!Str\contains($haystack, $needle))
            self::failWith(
                $message,
                'Failed asserting that '.
                self::export($haystack).
                ' contains "'.
                $needle.
                '".',
            );
    }

    final public static function assertStringNotContainsString(
        string $needle,
        string $haystack,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        if (Str\contains($haystack, $needle))
            self::failWith(
                $message,
                'Failed asserting that '.
                self::export($haystack).
                ' does not contain "'.
                $needle.
                '".',
            );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    final public static function assertStringContainsStringIgnoringCase(
        string $needle,
        string $haystack,
        string $message = '',
    ): void {
        if (!Str\contains_ci($haystack, $needle))
            self::failWith(
                $message,
                'Failed asserting that '.
                self::export($haystack).
                ' contains "'.
                $needle.
                '".',
            );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    final public static function assertStringStartsWith(
        string $prefix,
        string $string,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        if (!Str\starts_with($string, $prefix))
            self::failWith(
                $message,
                'Failed asserting that '.
                self::export($string).
                ' starts with "'.
                $prefix.
                '".',
            );
    }

    final public static function assertStringEndsWith(
        string $suffix,
        string $string,
        /* HAKANA_IGNORE[UnusedOptionalParameter] PHPUnit API. */
        string $message = '',
    ): void {
        if (!Str\ends_with($string, $suffix))
            self::failWith(
                $message,
                'Failed asserting that '.
                self::export($string).
                ' ends with "'.
                $suffix.
                '".',
            );
    }

    // PHPUnit's assertMatchesRegularExpression, with a PCRE pattern string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    final public static function assertMatchesRegularExpression(
        string $pattern,
        string $string,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        if (\preg_match($pattern, $string) !== 1)
            self::failWith(
                $message,
                'Failed asserting that '.
                self::export($string).
                ' matches PCRE pattern "'.
                $pattern.
                '".',
            );
    }

    final public static function assertEqualsWithDelta(
        num $expected,
        num $actual,
        num $delta,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        if (Math\abs($expected - $actual) > $delta)
            self::failWith(
                $message,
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
    final public static function assertThrows(
        classname<\Throwable> $class,
        (function(): mixed) $callback,
        ?string $message = null,
    ): void {
        try {
            $callback();
        } catch (\Throwable $error) {
            self::assertThrown($class, $error, $message);
            return;
        }
        self::fail(
            'Failed asserting that exception of type '.$class.' is thrown.',
        );
    }

    // assertThrows for an async callback, awaited inside the check.
    final public static async function assertThrowsAsync(
        classname<\Throwable> $class,
        (function(): Awaitable<mixed>) $callback,
        ?string $message = null,
    ): Awaitable<void> {
        try {
            await $callback();
        } catch (\Throwable $error) {
            self::assertThrown($class, $error, $message);
            return;
        }
        self::fail(
            'Failed asserting that exception of type '.$class.' is thrown.',
        );
    }

    private static function assertThrown(
        classname<\Throwable> $class,
        \Throwable $error,
        ?string $message,
    ): void {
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
    }

    // PHPUnit's assertContains: an identical value among the haystack's.
    final public static function assertContains(
        mixed $needle,
        Traversable<mixed> $haystack,
        string $message = '',
    ): void {
        foreach ($haystack as $value) {
            if ($value === $needle) return;
        }
        self::failWith(
            $message,
            'Failed asserting that '.
            self::export($haystack).
            ' contains '.
            self::export($needle).
            '.',
        );
    }

    // PHPUnit's assertNotContains: no identical value among the haystack's.
    final public static function assertNotContains(
        mixed $needle,
        Traversable<mixed> $haystack,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        foreach ($haystack as $value) {
            if ($value === $needle)
                self::failWith(
                    $message,
                    'Failed asserting that '.
                    self::export($haystack).
                    ' does not contain '.
                    self::export($needle).
                    '.',
                );
        }
    }

    final public static function assertArrayHasKey(
        arraykey $key,
        KeyedContainer<arraykey, mixed> $array,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        if (C\contains_key($array, $key)) return;
        self::failWith(
            $message,
            'Failed asserting that an array has the key '.
            self::export($key).
            '.',
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    final public static function assertArrayNotHasKey(
        arraykey $key,
        KeyedContainer<arraykey, mixed> $array,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        if (!C\contains_key($array, $key)) return;
        self::failWith(
            $message,
            'Failed asserting that an array does not have the key '.
            self::export($key).
            '.',
        );
    }

    // A Container's or Countable's count.
    final public static function assertCount(
        int $expected,
        mixed $haystack,
        string $message = '',
    ): void {
        if ($haystack is Container<_>) {
            $actual = C\count($haystack);
        } else if ($haystack is \Countable) {
            $actual = $haystack->count();
        } else {
            self::failWith(
                $message,
                self::export($haystack).' is not countable.',
            );
        }
        if ($actual !== $expected)
            self::failWith(
                $message,
                'Failed asserting that actual size '.
                (string)$actual.
                ' matches expected size '.
                (string)$expected.
                '.',
            );
    }

    final public static function assertInstanceOf(
        classname<nonnull> $expected,
        mixed $actual,
        string $message = '',
    ): void {
        if (!\is_a($actual, $expected))
            self::failWith(
                $message,
                'Failed asserting that '.
                self::export($actual).
                ' is an instance of '.
                $expected.
                '.',
            );
    }

    final public static function assertIsArray(
        mixed $actual,
        string $message = '',
    ): void {
        if (!($actual is AnyArray<_, _>))
            self::failWith(
                $message,
                'Failed asserting that '.
                self::export($actual).
                ' is of type array.',
            );
    }

    final public static function assertLessThan(
        num $expected,
        num $actual,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        if (!($actual < $expected))
            self::failWith(
                $message,
                'Failed asserting that '.
                (string)$actual.
                ' is less than '.
                (string)$expected.
                '.',
            );
    }

    final public static function assertGreaterThan(
        num $expected,
        num $actual,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        if (!($actual > $expected))
            self::failWith(
                $message,
                'Failed asserting that '.
                (string)$actual.
                ' is greater than '.
                (string)$expected.
                '.',
            );
    }

    final public static function assertGreaterThanOrEqual(
        num $expected,
        num $actual,
        string $message = '',
    ): void {
        if (!($actual >= $expected))
            self::failWith(
                $message,
                'Failed asserting that '.
                (string)$actual.
                ' is equal to '.
                (string)$expected.
                ' or is greater than '.
                (string)$expected.
                '.',
            );
    }

    final public static function assertFileExists(
        string $path,
        string $message = '',
    ): void {
        if (!\file_exists($path))
            self::failWith(
                $message,
                'Failed asserting that file "'.$path.'" exists.',
            );
    }

    final public static function assertFileDoesNotExist(
        string $path,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        if (\file_exists($path))
            self::failWith(
                $message,
                'Failed asserting that file "'.$path.'" does not exist.',
            );
    }

    final public static function assertDirectoryExists(
        string $path,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        if (!\is_dir($path))
            self::failWith(
                $message,
                'Failed asserting that directory "'.$path.'" exists.',
            );
    }

    final public static function assertDirectoryDoesNotExist(
        string $path,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        if (\is_dir($path))
            self::failWith(
                $message,
                'Failed asserting that directory "'.$path.'" does not exist.',
            );
    }

    // PHPUnit's assertStringEqualsFile: the file's contents are $actual.
    final public static function assertStringEqualsFile(
        string $expectedFile,
        string $actual,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        self::assertFileExists($expectedFile, $message);
        self::assertSame(\file_get_contents($expectedFile), $actual, $message);
    }

    final public static function assertContainsOnlyInstancesOf(
        classname<nonnull> $class,
        Traversable<mixed> $haystack,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        foreach ($haystack as $value)
            self::assertInstanceOf($class, $value, $message);
    }

    final public static function assertNotTrue(
        mixed $actual,
        string $message = '',
    ): void {
        if ($actual === true)
            self::failWith($message, 'Failed asserting that true is not true.');
    }

    final public static function assertLessThanOrEqual(
        num $expected,
        num $actual,
        string $message = '',
    ): void {
        if (!($actual <= $expected))
            self::failWith(
                $message,
                'Failed asserting that '.
                (string)$actual.
                ' is equal to '.
                (string)$expected.
                ' or is less than '.
                (string)$expected.
                '.',
            );
    }

    final public static function fail(string $message = ''): noreturn {
        throw new AssertionFailedError($message);
    }

    // PHPUnit's message layout: the caller's message, then the failure.
    private static function failWith(
        string $message,
        string $failure,
    ): noreturn {
        self::fail($message === '' ? $failure : $message."\n".$failure);
    }

    // A short readable form of a value for failure messages.
    final public static function export(mixed $value): string {
        return Str\slice(\var_export($value, true) as string, 0, 400);
    }
}
