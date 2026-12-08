namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};
use type Illuminate\Validation\Rules\Date;

/**
 * Port of laravel/framework tests/Validation/ValidationDateRuleTest.php.
 *
 * Carbon::parse() values are DateTimeImmutable instances. Rule::date()
 * takes no arguments, as upstream (which ignores the extra format argument
 * testChainedRules passes); when()/unless() callbacks take the rule and the
 * condition value.
 */
final class ValidationDateRuleTest extends TestCase {
    public function testDefaultDateRule(): void {
        $rule = Rule::date();
        self::assertSame('date', $rule->__toString());

        $rule = new Date();
        self::assertSame('date', $rule->__toString());
    }

    public function testDateFormatRule(): void {
        $rule = Rule::date()->format('d/m/Y');
        self::assertSame('date_format:d/m/Y', $rule->__toString());
    }

    public function testDateEqualsRule(): void {
        $rule = Rule::date()->equals('2024-01-01');
        self::assertSame('date|date_equals:2024-01-01', $rule->__toString());

        $rule = Rule::date()
            ->format('d/m/Y')
            ->equals(new \DateTimeImmutable('2024-01-01'));
        self::assertSame(
            'date_format:d/m/Y|date_equals:01/01/2024',
            $rule->__toString(),
        );
    }

    public function testAfterTodayRule(): void {
        $rule = Rule::date()->afterToday();
        self::assertSame('date|after:today', $rule->__toString());

        $rule = Rule::date()->todayOrAfter();
        self::assertSame('date|after_or_equal:today', $rule->__toString());
    }

    public function testBeforeTodayRule(): void {
        $rule = Rule::date()->beforeToday();
        self::assertSame('date|before:today', $rule->__toString());

        $rule = Rule::date()->todayOrBefore();
        self::assertSame('date|before_or_equal:today', $rule->__toString());
    }

    public function testPastRule(): void {
        $rule = Rule::date()->past();
        self::assertSame('date|before:now', $rule->__toString());

        $rule = Rule::date()->nowOrPast();
        self::assertSame('date|before_or_equal:now', $rule->__toString());
    }

    public function testFutureRule(): void {
        $rule = Rule::date()->future();
        self::assertSame('date|after:now', $rule->__toString());

        $rule = Rule::date()->nowOrFuture();
        self::assertSame('date|after_or_equal:now', $rule->__toString());
    }

    public function testAfterSpecificDateRule(): void {
        $rule = Rule::date()->after(new \DateTimeImmutable('2024-01-01'));
        self::assertSame('date|after:2024-01-01', $rule->__toString());

        $rule = Rule::date()
            ->format('d/m/Y')
            ->after(new \DateTimeImmutable('2024-01-01'));
        self::assertSame(
            'date_format:d/m/Y|after:01/01/2024',
            $rule->__toString(),
        );
    }

    public function testBeforeSpecificDateRule(): void {
        $rule = Rule::date()->before(new \DateTimeImmutable('2024-01-01'));
        self::assertSame('date|before:2024-01-01', $rule->__toString());

        $rule = Rule::date()
            ->format('d/m/Y')
            ->before(new \DateTimeImmutable('2024-01-01'));
        self::assertSame(
            'date_format:d/m/Y|before:01/01/2024',
            $rule->__toString(),
        );
    }

    public function testAfterOrEqualSpecificDateRule(): void {
        $rule =
            Rule::date()->afterOrEqual(new \DateTimeImmutable('2024-01-01'));
        self::assertSame('date|after_or_equal:2024-01-01', $rule->__toString());

        $rule = Rule::date()
            ->format('d/m/Y')
            ->afterOrEqual(new \DateTimeImmutable('2024-01-01'));
        self::assertSame(
            'date_format:d/m/Y|after_or_equal:01/01/2024',
            $rule->__toString(),
        );
    }

    public function testBeforeOrEqualSpecificDateRule(): void {
        $rule =
            Rule::date()->beforeOrEqual(new \DateTimeImmutable('2024-01-01'));
        self::assertSame(
            'date|before_or_equal:2024-01-01',
            $rule->__toString(),
        );

        $rule = Rule::date()
            ->format('d/m/Y')
            ->beforeOrEqual(new \DateTimeImmutable('2024-01-01'));
        self::assertSame(
            'date_format:d/m/Y|before_or_equal:01/01/2024',
            $rule->__toString(),
        );
    }

    public function testBetweenDatesRule(): void {
        $rule = Rule::date()->between(
            new \DateTimeImmutable('2024-01-01'),
            new \DateTimeImmutable('2024-02-01'),
        );
        self::assertSame(
            'date|after:2024-01-01|before:2024-02-01',
            $rule->__toString(),
        );

        $rule = Rule::date()
            ->format('d/m/Y')
            ->between(
                new \DateTimeImmutable('2024-01-01'),
                new \DateTimeImmutable('2024-02-01'),
            );
        self::assertSame(
            'date_format:d/m/Y|after:01/01/2024|before:01/02/2024',
            $rule->__toString(),
        );
    }

    public function testBetweenOrEqualDatesRule(): void {
        $rule = Rule::date()->betweenOrEqual('2024-01-01', '2024-02-01');
        self::assertSame(
            'date|after_or_equal:2024-01-01|before_or_equal:2024-02-01',
            $rule->__toString(),
        );
    }

    public function testChainedRules(): void {
        $rule = Rule::date()
            ->format('Y-m-d')
            ->after('2024-01-01 00:00:00')
            ->before('2025-01-01 00:00:00');
        self::assertSame(
            'date_format:Y-m-d|after:2024-01-01 00:00:00|before:2025-01-01 00:00:00',
            $rule->__toString(),
        );

        $rule = Rule::date()
            ->format('Y-m-d')
            ->when(true, ($rule, $_) ==> $rule->after('2024-01-01'))
            ->unless(true, ($rule, $_) ==> $rule->before('2025-01-01'));
        self::assertSame(
            'date_format:Y-m-d|after:2024-01-01',
            $rule->__toString(),
        );
    }

    public function testDateValidation(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $rule = Rule::date();

        $validator = new Validator(
            $trans,
            dict['date' => 'not a date'],
            dict['date' => $rule],
        );

        self::assertSame(
            $trans->get('validation.date'),
            $validator->errors()->first('date'),
        );

        $validator = new Validator(
            $trans,
            dict['date' => '2024-01-01'],
            dict['date' => $rule],
        );

        self::assertEmpty($validator->errors()->first('date'));

        $rule = Rule::date()->between('2024-01-01', '2025-01-01');

        $validator = new Validator(
            $trans,
            dict['date' => '2024-02-01'],
            dict['date' => $rule->__toString()],
        );

        self::assertEmpty($validator->errors()->first('date'));

        $rule = Rule::date()
            ->between('2024/01/01', '2024/02/01')
            ->format('Y/m/d');

        $validator = new Validator(
            $trans,
            dict['date' => '2024/01/15'],
            dict['date' => vec[$rule]],
        );

        self::assertEmpty($validator->errors()->first('date'));
    }
}

<<__EntryPoint>>
async function laravel_validation_date_rule_test(): Awaitable<void> {
    await (new ValidationDateRuleTest())->run();
}
