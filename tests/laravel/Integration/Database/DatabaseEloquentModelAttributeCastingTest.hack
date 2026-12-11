namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Casts\Attribute;
use type Illuminate\Database\Eloquent\Concerns\AttributeAccessor;

/**
 * Port of laravel/framework
 * tests/Integration/Database/DatabaseEloquentModelAttributeCastingTest.php.
 *
 * The model extends the generated RelTag and declares its Attribute
 * accessors in attributeAccessors(); accessor() reads one by name, as a
 * magic property read does upstream (transformModelValue()).
 *
 * Left out (Hack accessors are getters; setters are typed attribute
 * setters on one column, and there is no magic property access):
 * - testBasicCustomCasting, testGetOriginalWithCastValueObjects,
 *   testOneWayCasting and testSettingRawAttributesClearsTheCastCache:
 *   Attribute set closures that write several columns, and value objects
 *   written back to the attributes when they change.
 */
final class DatabaseEloquentModelAttributeCastingTest extends TestCase {
    private static async function model(): Awaitable<AttributeCastTag> {
        return new AttributeCastTag(await SQLiteConnector::open(':memory:'));
    }

    public async function testCastsThatOnlyHaveGetterDoNotPersistAnythingToModelOnSave(
    ): Awaitable<void> {
        $model = await self::model();
        self::assertTrue(
            $model->accessor('virtual') is \Illuminate\Support\Collection<_, _>,
        );
        self::assertEmpty($model->getAttributes());
        self::assertEmpty($model->getDirty());
    }

    public async function testCastsThatOnlyHaveGetterThatReturnsPrimitivesAreNotCached(
    ): Awaitable<void> {
        $model = await self::model();
        $previous = null;
        for ($i = 0; $i <= 10; $i++) {
            $current = $model->accessor('virtualString');
            self::assertNotSame($previous, $current);
            $previous = $current;
        }
    }

    public async function testAttributesCanCacheStrings(): Awaitable<void> {
        $model = await self::model();
        $previous = $model->accessor('virtual_string_cached');
        self::assertTrue($previous is string);
        self::assertSame($previous, $model->accessor('virtual_string_cached'));
    }

    public async function testAttributesCanCacheBooleans(): Awaitable<void> {
        $model = await self::model();
        $first = $model->accessor('virtual_boolean_cached');
        self::assertTrue($first is bool);
        for ($i = 0; $i <= 10; $i++)
            self::assertSame(
                $first,
                $model->accessor('virtual_boolean_cached'),
            );
    }

    public async function testAttributesCanCacheNull(): Awaitable<void> {
        $model = await self::model();
        self::assertSame(0, $model->virtualNullCalls);
        $first = $model->accessor('virtual_null_cached');
        self::assertNull($first);
        self::assertSame(1, $model->virtualNullCalls);
        for ($i = 0; $i <= 10; $i++)
            self::assertSame($first, $model->accessor('virtual_null_cached'));
        self::assertSame(1, $model->virtualNullCalls);
    }

    public async function testAttributesByDefaultDontCacheBooleans(
    ): Awaitable<void> {
        $model = await self::model();
        $first = $model->accessor('virtual_boolean');
        self::assertTrue($first is bool);
        for ($i = 0; $i <= 50; $i++) {
            $current = $model->accessor('virtual_boolean');
            self::assertTrue($current is bool);
            if ($first !== $current) return;
        }
        self::fail('"virtual_boolean" seems to be cached.');
    }

    public async function testCastsThatOnlyHaveGetterThatReturnsObjectAreCached(
    ): Awaitable<void> {
        await self::assertCached('virtualObject', true);
    }

    public async function testCastsThatOnlyHaveGetterThatReturnsDateTimeAreCached(
    ): Awaitable<void> {
        await self::assertCached('virtualDateTime', true);
    }

    public async function testCastsThatOnlyHaveGetterThatReturnsObjectAreNotCached(
    ): Awaitable<void> {
        await self::assertCached('virtualObjectWithoutCaching', false);
    }

    public async function testCastsThatOnlyHaveGetterThatReturnsDateTimeAreNotCached(
    ): Awaitable<void> {
        await self::assertCached('virtualDateTimeWithoutCaching', false);
    }

    public async function testCastsThatOnlyHaveGetterThatReturnsObjectAreNotCachedFluent(
    ): Awaitable<void> {
        await self::assertCached('virtualObjectWithoutCachingFluent', false);
    }

    public async function testCastsThatOnlyHaveGetterThatReturnsDateTimeAreNotCachedFluent(
    ): Awaitable<void> {
        await self::assertCached('virtualDateTimeWithoutCachingFluent', false);
    }

    private static async function assertCached(
        string $key,
        bool $cached,
    ): Awaitable<void> {
        $model = await self::model();
        $previous = $model->accessor($key);
        for ($i = 0; $i <= 10; $i++) {
            $current = $model->accessor($key);
            if ($cached) {
                self::assertSame($previous, $current);
            } else {
                self::assertNotSame($previous, $current);
            }
            $previous = $current;
        }
    }
}

final class AttributeCastAddress {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Upstream value object. */
        public string $lineOne,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Upstream value object. */
        public string $lineTwo,
    ) {}
}

final class AttributeCastTag extends Models\RelTag {
    public int $virtualNullCalls = 0;

    public function accessor(string $key): mixed {
        return $this->transformModelValue($key, null);
    }

    private static function random(): string {
        return (string)\bin2hex(\random_bytes(5));
    }

    private static function later(): \DateTimeImmutable {
        return (new \DateTimeImmutable())
            ->modify('+'.\random_int(0, 10000).' seconds');
    }

    <<__Override>>
    protected function attributeAccessors(): dict<string, AttributeAccessor> {
        return dict[
            'virtual' =>
                Attribute::make(() ==> new \Illuminate\Support\Collection()),
            'virtualString' => Attribute::make(() ==> self::random()),
            'virtual_string_cached' =>
                Attribute::get(() ==> self::random())->shouldCache(),
            'virtual_boolean_cached' =>
                Attribute::get(() ==> \random_int(0, 1) === 1)->shouldCache(),
            'virtual_boolean' => Attribute::get(() ==> \random_int(0, 1) === 1),
            'virtual_null_cached' => Attribute::get(() ==> {
                $this->virtualNullCalls++;
                return null;
            })->shouldCache(),
            'virtualObject' => Attribute::make(
                () ==> new AttributeCastAddress(self::random(), self::random()),
            ),
            'virtualDateTime' => Attribute::make(() ==> self::later()),
            'virtualObjectWithoutCachingFluent' => Attribute::make(
                () ==> new AttributeCastAddress(self::random(), self::random()),
            )->withoutObjectCaching(),
            'virtualDateTimeWithoutCachingFluent' =>
                Attribute::make(() ==> self::later())->withoutObjectCaching(),
            'virtualObjectWithoutCaching' => Attribute::get(
                () ==> new AttributeCastAddress(self::random(), self::random()),
            )->withoutObjectCaching(),
            'virtualDateTimeWithoutCaching' =>
                Attribute::get(() ==> self::later())->withoutObjectCaching(),
        ];
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_model_attribute_casting_test(
): Awaitable<void> {
    await (new DatabaseEloquentModelAttributeCastingTest())->run();
}
