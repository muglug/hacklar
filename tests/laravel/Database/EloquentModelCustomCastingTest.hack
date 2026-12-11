namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\Dict;
use type Hacklar\Sql;
use type HackCompat\Database\PureJson;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Database\Eloquent\{
    CastsAttributes,
    ComparesCastableAttributes,
};
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Concerns\CastColumns;

/**
 * Port of laravel/framework tests/Database/EloquentModelCustomCastingTest.php.
 *
 * The models are the generated DbtCcCustomCasts and DbtCcDocument; casts
 * are bound by typed accessors through getClassCastableAttributeValue(s)
 * (Hack has no $casts array or magic properties). The address cast spans
 * two columns through pairCastColumns().
 *
 * Hack-forced differences:
 * - HHVM has no gmp extension, so the amount cast returns a small value
 *   object over the integer column.
 * - Cast values are nonnull, so NonNullableString (a null value stored as
 *   '') and the string_field null assertions are left out.
 *
 * Left out:
 * - testInvalidArgumentExceptionOnInvalidValue and
 *   testInvalidArgumentExceptionOnNull: the typed setter only takes an
 *   AddressModel, so the bad values do not type check.
 * - testModelWithCustomCastsWorkWithCustomIncrementDecrement: increment()
 *   takes a number, not a castable value (no IncrementsCastableAttributes).
 * - testModelWithCustomCastsUnguardedCanBeMassAssigned and
 *   testModelWithCustomCastsCanBeGuardedAgainstMassAssigned: create() and
 *   fill() take the table's column shape, so a cast name is not a
 *   mass-assignable key.
 */
final class EloquentModelCustomCastingTest extends TestCase {
    private static async function database(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_cc_casting_table (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, address_line_one VARCHAR NOT NULL, address_line_two VARCHAR NOT NULL, amount INTEGER NOT NULL, string_field VARCHAR NOT NULL, created_at DATETIME, updated_at DATETIME)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_cc_documents (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, document TEXT NOT NULL)',
        ));
        return $db;
    }

    private static async function createCasts(
        Connection $db,
        string $stringField,
    ): Awaitable<CustomCasts> {
        $model = new CustomCasts($db);
        $model->setAddress(
            new AddressModel(
                'address_line_one_value',
                'address_line_two_value',
            ),
        );
        $model->setAmount(new BigAmount('1000'));
        $model->string_field = $stringField;
        await $model->save();
        return $model;
    }

    public async function testSavingCastedAttributesToDatabase(
    ): Awaitable<void> {
        $db = await self::database();
        $model = await self::createCasts($db, 'string_value');

        self::assertSame(
            'address_line_one_value',
            $model->getOriginal(#address_line_one),
        );
        self::assertSame(
            'address_line_one_value',
            $model->getAttribute(#address_line_one),
        );
        self::assertSame(
            'address_line_two_value',
            $model->getOriginal(#address_line_two),
        );
        self::assertSame(
            'address_line_two_value',
            $model->getAttribute(#address_line_two),
        );
        self::assertSame('1000', $model->getRawOriginal()['amount'] ?? null);

        $another = (new CustomCasts($db))->fill(shape(
            'address_line_one' => 'address_line_one_value',
            'address_line_two' => 'address_line_two_value',
            'amount' => 500,
            'string_field' => 'string_value',
        ));
        await $another->save();
        self::assertSame(
            'address_line_one_value',
            $another->address()->lineOne,
        );
        self::assertSame('address_line_one_value', $model->address()->lineOne);
        self::assertSame('address_line_two_value', $model->address()->lineTwo);
        self::assertSame('1000', $model->amount()->value);
        self::assertSame('500', $another->amount()->value);
    }

    public async function testModelsWithCustomCastsCanBeConvertedToArrays(
    ): Awaitable<void> {
        $db = await self::database();
        $model = await self::createCasts($db, 'string_value');
        self::assertEquals(
            dict[
                'address_line_one' => 'address_line_one_value',
                'address_line_two' => 'address_line_two_value',
                'amount' => 1000,
                'string_field' => 'string_value',
                'id' => 1,
            ],
            Dict\filter_keys(
                $model->toArray(),
                $key ==> $key !== 'created_at' && $key !== 'updated_at',
            ),
        );
    }

    public async function testModelWithCustomCastsCompareFunction(
    ): Awaitable<void> {
        $db = await self::database();
        // The raw JSON a database might return: note the spaces after the colons.
        $model = new CustomCastDocument($db);
        $model->setRawAttributes(
            dict[
                'document' => '{"content": "content", "title": "hello world"}',
            ],
        );
        await $model->save();

        // The keys in the other order would encode to a different string.
        $model->setDocument(
            dict['title' => 'hello world', 'content' => 'content'],
        );
        self::assertFalse($model->isDirty('document'));

        $model->setDocument(
            dict['title' => 'hello world 2', 'content' => 'content'],
        );
        self::assertTrue($model->isDirty('document'));
    }
}

final class AddressModel {
    public function __construct(
        public string $lineOne,
        public string $lineTwo,
    ) {}
}

final class AddressCast
    implements CastsAttributes<(string, string), AddressModel> {
    public function get((string, string) $value): AddressModel {
        return new AddressModel($value[0], $value[1]);
    }

    public function set(AddressModel $value)[]: (string, string) {
        return tuple($value->lineOne, $value->lineTwo);
    }
}

final class BigAmount {
    public function __construct(public string $value) {}
}

final class BigAmountCast implements CastsAttributes<int, BigAmount> {
    public function get(int $value): BigAmount {
        return new BigAmount((string)$value);
    }

    public function set(BigAmount $value)[]: int {
        return (int)$value->value;
    }
}

final class CustomCasts extends Models\DbtCcCustomCasts {
    private function addressColumns(
    ): CastColumns<Models\DbtCcCustomCastsFields, (string, string)> {
        return $this->pairCastColumns(
            $this->castColumn(#address_line_one),
            $this->castColumn(#address_line_two),
        );
    }

    public function address(): AddressModel {
        return $this->getClassCastableAttributeValues<
            (string, string),
            AddressModel,
        >($this->addressColumns(), new AddressCast());
    }

    public function setAddress(AddressModel $address): void {
        $this->setClassCastableAttributes(
            $this->addressColumns(),
            new AddressCast(),
            $address,
        );
    }

    public function amount(): BigAmount {
        return $this->getClassCastableAttributeValue<int, BigAmount>(
            #amount,
            new BigAmountCast(),
        );
    }

    public function setAmount(BigAmount $amount): void {
        $this->setClassCastableAttribute(#amount, new BigAmountCast(), $amount);
    }
}

final class JsonDocument {
    public function __construct(public dict<string, mixed> $values) {}
}

final class JsonDocumentCast
    implements
        CastsAttributes<string, JsonDocument>,
        ComparesCastableAttributes {
    public function get(string $value): JsonDocument {
        $decoded = \json_decode($value, true) as KeyedContainer<_, _>;
        $document = dict[];
        foreach ($decoded as $key => $field)
            $document[(string)$key] = $field;
        return new JsonDocument($document);
    }

    public function set(JsonDocument $value)[]: string {
        return PureJson::encode($value->values);
    }

    public function compare(mixed $firstValue, mixed $secondValue): bool {
        return Dict\sort_by_key(($firstValue as JsonDocument)->values) ==
            Dict\sort_by_key(($secondValue as JsonDocument)->values);
    }
}

final class CustomCastDocument extends Models\DbtCcDocument {
    public function document(): JsonDocument {
        return $this->getClassCastableAttributeValue<string, JsonDocument>(
            #document,
            new JsonDocumentCast(),
        );
    }

    public function setDocument(dict<string, mixed> $document): void {
        $this->setClassCastableAttribute(
            #document,
            new JsonDocumentCast(),
            new JsonDocument($document),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_model_custom_casting_test(
): Awaitable<void> {
    await (new EloquentModelCustomCastingTest())->run();
}
