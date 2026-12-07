namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\Number;
use namespace HH\Lib\Math;

/**
 * Port of laravel/framework tests/Support/SupportNumberTest.php. Every
 * test is ported; HHVM has the intl extension, so the
 * RequiresPhpExtension('intl') tests run.
 *
 * Within ported tests: named arguments are positional, with the skipped
 * parameters at their defaults; integer literals past PHP_INT_MAX, which
 * PHP reads as floats and Hack rejects, are written as float literals
 * (1e21); INF, NAN and PHP_INT_MAX are \INF, Math\NAN and
 * Math\INT64_MAX; nested arrays are vecs; expectException is
 * assertThrows; assertNan checks Math\is_nan; and testSummarize's
 * withLocale callbacks return the abbreviation, which is asserted
 * outside.
 */
final class SupportNumberTest extends TestCase {

    public function testDefaultLocale(): void {
        self::assertSame('en', Number::defaultLocale());
    }

    public function testDefaultCurrency(): void {
        self::assertSame('USD', Number::defaultCurrency());
    }

    public function testFormat(): void {
        self::assertSame('0', Number::format(0));
        self::assertSame('0', Number::format(0.0));
        self::assertSame('0', Number::format(0.00));
        self::assertSame('1', Number::format(1));
        self::assertSame('10', Number::format(10));
        self::assertSame('25', Number::format(25));
        self::assertSame('100', Number::format(100));
        self::assertSame('100,000', Number::format(100000));
        self::assertSame('100,000.00', Number::format(100000, 2));
        self::assertSame('100,000.12', Number::format(100000.123, 2));
        self::assertSame('100,000.123', Number::format(100000.1234, null, 3));
        self::assertSame('100,000.124', Number::format(100000.1236, null, 3));
        self::assertSame('123,456,789', Number::format(123456789));

        self::assertSame('-1', Number::format(-1));
        self::assertSame('-10', Number::format(-10));
        self::assertSame('-25', Number::format(-25));

        self::assertSame('0.2', Number::format(0.2));
        self::assertSame('0.20', Number::format(0.2, 2));
        self::assertSame('0.123', Number::format(0.1234, null, 3));
        self::assertSame('1.23', Number::format(1.23));
        self::assertSame('-1.23', Number::format(-1.23));
        self::assertSame('123.456', Number::format(123.456));

        self::assertSame('∞', Number::format(\INF));
        self::assertSame('NaN', Number::format(Math\NAN));

        self::assertSame('0', Number::format(-0.0));
        self::assertSame('0', Number::format(-0.4, 0));
        self::assertSame('0.0', Number::format(-0.04, 1));
        self::assertSame('-0.1', Number::format(-0.06, 1));
    }

    public function testFormatWithDifferentLocale(): void {
        self::assertSame(
            '123,456,789',
            Number::format(123456789, null, null, 'en'),
        );
        self::assertSame(
            '123.456.789',
            Number::format(123456789, null, null, 'de'),
        );
        self::assertSame(
            '123 456 789',
            Number::format(123456789, null, null, 'fr'),
        );
        self::assertSame(
            '123 456 789',
            Number::format(123456789, null, null, 'ru'),
        );
        self::assertSame(
            '123 456 789',
            Number::format(123456789, null, null, 'sv'),
        );
    }

    public function testFormatWithAppLocale(): void {
        self::assertSame('123,456,789', Number::format(123456789));

        Number::useLocale('de');

        self::assertSame('123.456.789', Number::format(123456789));

        Number::useLocale('en');
    }

    public function testSpellout(): void {
        self::assertSame('ten', Number::spell(10));
        self::assertSame('one point two', Number::spell(1.2));
    }

    public function testSpelloutWithLocale(): void {
        self::assertSame('trois', Number::spell(3, 'fr'));
    }

    public function testSpelloutWithThreshold(): void {
        self::assertSame('9', Number::spell(9, null, 10));
        self::assertSame('10', Number::spell(10, null, 10));
        self::assertSame('eleven', Number::spell(11, null, 10));

        self::assertSame('nine', Number::spell(9, null, null, 10));
        self::assertSame('10', Number::spell(10, null, null, 10));
        self::assertSame('11', Number::spell(11, null, null, 10));

        self::assertSame(
            'ten thousand',
            Number::spell(10000, null, null, 50000),
        );
        self::assertSame('100,000', Number::spell(100000, null, null, 50000));
    }

    public function testOrdinal(): void {
        self::assertSame('1st', Number::ordinal(1));
        self::assertSame('2nd', Number::ordinal(2));
        self::assertSame('3rd', Number::ordinal(3));
    }

    public function testSpellOrdinal(): void {
        self::assertSame('first', Number::spellOrdinal(1));
        self::assertSame('second', Number::spellOrdinal(2));
        self::assertSame('third', Number::spellOrdinal(3));
    }

    public function testToPercent(): void {
        self::assertSame('0%', Number::percentage(0, 0));
        self::assertSame('0%', Number::percentage(0));
        self::assertSame('1%', Number::percentage(1));
        self::assertSame('10.00%', Number::percentage(10, 2));
        self::assertSame('100%', Number::percentage(100));
        self::assertSame('100.00%', Number::percentage(100, 2));
        self::assertSame('100.123%', Number::percentage(100.1234, 0, 3));

        self::assertSame('300%', Number::percentage(300));
        self::assertSame('1,000%', Number::percentage(1000));

        self::assertSame('2%', Number::percentage(1.75));
        self::assertSame('1.75%', Number::percentage(1.75, 2));
        self::assertSame('1.750%', Number::percentage(1.75, 3));
        self::assertSame('0%', Number::percentage(0.12345));
        self::assertSame('0.00%', Number::percentage(0, 2));
        self::assertSame('0.12%', Number::percentage(0.12345, 2));
        self::assertSame('0.1235%', Number::percentage(0.12345, 4));

        self::assertSame('0%', Number::percentage(-0.4));
        self::assertSame('0.0%', Number::percentage(-0.04, 1));
        self::assertSame('-0.4%', Number::percentage(-0.4, 1));
        self::assertSame('-5%', Number::percentage(-5));
    }

    public function testToCurrency(): void {
        self::assertSame('$0.00', Number::currency(0));
        self::assertSame('$1.00', Number::currency(1));
        self::assertSame('$10.00', Number::currency(10));

        self::assertSame('€0.00', Number::currency(0, 'EUR'));
        self::assertSame('€1.00', Number::currency(1, 'EUR'));
        self::assertSame('€10.00', Number::currency(10, 'EUR'));

        self::assertSame('-$5.00', Number::currency(-5));
        self::assertSame('$5.00', Number::currency(5.00));
        self::assertSame('$5.32', Number::currency(5.325));

        self::assertSame('$0', Number::currency(0, '', null, 0));
        self::assertSame('$5', Number::currency(5.00, '', null, 0));
        self::assertSame('$10', Number::currency(10.252, '', null, 0));

        self::assertSame('$0.00', Number::currency(-0.001));
        self::assertSame(
            '$0.00',
            Number::currency(0.1 + 0.2 - 0.3 - 0.0000000001),
        );
        self::assertSame('$0', Number::currency(-0.4, '', null, 0));
        self::assertSame('-$0.01', Number::currency(-0.006));
    }

    public function testToCurrencyWithDifferentLocale(): void {
        self::assertSame('1,00 €', Number::currency(1, 'EUR', 'de'));
        self::assertSame('1,00 $', Number::currency(1, 'USD', 'de'));
        self::assertSame('1,00 £', Number::currency(1, 'GBP', 'de'));

        self::assertSame(
            '123.456.789,12 $',
            Number::currency(123456789.12345, 'USD', 'de'),
        );
        self::assertSame(
            '123.456.789,12 €',
            Number::currency(123456789.12345, 'EUR', 'de'),
        );
        self::assertSame(
            '1 234,56 $US',
            Number::currency(1234.56, 'USD', 'fr'),
        );
    }

    public function testBytesToHuman(): void {
        self::assertSame('0 B', Number::fileSize(0));
        self::assertSame('0.00 B', Number::fileSize(0, 2));
        self::assertSame('1 B', Number::fileSize(1));
        self::assertSame('1 KB', Number::fileSize(1024));
        self::assertSame('2 KB', Number::fileSize(2048));
        self::assertSame('2.00 KB', Number::fileSize(2048, 2));
        self::assertSame('1.23 KB', Number::fileSize(1264, 2));
        self::assertSame('1.234 KB', Number::fileSize(1264.12345, 0, 3));
        self::assertSame('1.234 KB', Number::fileSize(1264, 3));
        self::assertSame('5 GB', Number::fileSize(1024 * 1024 * 1024 * 5));
        self::assertSame('10 TB', Number::fileSize((1024 ** 4) * 10));
        self::assertSame('10 PB', Number::fileSize((1024 ** 5) * 10));
        self::assertSame('1 ZB', Number::fileSize(1024 ** 7));
        self::assertSame('1 YB', Number::fileSize(1024 ** 8));
        self::assertSame('1,024 YB', Number::fileSize(1024 ** 9));

        self::assertSame('-1 B', Number::fileSize(-1));
        self::assertSame('-2 KB', Number::fileSize(-2048));
        self::assertSame('-2.00 KB', Number::fileSize(-2048, 2));
        self::assertSame('-1.23 KB', Number::fileSize(-1264, 2));
        self::assertSame('-5 GB', Number::fileSize(-1024 * 1024 * 1024 * 5));

        self::assertSame('∞ B', Number::fileSize(\INF));
        self::assertSame('-∞ B', Number::fileSize(-\INF));
        self::assertSame('NaN B', Number::fileSize(Math\NAN));
    }

    public function testClamp(): void {
        self::assertSame(2, Number::clamp(1, 2, 3));
        self::assertSame(3, Number::clamp(5, 2, 3));
        self::assertSame(5, Number::clamp(5, 1, 10));
        self::assertSame(4.5, Number::clamp(4.5, 1, 10));
        self::assertSame(1, Number::clamp(-10, 1, 5));
    }

    public function testToHuman(): void {
        self::assertSame('1', Number::forHumans(1));
        self::assertSame('1.00', Number::forHumans(1, 2));
        self::assertSame('10', Number::forHumans(10));
        self::assertSame('100', Number::forHumans(100));
        self::assertSame('1 thousand', Number::forHumans(1000));
        self::assertSame('1.00 thousand', Number::forHumans(1000, 2));
        self::assertSame('1 thousand', Number::forHumans(1000, 0, 2));
        self::assertSame('1 thousand', Number::forHumans(1230));
        self::assertSame('1.2 thousand', Number::forHumans(1230, 0, 1));
        self::assertSame('1 million', Number::forHumans(1000000));
        self::assertSame('1 billion', Number::forHumans(1000000000));
        self::assertSame('1 trillion', Number::forHumans(1000000000000));
        self::assertSame('1 quadrillion', Number::forHumans(1000000000000000));
        self::assertSame(
            '1 thousand quadrillion',
            Number::forHumans(1000000000000000000),
        );

        self::assertSame('123', Number::forHumans(123));
        self::assertSame('1 thousand', Number::forHumans(1234));
        self::assertSame('1.23 thousand', Number::forHumans(1234, 2));
        self::assertSame('12 thousand', Number::forHumans(12345));
        self::assertSame('1 million', Number::forHumans(1234567));
        self::assertSame('1 billion', Number::forHumans(1234567890));
        self::assertSame('1 trillion', Number::forHumans(1234567890123));
        self::assertSame('1.23 trillion', Number::forHumans(1234567890123, 2));
        self::assertSame('1 quadrillion', Number::forHumans(1234567890123456));
        self::assertSame(
            '1.23 thousand quadrillion',
            Number::forHumans(1234567890123456789, 2),
        );
        self::assertSame('490 thousand', Number::forHumans(489939));
        self::assertSame('489.9390 thousand', Number::forHumans(489939, 4));
        self::assertSame('500.00000 million', Number::forHumans(500000000, 5));

        self::assertSame('1 million quadrillion', Number::forHumans(1e21));
        self::assertSame('1 billion quadrillion', Number::forHumans(1e24));
        self::assertSame('1 trillion quadrillion', Number::forHumans(1e27));
        self::assertSame('1 quadrillion quadrillion', Number::forHumans(1e30));
        self::assertSame(
            '1 thousand quadrillion quadrillion',
            Number::forHumans(1e33),
        );

        self::assertSame('0', Number::forHumans(0));
        self::assertSame('0', Number::forHumans(0.0));
        self::assertSame('0.00', Number::forHumans(0, 2));
        self::assertSame('0.00', Number::forHumans(0.0, 2));
        self::assertSame('-1', Number::forHumans(-1));
        self::assertSame('-1.00', Number::forHumans(-1, 2));
        self::assertSame('-10', Number::forHumans(-10));
        self::assertSame('-100', Number::forHumans(-100));
        self::assertSame('-1 thousand', Number::forHumans(-1000));
        self::assertSame('-1.23 thousand', Number::forHumans(-1234, 2));
        self::assertSame('-1.2 thousand', Number::forHumans(-1234, 0, 1));
        self::assertSame('-1 million', Number::forHumans(-1000000));
        self::assertSame('-1 billion', Number::forHumans(-1000000000));
        self::assertSame('-1 trillion', Number::forHumans(-1000000000000));
        self::assertSame(
            '-1.1 trillion',
            Number::forHumans(-1100000000000, 0, 1),
        );
        self::assertSame(
            '-1 quadrillion',
            Number::forHumans(-1000000000000000),
        );
        self::assertSame(
            '-1 thousand quadrillion',
            Number::forHumans(-1000000000000000000),
        );

        // A negative magnitude that rounds down to zero must not keep the sign.
        self::assertSame('0', Number::forHumans(-0.4));
        self::assertSame('0', Number::forHumans(-0.05));
        self::assertSame('0', Number::forHumans(-0.4999));
        self::assertSame('-0.40', Number::forHumans(-0.4, 2));

        // Values below 0.001 must not be scaled up by a negative exponent.
        self::assertSame('0', Number::forHumans(0.005));
        self::assertSame('0', Number::forHumans(0.001));
        self::assertSame('0', Number::forHumans(0.009));
        self::assertSame('0', Number::forHumans(-0.005));
        self::assertSame('0.005', Number::forHumans(0.005, 3));
        self::assertSame('-0.005', Number::forHumans(-0.005, 3));

        self::assertSame('999 thousand', Number::forHumans(999499));
        self::assertSame('1 million', Number::forHumans(999500));
        self::assertSame('1 million', Number::forHumans(999999));

        self::assertSame('∞', Number::forHumans(\INF));
        self::assertSame('-∞', Number::forHumans(-\INF));
        self::assertSame('NaN', Number::forHumans(Math\NAN));
    }

    public function testSummarize(): void {
        self::assertSame('1', Number::abbreviate(1));
        self::assertSame('1.00', Number::abbreviate(1, 2));
        self::assertSame('10', Number::abbreviate(10));
        self::assertSame('100', Number::abbreviate(100));
        self::assertSame('1K', Number::abbreviate(1000));
        self::assertSame('1.00K', Number::abbreviate(1000, 2));
        self::assertSame('1K', Number::abbreviate(1000, 0, 2));
        self::assertSame('1K', Number::abbreviate(1230));
        self::assertSame('1.2K', Number::abbreviate(1230, 0, 1));
        self::assertSame('1M', Number::abbreviate(1000000));
        self::assertSame('1B', Number::abbreviate(1000000000));
        self::assertSame('1T', Number::abbreviate(1000000000000));
        self::assertSame('1Q', Number::abbreviate(1000000000000000));
        self::assertSame('1KQ', Number::abbreviate(1000000000000000000));

        self::assertSame('123', Number::abbreviate(123));
        self::assertSame('1K', Number::abbreviate(1234));
        self::assertSame('1.23K', Number::abbreviate(1234, 2));
        self::assertSame('12K', Number::abbreviate(12345));
        self::assertSame('1M', Number::abbreviate(1234567));
        self::assertSame('1B', Number::abbreviate(1234567890));
        self::assertSame('1T', Number::abbreviate(1234567890123));
        self::assertSame('1.23T', Number::abbreviate(1234567890123, 2));
        self::assertSame('1Q', Number::abbreviate(1234567890123456));
        self::assertSame('1.23KQ', Number::abbreviate(1234567890123456789, 2));
        self::assertSame('490K', Number::abbreviate(489939));
        self::assertSame('489.9390K', Number::abbreviate(489939, 4));
        self::assertSame('500.00000M', Number::abbreviate(500000000, 5));

        self::assertSame('1MQ', Number::abbreviate(1e21));
        self::assertSame('1BQ', Number::abbreviate(1e24));
        self::assertSame('1TQ', Number::abbreviate(1e27));
        self::assertSame('1QQ', Number::abbreviate(1e30));
        self::assertSame('1KQQ', Number::abbreviate(1e33));

        self::assertSame('0', Number::abbreviate(0));
        self::assertSame('0', Number::abbreviate(0.0));
        self::assertSame('0.00', Number::abbreviate(0, 2));
        self::assertSame('0.00', Number::abbreviate(0.0, 2));
        self::assertSame('-1', Number::abbreviate(-1));
        self::assertSame('-1.00', Number::abbreviate(-1, 2));
        self::assertSame('-10', Number::abbreviate(-10));
        self::assertSame('-100', Number::abbreviate(-100));
        self::assertSame('-1K', Number::abbreviate(-1000));
        self::assertSame('-1.23K', Number::abbreviate(-1234, 2));
        self::assertSame('-1.2K', Number::abbreviate(-1234, 0, 1));
        self::assertSame('-1M', Number::abbreviate(-1000000));
        self::assertSame('-1B', Number::abbreviate(-1000000000));
        self::assertSame('-1T', Number::abbreviate(-1000000000000));
        self::assertSame('-1.1T', Number::abbreviate(-1100000000000, 0, 1));
        self::assertSame('-1Q', Number::abbreviate(-1000000000000000));
        self::assertSame('-1KQ', Number::abbreviate(-1000000000000000000));

        // A negative magnitude that rounds down to zero must not keep the sign.
        self::assertSame('0', Number::abbreviate(-0.4));
        self::assertSame('0', Number::abbreviate(-0.05));

        // Values below 0.001 must not be scaled up by a negative exponent.
        self::assertSame('0', Number::abbreviate(0.005));
        self::assertSame('0', Number::abbreviate(0.001));
        self::assertSame('0', Number::abbreviate(-0.005));
        self::assertSame('0.005', Number::abbreviate(0.005, 3));

        self::assertSame('999K', Number::abbreviate(999499));
        self::assertSame('1M', Number::abbreviate(999500));
        self::assertSame('1M', Number::abbreviate(999999));
        self::assertSame('1B', Number::abbreviate(999500000));
        self::assertSame('1B', Number::abbreviate(999999999));

        self::assertSame(
            '1M',
            Number::withLocale('de', () ==> Number::abbreviate(999500)),
        );
        self::assertSame(
            '1M',
            Number::withLocale('fr', () ==> Number::abbreviate(999500)),
        );

        self::assertSame('∞', Number::abbreviate(\INF));
        self::assertSame('-∞', Number::abbreviate(-\INF));
        self::assertSame('NaN', Number::abbreviate(Math\NAN));
    }

    public function testPairs(): void {
        self::assertSame(
            vec[vec[0, 10], vec[10, 20], vec[20, 25]],
            Number::pairs(25, 10, 0, 0),
        );
        self::assertSame(
            vec[vec[0, 9], vec[10, 19], vec[20, 25]],
            Number::pairs(25, 10, 0, 1),
        );
        self::assertSame(
            vec[vec[1, 11], vec[11, 21], vec[21, 25]],
            Number::pairs(25, 10, 1, 0),
        );
        self::assertSame(
            vec[vec[1, 10], vec[11, 20], vec[21, 25]],
            Number::pairs(25, 10, 1, 1),
        );
        self::assertSame(
            vec[vec[0, 1000], vec[1000, 2000], vec[2000, 2500]],
            Number::pairs(2500, 1000, 0, 0),
        );
        self::assertSame(
            vec[vec[0, 999], vec[1000, 1999], vec[2000, 2500]],
            Number::pairs(2500, 1000, 0, 1),
        );
        self::assertSame(
            vec[vec[1, 1001], vec[1001, 2001], vec[2001, 2500]],
            Number::pairs(2500, 1000, 1, 0),
        );
        self::assertSame(
            vec[vec[1, 1000], vec[1001, 2000], vec[2001, 2500]],
            Number::pairs(2500, 1000, 1, 1),
        );
        self::assertSame(
            vec[vec[0, 2.5], vec[2.5, 5.0], vec[5.0, 7.5], vec[7.5, 10.0]],
            Number::pairs(10, 2.5, 0, 0),
        );
        self::assertSame(
            vec[
                vec[0, 2.0],
                vec[2.5, 4.5],
                vec[5.0, 7.0],
                vec[7.5, 9.5],
                vec[10.0, 10],
            ],
            Number::pairs(10, 2.5, 0, 0.5),
        );
        self::assertSame(
            vec[vec[0.5, 3.0], vec[3.0, 5.5], vec[5.5, 8.0], vec[8.0, 10]],
            Number::pairs(10, 2.5, 0.5, 0),
        );
        self::assertSame(
            vec[vec[0.5, 2.5], vec[3.0, 5.0], vec[5.5, 7.5], vec[8.0, 10.0]],
            Number::pairs(10, 2.5, 0.5, 0.5),
        );
    }

    public function testPairsIncludesUpperBoundWhenItStartsANewPair(): void {
        self::assertSame(
            vec[vec[0, 9], vec[10, 19], vec[20, 20]],
            Number::pairs(20, 10),
        );
        self::assertSame(
            vec[vec[0, 9], vec[10, 19], vec[20, 21]],
            Number::pairs(21, 10),
        );
        self::assertSame(
            vec[vec[1, 3], vec[4, 6], vec[7, 9], vec[10, 10]],
            Number::pairs(10, 3, 1),
        );
        self::assertSame(
            vec[vec[0, 10], vec[10, 20]],
            Number::pairs(20, 10, 0, 0),
        );
        self::assertSame(vec[], Number::pairs(0, 10));
        self::assertSame(vec[], Number::pairs(5, 10, 10));
    }

    public function testPairsThrowsWhenByIsZero(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> Number::pairs(100, 0),
        );
    }

    public function testPairsWithNegativeByWorksLikePositive(): void {
        self::assertSame(Number::pairs(100, 10), Number::pairs(100, -10));
    }

    public function testTrim(): void {
        self::assertSame(12, Number::trim(12));
        self::assertSame(120, Number::trim(120));
        self::assertSame(12, Number::trim(12.0));
        self::assertSame(12.3, Number::trim(12.3));
        self::assertSame(12.3, Number::trim(12.30));
        self::assertSame(12.3456789, Number::trim(12.3456789));
        self::assertSame(12.3456789, Number::trim(12.34567890000));
        self::assertSame(\INF, Number::trim(\INF));
        self::assertSame(-\INF, Number::trim(-\INF));
        $trimmed = Number::trim(Math\NAN);
        self::assertTrue($trimmed is float && Math\is_nan($trimmed));
    }

    public function testParse(): void {
        self::assertSame(1234.0, Number::parse('1,234'));
        self::assertSame(1234.5, Number::parse('1,234.5'));
        self::assertSame(1234.56, Number::parse('1,234.56'));
        self::assertSame(-1234.56, Number::parse('-1,234.56'));

        self::assertSame(
            1234.56,
            Number::parse('1.234,56', \NumberFormatter::TYPE_DOUBLE, 'de'),
        );
        self::assertSame(
            1234.56,
            Number::parse('1 234,56', \NumberFormatter::TYPE_DOUBLE, 'fr'),
        );
    }

    public function testParseInt(): void {
        self::assertSame(1234, Number::parseInt('1,234'));
        self::assertSame(1234, Number::parseInt('1,234.5'));
        self::assertSame(-1234, Number::parseInt('-1,234.56'));

        self::assertSame(1234, Number::parseInt('1.234', 'de'));
        self::assertSame(1234, Number::parseInt('1 234', 'fr'));

        self::assertSame(3000000000, Number::parseInt('3,000,000,000'));
        self::assertSame(-3000000000, Number::parseInt('-3,000,000,000'));
        self::assertSame(
            Math\INT64_MAX,
            Number::parseInt((string)Math\INT64_MAX),
        );
    }

    public function testParseFloat(): void {
        self::assertSame(1234.0, Number::parseFloat('1,234'));
        self::assertSame(1234.5, Number::parseFloat('1,234.5'));
        self::assertSame(1234.56, Number::parseFloat('1,234.56'));
        self::assertSame(-1234.56, Number::parseFloat('-1,234.56'));

        self::assertSame(1234.56, Number::parseFloat('1.234,56', 'de'));
        self::assertSame(1234.56, Number::parseFloat('1 234,56', 'fr'));
    }
}

<<__EntryPoint>>
async function laravel_support_number_test(): Awaitable<void> {
    await (new SupportNumberTest())->run();
}
