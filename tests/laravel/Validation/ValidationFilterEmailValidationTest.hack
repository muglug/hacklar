namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Validation\Concerns\FilterEmailValidation;
use type Illuminate\Validation\FakeDnsGetRecordWrapper;

/**
 * Tests for FilterEmailValidation and FakeDnsGetRecordWrapper, which
 * upstream exercises only through the email rule (see
 * ValidationEmailRuleTest): the filter and unicode filter checks, and the
 * fake DNS records.
 */
final class ValidationFilterEmailValidationTest extends TestCase {
    public function testFilterValidation(): void {
        $filter = new FilterEmailValidation();
        self::assertTrue($filter->isValid('taylor@laravel.com'));
        self::assertFalse($filter->isValid('taylor@laravel'));
        self::assertFalse($filter->isValid('tåylor@laravel.com'));
        self::assertNull($filter->getError());
        self::assertSame(vec[], $filter->getWarnings());
    }

    public function testUnicodeFilterValidation(): void {
        $filter = FilterEmailValidation::unicode();
        self::assertTrue($filter->isValid('tåylor@laravel.com'));
        self::assertTrue($filter->isValid('taylor@laravel.com'));
        self::assertFalse($filter->isValid('tåylor@'));
        self::assertFalse($filter->isValid("t\xffylor@laravel.com"));
    }

    public function testFakeDnsRecords(): void {
        $wrapper = new FakeDnsGetRecordWrapper();
        $records = $wrapper->getRecords('laravel.com.', \DNS_A);
        self::assertCount(1, $records);
        self::assertSame('A', $records[0]['type'] ?? null);
        self::assertSame('laravel.com', $records[0]['host'] ?? null);
        self::assertSame(vec[], $wrapper->getRecords('127.0.0.1', \DNS_A));
        self::assertSame(vec[], $wrapper->getRecords('-bad-.com', \DNS_A));
    }
}

<<__EntryPoint>>
async function laravel_validation_filter_email_validation_test(
): Awaitable<void> {
    await (new ValidationFilterEmailValidationTest())->run();
}
