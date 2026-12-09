namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Casts\{
    ArrayObject,
    AsEnumArrayObject,
    AsEnumCollection,
};
use type Illuminate\Support\Collection;

enum EnumCastingStringStatus: string as string {
    pending = 'pending';
    done = 'done';
}

enum EnumCastingIntegerStatus: int as int {
    pending = 1;
    done = 2;
}

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelEnumCastingTest.php.
 *
 * The models are the generated DbtEnumCast and DbtUniqueEnumCast fixtures;
 * their "enums" option makes string_status and integer_status columns of
 * the Hack enums, read with getAttribute(#column). A Hack enum value is its
 * backing value at runtime, so saving and toArray() store and serialise it
 * as is. The enum collection and array object columns use the
 * AsEnumCollection and AsEnumArrayObject casters through the typed cast API.
 *
 * Left out:
 * - The arrayable_status column and its assertions: a Hack enum cannot
 *   implement Arrayable.
 * - testAttributeCastToAnEnumCanNotBeSetToAnotherEnum: the typechecker
 *   rejects another enum for the column.
 * - testAttributeCastToAnEnumCanNotBeSetToAValueNotDefinedOnTheEnum: the
 *   setter takes the enum type; a stored value not defined on the enum
 *   fails on read instead, which testUndefinedStoredValueFailsOnRead checks.
 * - testEnumsAreNotConvertedOnSaveWhenAlreadyCorrect: it is
 *   testEnumsAreConvertedOnSave with the same assertions.
 */
final class EloquentModelEnumCastingTest extends TestCase {
    private static async function database(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_enum_casts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, string_status VARCHAR(100) NULL, string_status_collection TEXT NULL, string_status_array TEXT NULL, integer_status INTEGER NULL, integer_status_collection TEXT NULL, integer_status_array TEXT NULL, non_enum_status VARCHAR(100) NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_unique_enum_casts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, string_status VARCHAR(100) NOT NULL UNIQUE)',
        ));
        return $db;
    }

    private static async function row(
        Connection $db,
        int $id,
    ): Awaitable<dict<string, mixed>> {
        $rows = await $db->select(
            Sql::join(
                vec[
                    Sql::raw('SELECT * FROM dbt_enum_casts WHERE id ='),
                    Sql::integer($id),
                ],
                Sql::raw(' '),
            ),
        );
        return dict($rows[0]);
    }

    private static function newModel(Connection $db): EnumCastModel {
        $model = new EnumCastModel($db, shape(
            'string_status' => EnumCastingStringStatus::pending,
            'integer_status' => EnumCastingIntegerStatus::pending,
        ));
        $model->setCasts();
        return $model;
    }

    public async function testEnumsAreCastable(): Awaitable<void> {
        $db = await self::database();
        await $db->execute(Sql::raw(
            'INSERT INTO dbt_enum_casts (string_status, string_status_collection, string_status_array, integer_status, integer_status_collection, integer_status_array) VALUES (\'pending\', \'["pending","done"]\', \'["pending","done"]\', 1, \'[1,2]\', \'[1,2]\')',
        ));

        $model = await Models\DbtEnumCast::query($db)->firstOrFail();

        self::assertSame(
            EnumCastingStringStatus::pending,
            $model->getAttribute(#string_status),
        );
        self::assertSame(
            vec[
                EnumCastingStringStatus::pending,
                EnumCastingStringStatus::done,
            ],
            vec(
                AsEnumCollection::of(EnumCastingStringStatus::class)
                    ->get($model->string_status_collection)
                    ->all(),
            ),
        );
        self::assertSame(
            vec[
                EnumCastingStringStatus::pending,
                EnumCastingStringStatus::done,
            ],
            vec(
                AsEnumArrayObject::of(EnumCastingStringStatus::class)
                    ->get($model->string_status_array)
                    ->toArray(),
            ),
        );
        self::assertSame(
            EnumCastingIntegerStatus::pending,
            $model->getAttribute(#integer_status),
        );
        self::assertSame(
            vec[
                EnumCastingIntegerStatus::pending,
                EnumCastingIntegerStatus::done,
            ],
            vec(
                AsEnumCollection::of(EnumCastingIntegerStatus::class)
                    ->get($model->integer_status_collection)
                    ->all(),
            ),
        );
    }

    public async function testEnumsReturnNullWhenNull(): Awaitable<void> {
        $db = await self::database();
        await $db->execute(Sql::raw(
            'INSERT INTO dbt_enum_casts (string_status) VALUES (NULL)',
        ));

        $model = await Models\DbtEnumCast::query($db)->firstOrFail();

        self::assertNull($model->getAttribute(#string_status));
        self::assertNull($model->string_status_collection);
        self::assertNull($model->string_status_array);
        self::assertNull($model->getAttribute(#integer_status));
        self::assertNull($model->integer_status_collection);
        self::assertNull($model->integer_status_array);
    }

    public async function testEnumsAreCastableToArray(): Awaitable<void> {
        $db = await self::database();
        $model = self::newModel($db);

        $array = $model->toArray();

        self::assertSame('pending', ($array['string_status'] ?? null));
        self::assertSame(
            '["pending","done"]',
            ($array['string_status_collection'] ?? null),
        );
        self::assertSame('["pending","done"]', (
            $array['string_status_array'] ?? null
        ));
        self::assertSame(1, ($array['integer_status'] ?? null));
        self::assertSame('[1,2]', (
            $array['integer_status_collection'] ?? null
        ));
        self::assertSame('[1,2]', ($array['integer_status_array'] ?? null));
    }

    public async function testEnumsAreCastableToArrayWhenNull(
    ): Awaitable<void> {
        $db = await self::database();
        $model = new Models\DbtEnumCast($db, shape(
            'string_status' => null,
            'integer_status' => null,
        ));

        $array = $model->toArray();

        self::assertNull(($array['string_status'] ?? null));
        self::assertNull(($array['integer_status'] ?? null));
    }

    public async function testEnumsAreConvertedOnSave(): Awaitable<void> {
        $db = await self::database();
        $model = self::newModel($db);

        await $model->save();

        self::assertEquals(
            dict[
                'id' => $model->id,
                'string_status' => 'pending',
                'string_status_collection' => '["pending","done"]',
                'string_status_array' => '["pending","done"]',
                'integer_status' => 1,
                'integer_status_collection' => '[1,2]',
                'integer_status_array' => '[1,2]',
                'non_enum_status' => null,
            ],
            await self::row($db, $model->id),
        );
    }

    public async function testEnumsAcceptNullOnSave(): Awaitable<void> {
        $db = await self::database();
        $model = new Models\DbtEnumCast($db, shape(
            'string_status' => null,
            'integer_status' => null,
        ));

        await $model->save();

        self::assertEquals(
            dict[
                'id' => $model->id,
                'string_status' => null,
                'string_status_collection' => null,
                'string_status_array' => null,
                'integer_status' => null,
                'integer_status_collection' => null,
                'integer_status_array' => null,
                'non_enum_status' => null,
            ],
            await self::row($db, $model->id),
        );
    }

    public async function testEnumsAcceptBackedValueOnSave(): Awaitable<void> {
        $db = await self::database();
        $model = new Models\DbtEnumCast($db, shape(
            'string_status' => EnumCastingStringStatus::assert('pending'),
            'integer_status' => EnumCastingIntegerStatus::assert(1),
        ));
        await $model->save();

        $model = await Models\DbtEnumCast::query($db)->firstOrFail();

        self::assertSame(
            EnumCastingStringStatus::pending,
            $model->getAttribute(#string_status),
        );
        self::assertSame(
            EnumCastingIntegerStatus::pending,
            $model->getAttribute(#integer_status),
        );
    }

    public async function testFirstOrNew(): Awaitable<void> {
        $db = await self::database();
        await $db->execute(Sql::raw(
            'INSERT INTO dbt_enum_casts (string_status, integer_status) VALUES (\'pending\', 1)',
        ));

        $model = await Models\DbtEnumCast::query($db)->firstOrNew(shape(
            'string_status' => EnumCastingStringStatus::pending,
        ));
        $model2 = await Models\DbtEnumCast::query($db)->firstOrNew(shape(
            'string_status' => EnumCastingStringStatus::done,
        ));

        self::assertTrue($model->exists);
        self::assertFalse($model2->exists);
        await $model2->save();
        self::assertSame(
            EnumCastingStringStatus::done,
            $model2->getAttribute(#string_status),
        );
    }

    public async function testFirstOrCreate(): Awaitable<void> {
        $db = await self::database();
        await $db->execute(Sql::raw(
            'INSERT INTO dbt_enum_casts (string_status, integer_status) VALUES (\'pending\', 1)',
        ));

        $model = await Models\DbtEnumCast::query($db)->firstOrCreate(shape(
            'string_status' => EnumCastingStringStatus::pending,
        ));
        $model2 = await Models\DbtEnumCast::query($db)->firstOrCreate(shape(
            'string_status' => EnumCastingStringStatus::done,
        ));

        self::assertSame(
            EnumCastingStringStatus::pending,
            $model->getAttribute(#string_status),
        );
        self::assertSame(
            EnumCastingStringStatus::done,
            $model2->getAttribute(#string_status),
        );
    }

    public async function testAnAttributeWithoutACastCanBeSetToAnEnum(
    ): Awaitable<void> {
        $db = await self::database();
        $model = new Models\DbtEnumCast($db);

        $model->non_enum_status = EnumCastingStringStatus::pending;

        self::assertSame('pending', $model->non_enum_status);
    }

    public async function testUndefinedStoredValueFailsOnRead(
    ): Awaitable<void> {
        $db = await self::database();
        await $db->execute(Sql::raw(
            'INSERT INTO dbt_enum_casts (string_status) VALUES (\'unexpected_value\')',
        ));
        $model = await Models\DbtEnumCast::query($db)->firstOrFail();

        self::assertThrows(
            \UnexpectedValueException::class,
            () ==> $model->getAttribute(#string_status),
        );
    }

    public async function testCreateOrFirst(): Awaitable<void> {
        $db = await self::database();
        $query = Models\DbtUniqueEnumCast::query($db);

        $model1 = await $query->createOrFirst(shape(
            'string_status' => EnumCastingStringStatus::pending,
        ));
        $model2 = await Models\DbtUniqueEnumCast::query($db)->createOrFirst(
            shape('string_status' => EnumCastingStringStatus::pending),
        );
        $model3 = await Models\DbtUniqueEnumCast::query($db)->createOrFirst(
            shape('string_status' => EnumCastingStringStatus::done),
        );

        self::assertSame(
            EnumCastingStringStatus::pending,
            $model1->getAttribute(#string_status),
        );
        self::assertSame(
            EnumCastingStringStatus::pending,
            $model2->getAttribute(#string_status),
        );
        self::assertTrue($model1->is($model2));
        self::assertSame(
            EnumCastingStringStatus::done,
            $model3->getAttribute(#string_status),
        );
    }
}

final class EnumCastModel extends Models\DbtEnumCast {
    public function setCasts(): void {
        $this->setClassCastableAttribute(
            #string_status_collection,
            AsEnumCollection::of(EnumCastingStringStatus::class),
            new Collection(vec[
                EnumCastingStringStatus::pending,
                EnumCastingStringStatus::done,
            ]),
        );
        $this->setClassCastableAttribute(
            #string_status_array,
            AsEnumArrayObject::of(EnumCastingStringStatus::class),
            new ArrayObject(vec[
                EnumCastingStringStatus::pending,
                EnumCastingStringStatus::done,
            ]),
        );
        $this->setClassCastableAttribute(
            #integer_status_collection,
            AsEnumCollection::of(EnumCastingIntegerStatus::class),
            new Collection(vec[
                EnumCastingIntegerStatus::pending,
                EnumCastingIntegerStatus::done,
            ]),
        );
        $this->setClassCastableAttribute(
            #integer_status_array,
            AsEnumArrayObject::of(EnumCastingIntegerStatus::class),
            new ArrayObject(vec[
                EnumCastingIntegerStatus::pending,
                EnumCastingIntegerStatus::done,
            ]),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_model_enum_casting_test(
): Awaitable<void> {
    await (new EloquentModelEnumCastingTest())->run();
}
