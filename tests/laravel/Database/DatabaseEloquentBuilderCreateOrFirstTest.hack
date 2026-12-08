namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\C;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBuilderCreateOrFirstTest.php,
 * with the fillAndInsert and createOrFirst cases of
 * DatabaseEloquentIntegrationTest.php.
 *
 * The models are the generated relation fixtures over in-memory SQLite
 * instead of a mocked connection. Hack-forced differences:
 *
 * - The builder methods take the query's typed insert row; Laravel's
 *   separate $values array is not taken by createOrFirst, so the values
 *   go into the row.
 * - fromQuery() takes a typed Sql statement instead of a string and
 *   bindings.
 *
 * Left out: the query-log assertions, the closure form of the values, and
 * the cast and enum cases of fillAndInsert, which use model classes with
 * casts these fixtures do not have.
 */
final class DatabaseEloquentBuilderCreateOrFirstTest extends TestCase {
    public async function testCreateOrFirstMethodCreatesNewRecord(
    ): Awaitable<void> {
        $db = await relation_database();

        $tag = await Models\RelTag::query($db)
            ->createOrFirst(shape('id' => 1, 'name' => 'foo'));

        self::assertTrue($tag->exists);
        self::assertSame('foo', $tag->name);
        self::assertSame(1, await Models\RelTag::query($db)->count());
    }

    public async function testCreateOrFirstMethodRetrievesExistingRecord(
    ): Awaitable<void> {
        $db = await relation_database();
        await Models\RelTag::create($db, shape('id' => 1, 'name' => 'foo'));

        $tag = await Models\RelTag::query($db)
            ->createOrFirst(shape('id' => 1, 'name' => 'foo'));

        self::assertTrue($tag->exists);
        self::assertSame(1, $tag->id);
        self::assertSame(1, await Models\RelTag::query($db)->count());
    }

    public async function testCreateOrFirstRethrowsViolationsOfOtherRows(
    ): Awaitable<void> {
        $db = await relation_database();
        await Models\RelTag::create($db, shape('id' => 1, 'name' => 'foo'));

        await self::assertThrowsAsync(
            \Illuminate\Database\UniqueConstraintViolationException::class,
            () ==> Models\RelTag::query($db)
                ->createOrFirst(shape('id' => 1, 'name' => 'bar')),
        );
    }

    public async function testCreateVariants(): Awaitable<void> {
        $db = await relation_database();
        $query = Models\RelTag::query($db);

        $made = $query->make(shape('id' => 1, 'name' => 'made'));
        self::assertFalse($made->exists);
        $created = await $query->create(shape('id' => 2, 'name' => 'created'));
        $quiet =
            await $query->createQuietly(shape('id' => 3, 'name' => 'quiet'));
        $forced =
            await $query->forceCreate(shape('id' => 4, 'name' => 'forced'));
        $both = await $query->forceCreateQuietly(
            shape('id' => 5, 'name' => 'both'),
        );

        self::assertTrue(
            $created->exists &&
                $quiet->exists &&
                $forced->exists &&
                $both->exists,
        );
        self::assertSame(
            vec[2, 3, 4, 5],
            await Models\RelTag::query($db)->orderBy(#id)->pluck(#id),
        );
    }

    public async function testFromQueryHydratesModels(): Awaitable<void> {
        $db = await relation_database();
        await Models\RelTag::create($db, shape('id' => 1, 'name' => 'foo'));
        await Models\RelTag::create($db, shape('id' => 2, 'name' => 'bar'));

        $tags = await Models\RelTag::query($db)
            ->fromQuery(Sql::raw('SELECT * FROM rel_tags WHERE id = 2'));

        self::assertCount(1, $tags);
        self::assertSame('bar', C\firstx($tags)->name);
        self::assertTrue(C\firstx($tags)->exists);
    }

    public async function testCanFillAndInsert(): Awaitable<void> {
        $db = await relation_database();

        self::assertTrue(await Models\RelTag::query($db)->fillAndInsert(vec[
            shape('id' => 1, 'name' => 'taylor'),
            shape('id' => 2, 'name' => 'nuno'),
        ]));
        self::assertTrue(await Models\RelTag::query($db)->fillAndInsert(vec[]));

        self::assertSame(
            vec['taylor', 'nuno'],
            await Models\RelTag::query($db)->orderBy(#id)->pluck(#name),
        );
    }

    public async function testFillAndInsertOrIgnore(): Awaitable<void> {
        $db = await relation_database();

        self::assertSame(
            1,
            await Models\RelTag::query($db)->fillAndInsertOrIgnore(vec[
                shape('id' => 1, 'name' => 'taylor'),
            ]),
        );
        self::assertSame(
            1,
            await Models\RelTag::query($db)->fillAndInsertOrIgnore(vec[
                shape('id' => 1, 'name' => 'taylor'),
                shape('id' => 2, 'name' => 'nuno'),
            ]),
        );
        self::assertSame(2, await Models\RelTag::query($db)->count());
    }

    public async function testFillAndInsertGetId(): Awaitable<void> {
        $db = await relation_database();

        $id = await Models\RelTag::query($db)
            ->fillAndInsertGetId(shape('id' => 7, 'name' => 'taylor'));

        // rel_tags.id is BIGINT, not SQLite's rowid alias, so the returned
        // id is the rowid rather than the key.
        self::assertGreaterThan(0, $id);
        self::assertSame(7, (await Models\RelTag::query($db)->sole())->id);
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_builder_create_or_first_test(
): Awaitable<void> {
    await (new DatabaseEloquentBuilderCreateOrFirstTest())->run();
}
