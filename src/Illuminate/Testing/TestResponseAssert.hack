namespace Illuminate\Testing;

use namespace HH\Lib\{Str, Vec};
use type HackCompat\Testing\AssertionFailedError;
use type Illuminate\Http\RedirectResponse;
use type Illuminate\Support\{Arr, ViewErrorBag};

/**
 * Laravel's TestResponseAssert: runs an assertion and, when it fails,
 * appends the last request's exception or validation errors to the
 * failure message. Laravel forwards any assertion with __call; here each
 * assertion TestResponse uses is a method.
 */
final class TestResponseAssert {
    private function __construct(protected TestResponse $response) {}

    public static function withResponse(
        TestResponse $response,
    ): TestResponseAssert {
        return new TestResponseAssert($response);
    }

    private function check((function(): void) $assertion): void {
        try {
            $assertion();
        } catch (AssertionFailedError $e) {
            throw $this->injectResponseContext($e);
        }
    }

    public function assertTrue(mixed $condition, string $message = ''): void {
        $this->check(() ==> Assert::assertTrue($condition, $message));
    }

    public function assertFalse(mixed $condition, string $message = ''): void {
        $this->check(() ==> Assert::assertFalse($condition, $message));
    }

    public function assertSame(
        mixed $expected,
        mixed $actual,
        string $message = '',
    ): void {
        $this->check(() ==> Assert::assertSame($expected, $actual, $message));
    }

    public function assertEquals(
        mixed $expected,
        mixed $actual,
        string $message = '',
    ): void {
        $this->check(() ==> Assert::assertEquals($expected, $actual, $message));
    }

    public function assertNotEquals(
        mixed $expected,
        mixed $actual,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        $this->check(
            () ==> Assert::assertNotEquals($expected, $actual, $message),
        );
    }

    public function assertEqualsIgnoringCase(
        string $expected,
        string $actual,
        string $message = '',
    ): void {
        $this->check(
            () ==>
                Assert::assertEqualsIgnoringCase($expected, $actual, $message),
        );
    }

    public function assertNull(mixed $actual, string $message = ''): void {
        $this->check(() ==> Assert::assertNull($actual, $message));
    }

    public function assertNotNull(mixed $actual, string $message = ''): void {
        $this->check(() ==> Assert::assertNotNull($actual, $message));
    }

    public function assertNotEmpty(mixed $actual, string $message = ''): void {
        $this->check(() ==> Assert::assertNotEmpty($actual, $message));
    }

    public function assertStringContainsString(
        string $needle,
        string $haystack,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        $this->check(
            () ==> Assert::assertStringContainsString(
                $needle,
                $haystack,
                $message,
            ),
        );
    }

    public function assertStringNotContainsString(
        string $needle,
        string $haystack,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        $this->check(
            () ==> Assert::assertStringNotContainsString(
                $needle,
                $haystack,
                $message,
            ),
        );
    }

    public function assertThat(
        mixed $value,
        \HackCompat\Testing\Constraint $constraint,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        $this->check(() ==> Assert::assertThat($value, $constraint, $message));
    }

    public function assertArrayHasKey(
        arraykey $key,
        KeyedContainer<arraykey, mixed> $array,
        string $message = '',
    ): void {
        $this->check(() ==> Assert::assertArrayHasKey($key, $array, $message));
    }

    public function assertContains(
        mixed $needle,
        Traversable<mixed> $haystack,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        $this->check(
            () ==> Assert::assertContains($needle, $haystack, $message),
        );
    }

    public function assertNotContains(
        mixed $needle,
        Traversable<mixed> $haystack,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $message = '',
    ): void {
        $this->check(
            () ==> Assert::assertNotContains($needle, $haystack, $message),
        );
    }

    public function fail(string $message = ''): noreturn {
        throw $this->injectResponseContext(new AssertionFailedError($message));
    }

    protected function injectResponseContext(
        AssertionFailedError $exception,
    ): AssertionFailedError {
        $lastException = $this->response->exceptions->last();
        if ($lastException is nonnull)
            return
                $this->appendExceptionToException($lastException, $exception);
        $base = $this->response->baseResponse;
        if ($base is RedirectResponse) {
            $session = $base->getSession();
            if ($session is nonnull && $session->has('errors')) {
                $errors = $session->get('errors');
                if ($errors is ViewErrorBag)
                    return $this->appendErrorsToException(
                        $errors->getBag('default')->all(),
                        $exception,
                    );
            }
        }
        if ($this->response->header('Content-Type') === 'application/json') {
            $testJson = new AssertableJsonString($this->response->getContent());
            if ($testJson->offsetExists('errors'))
                return $this->appendErrorsToException(
                    $testJson->json(),
                    $exception,
                    true,
                );
        }
        return $exception;
    }

    protected function appendExceptionToException(
        \Throwable $exceptionToAppend,
        AssertionFailedError $exception,
    ): AssertionFailedError {
        $message =
            "The following exception occurred during the last request:\n\n".
            self::throwableToString($exceptionToAppend).
            "\n\n----------------------------------------------------------------------------------\n\n".
            $exceptionToAppend->getMessage();
        return $this->appendMessageToException($message, $exception);
    }

    // PHP's Throwable::__toString() format, which Laravel appends; HHVM's
    // own __toString() reads "exception 'Class' with message ...".
    private static function throwableToString(\Throwable $e): string {
        return \get_class($e).
            ': '.
            $e->getMessage().
            ' in '.
            $e->getFile().
            ':'.
            (string)$e->getLine().
            "\nStack trace:\n".
            $e->getTraceAsString();
    }

    protected function appendErrorsToException(
        mixed $errors,
        AssertionFailedError $exception,
        bool $json = false,
    ): AssertionFailedError {
        $text = $json
            ? \json_encode(
                $errors,
                \JSON_PRETTY_PRINT |
                    \JSON_UNESCAPED_SLASHES |
                    \JSON_UNESCAPED_UNICODE,
            ) as string
            : Str\join(
                Vec\map(
                    Arr::flatten($errors as Traversable<_>),
                    $error ==> (string)($error as ?arraykey),
                ),
                "\n",
            );
        // JSON error messages may already contain the errors.
        if (Str\contains($exception->getMessage(), $text)) return $exception;
        return $this->appendMessageToException(
            "The following errors occurred during the last request:\n\n".$text,
            $exception,
        );
    }

    protected function appendMessageToException(
        string $message,
        AssertionFailedError $exception,
    ): AssertionFailedError {
        $exception->appendMessage("\n\n".$message."\n");
        return $exception;
    }
}
