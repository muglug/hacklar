namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Validation\Rules;
use type Illuminate\Validation\{ValidationException, Validator};
use namespace HH\Lib\Dict;

/**
 * Port of laravel/framework tests/Validation/ValidationExceptionTest.php.
 *
 * There is no translator, so the validator is given the custom message
 * "validation.required", which is what Laravel's empty translator returns
 * for the required rule. Left out: the three translated-summary tests,
 * which need a translator, and testGetExceptionClassFromValidator, as
 * getException() returns an optional factory rather than a class name.
 */
final class ValidationExceptionTest extends TestCase {
    public function testExceptionSummarizesZeroErrors(): void {
        $exception = self::getException(vec[]);

        self::assertSame(
            'The given data was invalid.',
            $exception->getMessage(),
        );
    }

    public function testExceptionSummarizesOneError(): void {
        $exception = self::getException(vec['foo']);

        self::assertSame('validation.required', $exception->getMessage());
    }

    public function testExceptionSummarizesTwoErrors(): void {
        $exception = self::getException(vec['foo', 'bar']);

        self::assertSame(
            'validation.required (and 1 more error)',
            $exception->getMessage(),
        );
    }

    public function testExceptionSummarizesThreeOrMoreErrors(): void {
        $exception = self::getException(vec['foo', 'bar', 'baz']);

        self::assertSame(
            'validation.required (and 2 more errors)',
            $exception->getMessage(),
        );
    }

    public function testExceptionErrorZeroErrors(): void {
        $exception = self::getException(vec[]);

        self::assertSame(dict[], $exception->errors());
    }

    public function testExceptionErrorOneError(): void {
        $exception = self::getException(vec['foo']);

        self::assertSame(
            dict['foo' => vec['validation.required']],
            $exception->errors(),
        );
    }

    public function testExceptionStatusOneError(): void {
        $exception = self::getException(vec['foo']);
        $exception->status(500);

        self::assertEquals(500, $exception->status);
    }

    public function testExceptionErrorBagOneError(): void {
        $exception = self::getException(vec['foo']);
        $exception->errorBag('milwad');

        self::assertSame('milwad', $exception->errorBag);
    }

    public function testExceptionRedirectToOneError(): void {
        $exception = self::getException(vec['foo']);
        $exception->redirectTo('https://google.com');

        self::assertSame('https://google.com', $exception->redirectTo);
    }

    public function testExceptionGetResponseOneError(): void {
        $exception = self::getException(vec['foo']);

        self::assertNull($exception->getResponse());
    }

    // Each listed attribute is required and missing from the data.
    private static function getException(
        vec<string> $required,
    ): ValidationException {
        $validator = (new Validator(dict[]))
            ->setRules(Dict\from_keys($required, $_ ==> vec[Rules::required()]))
            ->setCustomMessages(dict['required' => 'validation.required']);

        return new ValidationException($validator);
    }
}

<<__EntryPoint>>
async function laravel_validation_exception_test(): Awaitable<void> {
    await (new ValidationExceptionTest())->run();
}
