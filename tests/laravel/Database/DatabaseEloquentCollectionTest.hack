namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\{Collection, ModelNotFoundException};

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentCollectionTest.php.
 *
 * Hack-forced differences:
 * - The models are the generated RelUser and RelPost fixtures on an
 *   in-memory SQLite database, where Laravel uses mocks and stub models.
 * - find() takes one key or model; Laravel's array of keys is only().
 * - contains() with a callback is Support\Collection's some(), since a
 *   typed callback cannot share contains()'s mixed argument.
 * - load() and loadMissing() take typed relation labels.
 * - map(), mapWithKeys() and merge() are Support\Collection's, typed over
 *   the result, so the cases asserting a base collection for non-models
 *   are covered by the type.
 *
 * Left out:
 * - testFindOrFailFindsManyModelsById(ArrayableIds) and
 *   testFindMethodFindsManyModelsById: only() covers several keys.
 * - testLoadMissingWithoutRelationsDoesNotBuildAQuery: it asserts on a
 *   mocked query.
 * - toQuery(), loadExists() and the other aggregate loaders need TModel to
 *   be a Model, through a where constraint; testLoadExistsShouldCastBool
 *   checks the typed exists projection.
 * - testCollectionDuplicatesWithKey, testWithNonScalarKey, testPluck,
 *   testMultiply and testNonModelRelatedMethods: Support\Collection
 *   behaviour covered by its own tests.
 * - testQueueableRelationshipsIgnoreCollectionKeys: collections of models
 *   are lists.
 */
final class DatabaseEloquentCollectionTest extends TestCase {
    public async function testAddingItemsToCollection(): Awaitable<void> {
        $db = await relation_database();
        $collection = new Collection(vec[self::user($db, 1)]);
        $collection->push(self::user($db, 2));
        self::assertSame(vec[1, 2], $collection->modelKeys());
    }

    public async function testContainsIndicatesIfModelInArray(
    ): Awaitable<void> {
        $db = await relation_database();
        $one = self::user($db, 1);
        $two = self::user($db, 2);
        $collection = new Collection(vec[$one, $two]);
        self::assertTrue($collection->contains($one));
        self::assertTrue($collection->contains(self::user($db, 2)));
        self::assertFalse($collection->contains(self::user($db, 3)));
        self::assertFalse($collection->doesntContain($one));
    }

    public async function testContainsIndicatesIfDifferentModelInArray(
    ): Awaitable<void> {
        $db = await relation_database();
        $collection = new Collection(vec[self::user($db, 1)]);
        $post = new Models\RelPost($db);
        $post->id = 1;
        self::assertFalse($collection->contains($post));
    }

    public async function testContainsIndicatesIfKeyedModelInArray(
    ): Awaitable<void> {
        $db = await relation_database();
        $collection =
            new Collection(vec[self::user($db, 1), self::user($db, 2)]);
        self::assertTrue($collection->contains(1));
        self::assertTrue($collection->contains('2'));
        self::assertFalse($collection->contains(3));
    }

    public async function testContainsClosureIndicatesIfModelInArray(
    ): Awaitable<void> {
        $db = await relation_database();
        $collection =
            new Collection(vec[self::user($db, 1), self::user($db, 2)]);
        self::assertTrue($collection->some(($model, $_) ==> $model->id === 2));
        self::assertFalse($collection->some(($model, $_) ==> $model->id === 5));
    }

    public async function testFindMethodFindsModelById(): Awaitable<void> {
        $db = await relation_database();
        $one = self::user($db, 1);
        $collection = new Collection(vec[$one]);
        self::assertSame($one, $collection->find(1));
        self::assertSame($one, $collection->find($one));
        self::assertNull($collection->find(2));
        $default = self::user($db, 9);
        self::assertSame($default, $collection->find(2, $default));
    }

    public async function testFindOrFailFindsModelById(): Awaitable<void> {
        $db = await relation_database();
        $one = self::user($db, 1);
        $collection = new Collection(vec[$one]);
        self::assertSame($one, $collection->findOrFail(1));
        self::assertSame($one, $collection->findOrFail($one));
    }

    public async function testFindOrFailThrowsExceptionWithMessageWhenOtherModelsArePresent(
    ): Awaitable<void> {
        $db = await relation_database();
        $collection = new Collection(vec[self::user($db, 1)]);
        self::assertThrows(
            ModelNotFoundException::class,
            () ==> $collection->findOrFail(2),
            'No query results for model [App\\Models\\RelUser] 2',
        );
    }

    public function testFindOrFailThrowsExceptionWithoutMessageWhenOtherModelsAreNotPresent(
    ): void {
        $collection = new Collection<Models\RelUser>();
        self::assertThrows(
            ModelNotFoundException::class,
            () ==> $collection->findOrFail(1),
            '',
        );
    }

    public async function testLoadMethodEagerLoadsGivenRelationships(
    ): Awaitable<void> {
        $db = await relation_database();
        $user = await Models\RelUser::create(
            shape(
                'id' => 1,
                'email' => 'a@example.com',
                'country_id' => 0,
                'position_id' => 0,
            ),
            $db,
        );
        await $user->posts()->create(shape('id' => 1, 'title' => 'One'));
        $collection = new Collection(vec[
            (await Models\RelUser::find(1, $db)) as nonnull,
        ]);
        await $collection->load(Models\RelUserRelations::posts);
        $loaded = $collection->offsetGet(0);
        self::assertTrue(
            $loaded->relationLoaded(Models\RelUserRelations::posts),
        );
        self::assertCount(
            1,
            $loaded->getRelation(Models\RelUserRelations::posts),
        );
        await $collection->loadMissing(Models\RelUserRelations::posts);
        self::assertSame(vec['posts'], $collection->getQueueableRelations());
    }

    public async function testCollectionDictionaryReturnsModelKeys(
    ): Awaitable<void> {
        $db = await relation_database();
        $one = self::user($db, 1);
        $two = self::user($db, 2);
        $collection = new Collection(vec[$one, $two]);
        self::assertSame(
            dict[1 => $one, 2 => $two],
            $collection->getDictionary(),
        );
    }

    public async function testCollectionDiffsWithGivenCollection(
    ): Awaitable<void> {
        $db = await relation_database();
        $one = self::user($db, 1);
        $two = self::user($db, 2);
        $three = self::user($db, 3);
        $c1 = new Collection(vec[$one, $two, $three]);
        $c2 = new Collection(vec[$two, $three]);
        self::assertSame(vec[1], $c1->diff($c2)->modelKeys());
    }

    public async function testCollectionReturnsDuplicateBasedOnlyOnKeys(
    ): Awaitable<void> {
        $db = await relation_database();
        $c = new Collection(vec[
            self::user($db, 1),
            self::user($db, 2),
            self::user($db, 1),
        ]);
        self::assertSame(vec[1, 2], $c->unique()->modelKeys());
    }

    public async function testCollectionIntersectWithNull(): Awaitable<void> {
        $db = await relation_database();
        $c = new Collection(vec[self::user($db, 1)]);
        self::assertSame(vec[], $c->intersect(vec[])->modelKeys());
    }

    public async function testCollectionIntersectsWithGivenCollection(
    ): Awaitable<void> {
        $db = await relation_database();
        $one = self::user($db, 1);
        $two = self::user($db, 2);
        $three = self::user($db, 3);
        $c1 = new Collection(vec[$one, $two]);
        $c2 = new Collection(vec[$one, $three]);
        self::assertSame(vec[1], $c1->intersect($c2)->modelKeys());
    }

    public async function testOnlyReturnsCollectionWithGivenModelKeys(
    ): Awaitable<void> {
        $db = await relation_database();
        $c = new Collection(vec[
            self::user($db, 1),
            self::user($db, 2),
            self::user($db, 3),
        ]);
        self::assertSame(vec[1], $c->only(vec[1])->modelKeys());
        self::assertSame(vec[2, 3], $c->only(vec[2, 3])->modelKeys());
    }

    public async function testExceptReturnsCollectionWithoutGivenModelKeys(
    ): Awaitable<void> {
        $db = await relation_database();
        $c = new Collection(vec[
            self::user($db, 1),
            self::user($db, 2),
            self::user($db, 3),
        ]);
        self::assertSame(vec[2, 3], $c->except(vec[1])->modelKeys());
        self::assertSame(vec[3], $c->except(vec[1, 2])->modelKeys());
    }

    public async function testMakeHiddenAddsHiddenOnEntireCollection(
    ): Awaitable<void> {
        $db = await relation_database();
        $c = new Collection(vec[self::user($db, 1)]);
        $c->makeHidden(vec['email']);
        self::assertContains('email', $c->offsetGet(0)->getHidden());
        $c->makeVisible('email');
        self::assertNotContains('email', $c->offsetGet(0)->getHidden());
    }

    public async function testMergeHiddenAddsHiddenOnEntireCollection(
    ): Awaitable<void> {
        $db = await relation_database();
        $c = new Collection(vec[self::user($db, 1)]);
        $c->setHidden(vec['id'])->mergeHidden(vec['email']);
        self::assertSame(vec['id', 'email'], $c->offsetGet(0)->getHidden());
        $c->setHidden(vec['email']);
        self::assertSame(vec['email'], $c->offsetGet(0)->getHidden());
    }

    public async function testSetVisibleReplacesVisibleOnEntireCollection(
    ): Awaitable<void> {
        $db = await relation_database();
        $c = new Collection(vec[self::user($db, 1)]);
        $c->setVisible(vec['id'])->mergeVisible(vec['email']);
        self::assertSame(vec['id', 'email'], $c->offsetGet(0)->getVisible());
        self::assertSame(
            vec['id', 'email'],
            \HH\Lib\Vec\keys($c->offsetGet(0)->toArray()),
        );
    }

    public async function testSetAppendsSetsAppendedPropertiesOnEntireCollection(
    ): Awaitable<void> {
        $db = await relation_database();
        $c = new Collection(vec[self::user($db, 1)]);
        $c->setAppends(vec['test']);
        self::assertTrue($c->offsetGet(0)->hasAppended('test'));
        $c->withoutAppends()->append('other');
        self::assertFalse($c->offsetGet(0)->hasAppended('test'));
        self::assertTrue($c->offsetGet(0)->hasAppended('other'));
    }

    public async function testQueueableCollectionImplementation(
    ): Awaitable<void> {
        $db = await relation_database();
        $c = new Collection(vec[self::user($db, 1), self::user($db, 2)]);
        self::assertSame('App\\Models\\RelUser', $c->getQueueableClass());
        self::assertSame(vec[1, 2], $c->getQueueableIds());
    }

    public async function testQueueableCollectionImplementationThrowsExceptionOnMultipleModelTypes(
    ): Awaitable<void> {
        $db = await relation_database();
        $post = new Models\RelPost($db);
        $post->id = 1;
        $c = new Collection<\HackCompat\Database\EloquentModel>(
            vec[self::user($db, 1), $post],
        );
        self::assertThrows(
            \LogicException::class,
            () ==> $c->getQueueableClass(),
            'Queueing collections with multiple model types is not supported.',
        );
    }

    public async function testEmptyCollectionStayEmptyOnFresh(
    ): Awaitable<void> {
        $c = new Collection<Models\RelUser>();
        self::assertCount(0, await $c->fresh());
    }

    public function testConvertingEmptyCollectionToQueryThrowsException(
    ): void {
        $c = new Collection<Models\RelUser>();
        self::assertThrows(\LogicException::class, () ==> $c->toQuery());
    }

    public async function testCanConvertCollectionOfModelsToEloquentQueryBuilder(
    ): Awaitable<void> {
        $db = await relation_database();
        $one = self::user($db, 1);
        $two = self::user($db, 2);
        $three = self::user($db, 3);
        await $one->save();
        await $two->save();
        await $three->save();
        $query = (new Collection(vec[$one, $three]))->toQuery();
        self::assertSame(
            vec[1, 3],
            Vec\sort(Vec\map(await $query->get(), $user ==> $user->id)),
        );
    }

    public async function testLoadExistsShouldCastBool(): Awaitable<void> {
        $db = await relation_database();
        $users = vec[self::user($db, 1), self::user($db, 2)];
        foreach ($users as $user)
            await $user->save();
        await Models\RelPost::create(
            shape('id' => 1, 'user_id' => 1, 'title' => 'Post'),
            $db,
        );
        $collection = new Collection($users);
        await $collection->loadExists(Models\RelUserRelations::posts);
        self::assertSame(
            vec[true, false],
            Vec\map($users, $user ==> idx($user->toArray(), 'posts_exists')),
        );
        await $collection->loadCount(Models\RelUserRelations::posts);
        self::assertSame(
            vec[1, 0],
            Vec\map($users, $user ==> idx($user->toArray(), 'posts_count')),
        );
    }

    public async function testGetDictionaryKeyAndQueueableModelClass(
    ): Awaitable<void> {
        $db = await relation_database();
        $c = new KeyProbeCollection(vec[self::user($db, 1)]);
        self::assertSame(1, $c->dictionaryKey(1));
        self::assertSame('1.5', $c->dictionaryKey(1.5));
        self::assertSame(
            'App\\Models\\RelUser',
            $c->modelClass(self::user($db, 2)),
        );
    }

    private static function user(Connection $db, int $id): Models\RelUser {
        return new Models\RelUser($db, shape(
            'id' => $id,
            'email' => 'user'.$id.'@example.com',
            'country_id' => 0,
            'position_id' => 0,
        ));
    }
}

final class KeyProbeCollection extends Collection<Models\RelUser> {
    public function dictionaryKey(mixed $key): arraykey {
        return $this->getDictionaryKey($key);
    }

    public function modelClass(Models\RelUser $model): string {
        return $this->getQueueableModelClass($model);
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_collection_test(): Awaitable<void> {
    await (new DatabaseEloquentCollectionTest())->run();
}
