namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\Str;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentUniqueStringPrimaryKeysTest.php.
 *
 * The models are generated: a "generated_key" of uuid7, uuid4 or ulid
 * makes bin/models use HasUuids, HasVersion4Uuids or HasUlids. The extra
 * unique columns come from a subclass overriding uniqueIds(), as in
 * Laravel.
 *
 * Left out:
 * - testModelWithoutUuidPrimaryKeyCanBeCreated(Quietly): a generated model
 *   with an integer key does not use a unique-ID trait.
 * - testModelWithCustomUuidPrimaryKeyNameCanBeCreated(Quietly): the key
 *   name comes from the schema, so it is covered by the uuid cases.
 * - testUpsertWithUuidPrimaryKey: generated upserts take typed rows whose
 *   key is generated when omitted; covered by tests/models.hack.
 */
final class EloquentUniqueStringPrimaryKeysTest extends TestCase {
    public async function testModelWithUuidPrimaryKeyCanBeCreated(
    ): Awaitable<void> {
        $db = await eloquent_database();
        $item = await UuidItemWithUniqueName::create(shape('name' => ''), $db);
        self::assertTrue(Str::isUuid($item->id));
        self::assertTrue(Str::isUuid($item->name));
        self::assertSame(
            $item->id,
            (await Models\EleUuidItem::findOrFail($item->id, $db))->id,
        );
    }

    public async function testModelWithOrderedUuidPrimaryKeyCanBeCreated(
    ): Awaitable<void> {
        $db = await eloquent_database();
        $item =
            await Models\EleOrderedUuidItem::create(shape('name' => 'a'), $db);
        self::assertTrue(Str::isUuid($item->id));
        self::assertSame('string', $item->getKeyType());
        self::assertFalse($item->getIncrementing());
    }

    public async function testModelWithUlidPrimaryKeyCanBeCreated(
    ): Awaitable<void> {
        $db = await eloquent_database();
        $item = await Models\EleUlidItem::create(shape('name' => 'a'), $db);
        self::assertTrue(Str::isUlid($item->id));
        self::assertSame($item->id, Str::lower($item->id));
    }

    public async function testModelWithUuidPrimaryKeyCanBeCreatedQuietly(
    ): Awaitable<void> {
        $db = await eloquent_database();
        $item = new UuidItemWithUniqueName($db);
        await $item->saveQuietly();
        self::assertTrue(Str::isUuid($item->id));
        self::assertTrue(Str::isUuid($item->name));
    }

    public async function testModelWithUlidPrimaryKeyCanBeCreatedQuietly(
    ): Awaitable<void> {
        $db = await eloquent_database();
        $item = new Models\EleUlidItem($db, shape('name' => 'a'));
        await $item->saveQuietly();
        self::assertTrue(Str::isUlid($item->id));
    }

    public async function testGivenKeyIsKept(): Awaitable<void> {
        $db = await eloquent_database();
        $id = Str::uuid7();
        $item = await Models\EleUuidItem::create(
            shape('id' => $id, 'name' => 'a'),
            $db,
        );
        self::assertSame($id, $item->id);
    }

    public async function testInvalidRouteValueIsNotFound(): Awaitable<void> {
        $db = await eloquent_database();
        $item = new Models\EleUuidItem($db);
        self::assertThrows(
            \Illuminate\Database\Eloquent\ModelNotFoundException::class,
            () ==> $item->validateRouteBindingValue('not-a-uuid', 'id'),
        );
        $item->validateRouteBindingValue(Str::uuid7(), 'id');
    }
}

final class UuidItemWithUniqueName extends Models\EleUuidItem {
    <<__Override>>
    public function uniqueIds(): vec<string> {
        return vec[$this->getKeyName(), 'name'];
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_unique_string_primary_keys_test(
): Awaitable<void> {
    await (new EloquentUniqueStringPrimaryKeysTest())->run();
}
