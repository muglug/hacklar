namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\Exceptions\MathException;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelDecimalCastingTest.php.
 *
 * The anonymous models and TestModel1 are subclasses of the fixture
 * DbtDcModel over an in-memory SQLite database, with Laravel's decimal
 * casts on its amount and decimal_field columns.
 *
 * Hack-forced differences:
 * - The columns are typed ?string fields, so the casted value is read
 *   through toArray(); float inputs (0.123456789e3, 1_234.5, .8) are their
 *   string forms.
 * - testItWrapsThrownExceptions checks the MathException message only:
 *   there is no Brick\Math NumberFormatException to wrap.
 * - testDecimalsAreCastable's integer assignment (12) is the string '12'.
 */
final class EloquentModelDecimalCastingTest extends TestCase {
    public async function testItHandlesExponent(): Awaitable<void> {
        $model = await self::amount(20);
        $model->amount = '0.123456789e3';
        self::assertSame('123.45678900000000000000', self::read($model));
        $model->amount = '123.456789';
        self::assertSame('123.45678900000000000000', self::read($model));
    }

    public async function testItLimitsExponent(): Awaitable<void> {
        $model = await self::amount(2);
        $model->amount = '1e-1000';
        self::assertSame('0.00', self::read($model));

        foreach (vec['1e-100000000', '1E+100000000'] as $value) {
            $model->amount = $value;
            self::assertSame(
                'Unable to cast value to a decimal.',
                self::failure($model),
            );
        }
    }

    public async function testItHandlesIntegersWithUnderscores(
    ): Awaitable<void> {
        $model = await self::amount(2);
        $model->amount = '1234.5';
        self::assertSame('1234.50', self::read($model));
    }

    public async function testItWrapsThrownExceptions(): Awaitable<void> {
        $model = await self::amount(20);
        $model->amount = 'foo';
        self::assertSame(
            'Unable to cast value to a decimal.',
            self::failure($model),
        );
    }

    public async function testItHandlesMissingIntegers(): Awaitable<void> {
        $model = await self::amount(2);
        $model->amount = '0.8';
        self::assertSame('0.80', self::read($model));
        $model->amount = '.8';
        self::assertSame('0.80', self::read($model));
    }

    public async function testItHandlesLargeNumbers(): Awaitable<void> {
        $model = await self::amount(20);
        $model->amount = '0.89898989898989898989';
        self::assertSame('0.89898989898989898989', self::read($model));
        $model->amount = '89898989898989898989';
        self::assertSame(
            '89898989898989898989.00000000000000000000',
            self::read($model),
        );
    }

    public async function testItRounds(): Awaitable<void> {
        $model = await self::amount(2);
        $model->amount = '0.8989898989';
        self::assertSame('0.90', self::read($model));
    }

    public async function testItTrimsLongValues(): Awaitable<void> {
        $model = await self::amount(20);
        $model->amount = '0.89898989898989898989898989898989898989898989';
        self::assertSame('0.89898989898989898990', self::read($model));
    }

    public async function testItDoesntRoundNumbers(): Awaitable<void> {
        $model = await self::amount(1);
        $model->amount = '0.99';
        self::assertSame('1.0', self::read($model));
    }

    public async function testDecimalsAreCastable(): Awaitable<void> {
        $db = await integration_database();
        $user = await DcTestModel1::create(
            shape(
                'decimal_field_2' => '12',
                'decimal_field_4' => '1234',
            ),
            $db,
        );

        self::assertSame('12.00', $user->toArray()['decimal_field_2'] ?? null);
        self::assertSame(
            '1234.0000',
            $user->toArray()['decimal_field_4'] ?? null,
        );

        $user->decimal_field_2 = '12';
        $user->decimal_field_4 = '1234';
        self::assertSame('12.00', $user->toArray()['decimal_field_2'] ?? null);
        self::assertSame(
            '1234.0000',
            $user->toArray()['decimal_field_4'] ?? null,
        );
        self::assertFalse($user->isDirty());

        $user->decimal_field_4 = '1234.1234';
        self::assertTrue($user->isDirty());
    }

    public async function testRoundingDirection(): Awaitable<void> {
        $model = await self::amount(2);
        foreach (
            vec[
                tuple('0.999', '1.00'),
                tuple('-0.999', '-1.00'),
                tuple('0.554', '0.55'),
                tuple('-0.554', '-0.55'),
                tuple('0.555', '0.56'),
                tuple('-0.555', '-0.56'),
                tuple('0.005', '0.01'),
                tuple('-0.005', '-0.01'),
                tuple('0.8989898989', '0.90'),
                tuple('-0.8989898989', '-0.90'),
            ] as list($value, $expected)
        ) {
            $model->amount = $value;
            self::assertSame($expected, self::read($model));
        }
    }

    private static async function amount(int $scale): Awaitable<DcAmount> {
        $db = await integration_database();
        $model = new DcAmount($db);
        $model->scale = $scale;
        return $model;
    }

    private static function read(DcAmount $model): mixed {
        return $model->toArray()['amount'] ?? null;
    }

    private static function failure(DcAmount $model): ?string {
        try {
            $model->toArray();
        } catch (MathException $e) {
            return $e->getMessage();
        }
        return null;
    }
}

final class DcAmount extends Models\DbtDcModel {
    public int $scale = 2;

    <<__Override>>
    protected function casts(): dict<string, string> {
        return dict['amount' => 'decimal:'.$this->scale];
    }
}

final class DcTestModel1 extends Models\DbtDcModel {
    <<__Override>>
    protected function casts(): dict<string, string> {
        return dict[
            'decimal_field_2' => 'decimal:2',
            'decimal_field_4' => 'decimal:4',
        ];
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_model_decimal_casting_test(
): Awaitable<void> {
    await (new EloquentModelDecimalCastingTest())->run();
}
