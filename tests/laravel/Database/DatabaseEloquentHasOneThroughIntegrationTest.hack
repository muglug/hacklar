namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\ModelNotFoundException;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentHasOneThroughIntegrationTest.php.
 *
 * The models are the generated relation fixtures (RelPosition, RelUser,
 * RelContract) over an in-memory SQLite database. is() and isNot() run an
 * existence query, so they are awaited. Callbacks are async, and cursor()
 * and lazy() are async generators.
 *
 * Left out:
 * - testItLoadsADefaultHasOneThroughRelation and the custom intermediate
 *   and local key variants: generated relations always name every key.
 * - testWithWhereHasOnARelationWithCustomIntermediateAndLocalKey:
 *   withWhereHas is not ported.
 * - testOnlyProperColumnsAreSelectedIfProvided: first() takes no column list.
 * - testIntermediateSoftDeletesAreIgnored, testTouch: the intermediate table
 *   has no soft-delete scope and relation touch() is the builder's.
 */
final class DatabaseEloquentHasOneThroughIntegrationTest extends TestCase {
    public async function testItLoadsAHasOneThroughRelationWithCustomKeys(
    ): Awaitable<void> {
        $db = await self::seedData();
        $position = await Models\RelPosition::query($db)->firstOrFail();
        $contract = await $position->getRelationValue(
            Models\RelPositionRelations::contract,
        );

        self::assertSame('A title', $contract?->title);
    }

    public async function testIsMethod(): Awaitable<void> {
        $db = await relation_database();
        $otherPosition = await self::position($db, 1, 'Engineer');
        $position = await self::position($db, 2, 'President');
        $user = await self::user($db, 1, 2, 'taylorotwell@gmail.com');
        $otherUser = await self::user($db, 2, 1, 'abigailotwell@gmail.com');
        $contract = await $user->contract()
            ->create(shape('id' => 1, 'title' => 'A title'));
        $otherContract = await $otherUser->contract()
            ->create(shape('id' => 2, 'title' => 'Another title'));

        self::assertTrue(await $position->contract()->is($contract));
        self::assertFalse(await $position->contract()->is($otherContract));
        self::assertTrue(await $otherPosition->contract()->isNot($contract));
        self::assertFalse(
            await $otherPosition->contract()->isNot($otherContract),
        );
        self::assertFalse(await $position->contract()->is(null));
    }

    public async function testEagerLoadingARelationWithCustomIntermediateAndLocalKey(
    ): Awaitable<void> {
        $db = await self::seedData();
        $position = await Models\RelPosition::query($db)
            ->with(Models\RelPositionRelations::contract)
            ->firstOrFail();

        self::assertSame(
            'A title',
            $position->getRelation(Models\RelPositionRelations::contract)
                ?->title,
        );
    }

    public async function testWhereHasOnARelationWithCustomIntermediateAndLocalKey(
    ): Awaitable<void> {
        $db = await self::seedData();
        $position = await Models\RelPosition::query($db)
            ->whereHas(
                Models\RelPositionRelations::contract,
                $query ==> $query->where(#title, 'A title'),
            )
            ->get();

        self::assertCount(1, $position);
    }

    public async function testFirstOrFailThrowsAnException(): Awaitable<void> {
        $db = await relation_database();
        await self::position($db, 1, 'President');
        await self::user($db, 1, 1, 'taylorotwell@gmail.com');
        $position = await Models\RelPosition::query($db)->firstOrFail();

        await self::assertThrowsAsync(
            ModelNotFoundException::class,
            () ==> $position->contract()->firstOrFail(),
            'No query results for model ['.nameof Models\RelContract.'].',
        );
    }

    public async function testFindOrFailThrowsAnException(): Awaitable<void> {
        $db = await relation_database();
        await self::position($db, 1, 'President');
        await self::user($db, 1, 1, 'taylorotwell@gmail.com');
        $position = await Models\RelPosition::query($db)->firstOrFail();

        await self::assertThrowsAsync(
            ModelNotFoundException::class,
            () ==> $position->contract()->findOrFail(1),
        );
    }

    public async function testFirstRetrievesFirstRecord(): Awaitable<void> {
        $db = await self::seedData();
        $position = await Models\RelPosition::query($db)->firstOrFail();
        $contract = await $position->contract()->first();

        self::assertNotNull($contract);
        self::assertSame('A title', $contract?->title);
    }

    public async function testAllColumnsAreRetrievedByDefault(
    ): Awaitable<void> {
        $db = await self::seedData();
        $position = await Models\RelPosition::query($db)->firstOrFail();
        $contract = await $position->contract()->first();

        self::assertSame(
            vec['id', 'user_id', 'title'],
            \HH\Lib\Vec\keys($contract?->getAttributes() ?? dict[]),
        );
    }

    public async function testChunkReturnsCorrectModels(): Awaitable<void> {
        $db = await self::seedData();
        await self::seedDataExtended($db);
        $position = await Models\RelPosition::find(2, $db);
        invariant($position is nonnull, 'Seeded position');

        $titles = new Ref(vec[]);
        await $position->contract()->chunk(10, async ($contracts, $_page) ==> {
            foreach ($contracts as $contract)
                $titles->value[] = $contract->title;
            return null;
        });
        self::assertSame(vec['Example1 title1'], $titles->value);
    }

    public async function testCursorReturnsCorrectModels(): Awaitable<void> {
        $db = await self::seedData();
        await self::seedDataExtended($db);
        $position = await Models\RelPosition::find(2, $db);
        invariant($position is nonnull, 'Seeded position');

        $titles = vec[];
        foreach ($position->contract()->cursor() await as $contract)
            $titles[] = $contract->title;
        self::assertSame(vec['Example1 title1'], $titles);
    }

    public async function testEachReturnsCorrectModels(): Awaitable<void> {
        $db = await self::seedData();
        await self::seedDataExtended($db);
        $position = await Models\RelPosition::find(2, $db);
        invariant($position is nonnull, 'Seeded position');

        $titles = new Ref(vec[]);
        await $position->contract()->each(async ($contract, $_index) ==> {
            $titles->value[] = $contract->title;
            return null;
        });
        self::assertSame(vec['Example1 title1'], $titles->value);
    }

    public async function testLazyReturnsCorrectModels(): Awaitable<void> {
        $db = await self::seedData();
        await self::seedDataExtended($db);
        $position = await Models\RelPosition::find(2, $db);
        invariant($position is nonnull, 'Seeded position');

        $titles = vec[];
        foreach ($position->contract()->lazy(10) await as $contract)
            $titles[] = $contract->title;
        self::assertSame(vec['Example1 title1'], $titles);
    }

    public async function testEagerLoadingLoadsRelatedModelsCorrectly(
    ): Awaitable<void> {
        $db = await self::seedData();
        $position = await Models\RelPosition::query($db)
            ->with(Models\RelPositionRelations::contract)
            ->firstOrFail();

        self::assertSame('President', $position->name);
        self::assertSame(
            'A title',
            $position->getRelation(Models\RelPositionRelations::contract)
                ?->title,
        );
    }

    // SupportsDefaultModels: withDefault() fills a missing related model.
    public async function testWithDefault(): Awaitable<void> {
        $db = await relation_database();
        $position = await self::position($db, 1, 'President');

        self::assertNull(await $position->contract()->getResults());
        $default = await $position->contract()
            ->withDefault(($contract, $parent) ==> {
                $contract->title = 'Default for '.$parent->name;
            })
            ->getResults();
        self::assertFalse($default?->exists ?? true);
        self::assertSame('Default for President', $default?->title);
        self::assertNull(
            await $position->contract()
                ->withDefault()
                ->withoutDefault()
                ->getResults(),
        );
    }

    // Added: make() and create() forward to the related query, without
    // the intermediate keys, as Laravel's __call does.
    public async function testMakeAndCreateForwardToTheRelatedQuery(
    ): Awaitable<void> {
        $db = await self::seedData();
        $position = await Models\RelPosition::query($db)->firstOrFail();
        $made = $position->contract()
            ->make(shape('id' => 5, 'user_id' => 1, 'title' => 'Made'));
        self::assertFalse($made->exists);
        $created = await $position->contract()
            ->forceCreate(shape('id' => 6, 'user_id' => 9, 'title' => 'Made'));
        self::assertTrue($created->exists);
        self::assertSame(
            9,
            (await Models\RelContract::query($db)->findOrFail(6))->user_id,
        );
    }

    private static async function position(
        Connection $db,
        int $id,
        string $name,
    ): Awaitable<Models\RelPosition> {
        return await Models\RelPosition::create(
            shape('id' => $id, 'name' => $name),
            $db,
        );
    }

    private static async function user(
        Connection $db,
        int $id,
        int $position,
        string $email,
    ): Awaitable<Models\RelUser> {
        return await Models\RelUser::create(
            shape(
                'id' => $id,
                'email' => $email,
                'country_id' => 0,
                'position_id' => $position,
            ),
            $db,
        );
    }

    private static async function seedData(): Awaitable<Connection> {
        $db = await relation_database();
        await self::position($db, 1, 'President');
        $user = await self::user($db, 1, 1, 'taylorotwell@gmail.com');
        await $user->contract()->create(shape('id' => 1, 'title' => 'A title'));
        return $db;
    }

    private static async function seedDataExtended(
        Connection $db,
    ): Awaitable<void> {
        await self::position($db, 2, 'Vice President');
        $user = await self::user($db, 2, 2, 'example1@gmail.com');
        await $user->contract()
            ->create(shape('id' => 2, 'title' => 'Example1 title1'));
    }
}

<<__EntryPoint>>
async function laravel_database_has_one_through_integration_test(
): Awaitable<void> {
    await (new DatabaseEloquentHasOneThroughIntegrationTest())->run();
}
