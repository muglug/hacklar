namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentHasManyThroughTest.php.
 *
 * The models are the generated DbtHmt* fixtures. Their through keys are
 * nullable, as upstream's are. The users' name and the articles' user_id
 * and title get column defaults, so firstOrNew() and friends can take the
 * partial attribute rows upstream passes; the typed insert rows otherwise
 * require them. Through relations here constrain the related query with a
 * subquery on the intermediate table instead of a join, so related models
 * carry no laravel_through_key attribute.
 *
 * Left out:
 * - testEagerLoadingSpecificColumns, testGlobalScopeColumns: relation
 *   column lists ('teamMates:id,name') and select-only global scopes are
 *   string-column APIs.
 * - The *WithPendingRelation relations inside has(): has() takes generated
 *   relation labels; the pending through() relation's results are checked
 *   directly in testBasicCreateAndRetrieve instead.
 * - testHasOneOfManySameParentAndThroughParentTable, testOne: the
 *   generator has no one-of-many through relations.
 * - testCanReplicateModelLoadedThroughHasManyThrough: replicate() is
 *   covered by the model tests; it is unchanged by the relation.
 */
final class EloquentHasManyThroughTest extends TestCase {
    private static async function database(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_hmt_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, slug VARCHAR(255) NULL, team_id INTEGER NULL, name VARCHAR(255) NOT NULL DEFAULT \'\')',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_hmt_teams (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, owner_id INTEGER NULL, owner_slug VARCHAR(255) NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_hmt_categories (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, parent_id INTEGER NULL, deleted_at DATETIME NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_hmt_products (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, category_id INTEGER NOT NULL, deleted_at DATETIME NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_hmt_articles (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL DEFAULT 0, title VARCHAR(255) NOT NULL DEFAULT \'\' UNIQUE, slug VARCHAR(255) NULL, views INTEGER NOT NULL DEFAULT 0, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        return $db;
    }

    private static function ids(
        vec<\HackCompat\Database\EloquentModel> $models,
    ): vec<mixed> {
        return Vec\map($models, $model ==> $model->getKey());
    }

    public async function testBasicCreateAndRetrieve(): Awaitable<void> {
        $db = await self::database();
        $user = await Models\DbtHmtUser::create(shape('name' => 'Owner'), $db);
        $team1 = await Models\DbtHmtTeam::create(
            shape('owner_id' => $user->id),
            $db,
        );
        $team2 = await Models\DbtHmtTeam::create(
            shape('owner_id' => $user->id),
            $db,
        );
        $mate1 = await Models\DbtHmtUser::create(
            shape('name' => 'John', 'team_id' => $team1->id),
            $db,
        );
        $mate2 = await Models\DbtHmtUser::create(
            shape('name' => 'Jack', 'team_id' => $team2->id, 'slug' => null),
            $db,
        );
        await Models\DbtHmtUser::create(shape('name' => 'Other'), $db);

        self::assertEquals(
            vec[$mate1->id, $mate2->id],
            self::ids(await $user->teamMates()->get()),
        );
        self::assertEquals(
            vec[$mate1->id, $mate2->id],
            self::ids(await $user->through(#ownedTeams)->has(#members)->get()),
        );
        self::assertEquals(
            vec[$user->id],
            self::ids(
                await Models\DbtHmtUser::query($db)->has(#teamMates)->get(),
            ),
        );

        $result = await $user->teamMates()->first();
        self::assertEquals(
            (await $mate1->refresh())->getAttributes(),
            $result?->getAttributes(),
        );
        $result = await $user->teamMates()
            ->getQuery()
            ->where(#name, 'Jack')
            ->first();
        self::assertEquals(
            (await $mate2->refresh())->getAttributes(),
            $result?->getAttributes(),
        );
    }

    public async function testHasSelf(): Awaitable<void> {
        $db = await self::database();
        $user = await Models\DbtHmtUser::create(shape('name' => 'A'), $db);
        $team = await Models\DbtHmtTeam::create(
            shape('owner_id' => $user->id),
            $db,
        );
        await Models\DbtHmtUser::create(
            shape('name' => 'B', 'team_id' => $team->id),
            $db,
        );

        $users = await Models\DbtHmtUser::query($db)->has(#teamMates)->get();

        self::assertCount(1, $users);
    }

    public async function testHasSelfCustomOwnerKey(): Awaitable<void> {
        $db = await self::database();
        $user = await Models\DbtHmtUser::create(
            shape('slug' => 'owner', 'name' => 'A'),
            $db,
        );
        $team = await Models\DbtHmtTeam::create(
            shape('owner_slug' => $user->slug),
            $db,
        );
        await Models\DbtHmtUser::create(
            shape('name' => 'B', 'team_id' => $team->id),
            $db,
        );

        $users = await Models\DbtHmtUser::query($db)
            ->has(#teamMatesBySlug)
            ->get();

        self::assertCount(1, $users);
    }

    public async function testCloneKeepsTheRelationQuery(): Awaitable<void> {
        $db = await self::database();
        $team = await Models\DbtHmtTeam::create(shape(), $db);
        await Models\DbtHmtUser::create(shape('name' => 'A'), $db);
        $user = await Models\DbtHmtUser::create(
            shape('name' => 'B', 'team_id' => $team->id),
            $db,
        );
        $article = await Models\DbtHmtArticle::create(
            shape('user_id' => $user->id, 'title' => 'T'),
            $db,
        );

        self::assertEquals(
            vec[$article->id],
            self::ids(await (clone $team->articles()->getQuery())->get()),
        );
    }

    public async function testHasSameParentAndThroughParentTable(
    ): Awaitable<void> {
        $db = await self::database();
        await Models\DbtHmtCategory::create(shape(), $db);
        await Models\DbtHmtCategory::create(shape(), $db);
        await Models\DbtHmtCategory::create(shape('parent_id' => 1), $db);
        await (
            await Models\DbtHmtCategory::create(shape('parent_id' => 2), $db)
        )
            ->delete();
        await Models\DbtHmtProduct::create(shape('category_id' => 3), $db);
        await Models\DbtHmtProduct::create(shape('category_id' => 4), $db);

        $categories = await Models\DbtHmtCategory::query($db)
            ->has(#subProducts)
            ->get();

        self::assertEquals(vec[1], self::ids($categories));
    }

    public async function testFirstOrNewOnMissingRecord(): Awaitable<void> {
        $db = await self::database();
        $taylor = await Models\DbtHmtUser::create(
            shape('name' => 'Taylor', 'slug' => 'taylor'),
            $db,
        );
        $team = await Models\DbtHmtTeam::create(
            shape('owner_id' => $taylor->id),
            $db,
        );

        $user1 = await $taylor->teamMates()->firstOrNew(
            shape('slug' => 'tony'),
            shape('name' => 'Tony', 'team_id' => $team->id),
        );

        self::assertFalse($user1->exists);
        self::assertEquals($team->id, $user1->team_id);
        self::assertSame('tony', $user1->slug);
        self::assertSame('Tony', $user1->name);
    }

    public async function testFirstOrNewWhenRecordExists(): Awaitable<void> {
        $db = await self::database();
        $taylor = await Models\DbtHmtUser::create(
            shape('name' => 'Taylor', 'slug' => 'taylor'),
            $db,
        );
        $team = await Models\DbtHmtTeam::create(
            shape('owner_id' => $taylor->id),
            $db,
        );
        $existingTony = await $team->members()
            ->create(shape('name' => 'Tony Messias', 'slug' => 'tony'));

        $newTony = await $taylor->teamMates()->firstOrNew(
            shape('slug' => 'tony'),
            shape('name' => 'Tony', 'team_id' => $team->id),
        );

        self::assertTrue($newTony->exists);
        self::assertEquals($team->id, $newTony->team_id);
        self::assertSame('tony', $newTony->slug);
        self::assertSame('Tony Messias', $newTony->name);
        self::assertTrue($existingTony->is($newTony));
        self::assertSame('tony', (await $existingTony->refresh())->slug);
        self::assertSame('Tony Messias', $existingTony->name);
    }

    public async function testFirstOrCreateWhenModelDoesntExist(
    ): Awaitable<void> {
        $db = await self::database();
        $owner =
            await Models\DbtHmtUser::create(shape('name' => 'Taylor'), $db);
        await Models\DbtHmtTeam::create(shape('owner_id' => $owner->id), $db);

        $mate = await $owner->teamMates()
            ->firstOrCreate(shape('slug' => 'adam'), shape('name' => 'Adam'));

        self::assertTrue($mate->wasRecentlyCreated);
        self::assertNull($mate->team_id);
        self::assertSame('Adam', $mate->name);
        self::assertSame('adam', $mate->slug);
    }

    public async function testFirstOrCreateWhenModelExists(): Awaitable<void> {
        $db = await self::database();
        $owner =
            await Models\DbtHmtUser::create(shape('name' => 'Taylor'), $db);
        $team = await Models\DbtHmtTeam::create(
            shape('owner_id' => $owner->id),
            $db,
        );
        await $team->members()
            ->create(shape('slug' => 'adam', 'name' => 'Adam Wathan'));

        $mate = await $owner->teamMates()
            ->firstOrCreate(shape('slug' => 'adam'), shape('name' => 'Adam'));

        self::assertFalse($mate->wasRecentlyCreated);
        self::assertNotNull($mate->team_id);
        self::assertTrue($team->is(await $mate->team()->getResults()));
        self::assertSame('Adam Wathan', $mate->name);
        self::assertSame('adam', $mate->slug);
    }

    public async function testFirstOrCreateWithColumnThatAlsoExistsOnIntermediateTable(
    ): Awaitable<void> {
        $db = await self::database();
        $team = await Models\DbtHmtTeam::create(shape(), $db);
        $user = await $team->members()
            ->create(shape('name' => 'Taylor', 'slug' => 'taylor'));
        $article = await Models\DbtHmtArticle::create(
            shape(
                'user_id' => $user->id,
                'title' => 'Laravel',
                'slug' => 'laravel',
            ),
            $db,
        );

        self::assertTrue(
            $article->is(
                await $team->articles()->firstOrNew(shape('slug' => 'laravel')),
            ),
        );
        self::assertTrue(
            $article->is(
                await $team->articles()
                    ->firstOrCreate(shape('slug' => 'laravel')),
            ),
        );
        $updated = await $team->articles()
            ->updateOrCreate(shape('slug' => 'laravel'), shape('views' => 5));
        self::assertTrue($article->is($updated));
        self::assertEquals(5, (await $article->fresh())?->views);

        $created = await $team->articles()->firstOrCreate(
            shape('slug' => 'eloquent'),
            shape('user_id' => $user->id, 'title' => 'Eloquent'),
        );
        self::assertTrue($created->wasRecentlyCreated);
        self::assertSame('eloquent', (await $created->fresh())?->slug);
    }

    public async function testFirstOrCreateRegressionIssue(): Awaitable<void> {
        $db = await self::database();
        $team1 = await Models\DbtHmtTeam::create(shape(), $db);
        $team2 = await Models\DbtHmtTeam::create(shape(), $db);
        $jane = await $team2->members()
            ->create(shape('name' => 'Jane', 'slug' => 'jane'));
        $john = await $team1->members()
            ->create(shape('name' => 'John', 'slug' => 'john'));
        $taylor =
            await Models\DbtHmtUser::create(shape('name' => 'Taylor'), $db);
        await $team1->update(shape('owner_id' => $taylor->id));

        $newJohn = await $taylor->teamMates()
            ->firstOrCreate(
                shape('slug' => 'john'),
                shape('name' => 'John Doe'),
            );

        self::assertFalse($newJohn->wasRecentlyCreated);
        self::assertTrue($john->is($newJohn));
        self::assertSame('john', (await $newJohn->refresh())->slug);
        self::assertSame('John', $newJohn->name);
        self::assertSame('john', (await $john->refresh())->slug);
        self::assertSame('John', $john->name);
        self::assertSame('jane', (await $jane->refresh())->slug);
        self::assertSame('Jane', $jane->name);
    }

    public async function testCreateOrFirstWhenRecordDoesntExist(
    ): Awaitable<void> {
        $db = await self::database();
        $team = await Models\DbtHmtTeam::create(shape(), $db);
        $tony = await $team->members()->create(shape('name' => 'Tony'));

        $article = await $team->articles()->createOrFirst(
            shape('title' => 'Laravel Forever'),
            shape('user_id' => $tony->id),
        );

        self::assertTrue($article->wasRecentlyCreated);
        self::assertSame('Laravel Forever', $article->title);
        self::assertTrue($tony->is(await $article->user()->getResults()));
    }

    public async function testCreateOrFirstWhenRecordExists(): Awaitable<void> {
        $db = await self::database();
        $team = await Models\DbtHmtTeam::create(shape(), $db);
        $taylor = await $team->members()->create(shape('name' => 'Taylor'));
        $tony = await $team->members()->create(shape('name' => 'Tony'));
        $existingArticle = await $taylor->articles()
            ->create(shape('title' => 'Laravel Forever'));

        $newArticle = await $team->articles()->createOrFirst(
            shape('title' => 'Laravel Forever'),
            shape('user_id' => $tony->id),
        );

        self::assertFalse($newArticle->wasRecentlyCreated);
        self::assertSame('Laravel Forever', $newArticle->title);
        self::assertTrue($taylor->is(await $newArticle->user()->getResults()));
        self::assertTrue($existingArticle->is($newArticle));
    }

    public async function testCreateOrFirstWhenRecordExistsInTransaction(
    ): Awaitable<void> {
        $db = await self::database();
        $team = await Models\DbtHmtTeam::create(shape(), $db);
        $taylor = await $team->members()->create(shape('name' => 'Taylor'));
        $tony = await $team->members()->create(shape('name' => 'Tony'));
        $existingArticle = await $taylor->articles()
            ->create(shape('title' => 'Laravel Forever'));

        $newArticle = await $db->transaction(
            async $_ ==> await $team->articles()->createOrFirst(
                shape('title' => 'Laravel Forever'),
                shape('user_id' => $tony->id),
            ),
        );

        self::assertFalse($newArticle->wasRecentlyCreated);
        self::assertSame('Laravel Forever', $newArticle->title);
        self::assertTrue($taylor->is(await $newArticle->user()->getResults()));
        self::assertTrue($existingArticle->is($newArticle));
    }

    public async function testCreateOrFirstRegressionIssue(): Awaitable<void> {
        $db = await self::database();
        $team1 = await Models\DbtHmtTeam::create(shape(), $db);
        $taylor = await $team1->members()->create(shape('name' => 'Taylor'));
        $tony = await $team1->members()->create(shape('name' => 'Tony'));
        $existingTonyArticle = await $tony->articles()
            ->create(shape('title' => 'The New createOrFirst Method'));
        $existingTaylorArticle = await $taylor->articles()
            ->create(shape('title' => 'Laravel Forever'));

        $newArticle = await $team1->articles()->createOrFirst(
            shape('title' => 'Laravel Forever'),
            shape('user_id' => $tony->id),
        );

        self::assertFalse($newArticle->wasRecentlyCreated);
        self::assertTrue($existingTaylorArticle->is($newArticle));
        self::assertSame(
            'Laravel Forever',
            (await $newArticle->refresh())->title,
        );
        self::assertTrue($taylor->is(await $newArticle->user()->getResults()));
        self::assertSame(
            'Laravel Forever',
            (await $existingTaylorArticle->refresh())->title,
        );
        self::assertSame(
            'The New createOrFirst Method',
            (await $existingTonyArticle->refresh())->title,
        );
        self::assertTrue(
            $tony->is(await $existingTonyArticle->user()->getResults()),
        );
    }

    public async function testUpdateOrCreateAffectingWrongModelsRegression(
    ): Awaitable<void> {
        $db = await self::database();
        $team1 = await Models\DbtHmtTeam::create(shape(), $db);
        $team2 = await Models\DbtHmtTeam::create(shape(), $db);
        $jane = await Models\DbtHmtUser::create(
            shape(
                'name' => 'Jane',
                'slug' => 'jane-slug',
                'team_id' => $team2->id,
            ),
            $db,
        );
        $john = await Models\DbtHmtUser::create(
            shape(
                'name' => 'John',
                'slug' => 'john-slug',
                'team_id' => $team1->id,
            ),
            $db,
        );
        $taylor =
            await Models\DbtHmtUser::create(shape('name' => 'Taylor'), $db);
        await $team1->update(shape('owner_id' => $taylor->id));
        self::assertSame(2, $john->id);
        self::assertSame(1, $jane->id);

        await $taylor->teamMates()
            ->updateOrCreate(
                shape('name' => 'John'),
                shape('slug' => 'john-doe'),
            );

        self::assertSame('john-doe', (await $john->fresh())?->slug);
        self::assertSame('jane-slug', (await $jane->fresh())?->slug);
    }

    public async function testIncrementOrCreateIncrementsTheRelatedModel(
    ): Awaitable<void> {
        $db = await self::database();
        $team = await Models\DbtHmtTeam::create(shape(), $db);
        $jane = await Models\DbtHmtUser::create(shape('name' => 'Jane'), $db);
        $john = await Models\DbtHmtUser::create(
            shape('name' => 'John', 'team_id' => $team->id),
            $db,
        );
        $johnsArticle = await Models\DbtHmtArticle::create(
            shape('user_id' => $john->id, 'title' => 'foo'),
            $db,
        );
        $janesArticle = await Models\DbtHmtArticle::create(
            shape('user_id' => $jane->id, 'title' => 'bar'),
            $db,
        );

        $article = await $team->articles()
            ->incrementOrCreate(shape('title' => 'foo'), #views);

        self::assertTrue($article->is($johnsArticle));
        self::assertEquals(1, (await $johnsArticle->fresh())?->views);
        self::assertEquals(0, (await $janesArticle->fresh())?->views);
    }

    public async function testRestoreWithSoftDeletingThroughParent(
    ): Awaitable<void> {
        $db = await self::database();
        $category = await Models\DbtHmtCategory::create(shape(), $db);
        await Models\DbtHmtCategory::create(
            shape('parent_id' => $category->id),
            $db,
        );
        $product =
            await Models\DbtHmtProduct::create(shape('category_id' => 2), $db);

        await $category->subProducts()->getQuery()->delete();
        self::assertTrue(
            (
                await Models\DbtHmtProduct::query($db)->withTrashed()
                    ->findOrFail($product->id)
            )->trashed(),
        );

        await (clone $category->subProducts()->getQuery())
            ->onlyTrashed()
            ->restore();
        self::assertFalse(
            (
                await Models\DbtHmtProduct::query($db)->withTrashed()
                    ->findOrFail($product->id)
            )->trashed(),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_has_many_through_test(
): Awaitable<void> {
    await (new EloquentHasManyThroughTest())->run();
}
