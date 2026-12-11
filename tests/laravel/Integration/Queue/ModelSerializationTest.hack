namespace Hacklar\Test\Laravel\Integration\Queue;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Database\ModelIdentifier;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\Collection;
use function Hacklar\Test\Laravel\Database\eloquent_database;

/**
 * Port of parts of laravel/framework
 * tests/Integration/Queue/ModelSerializationTest.php.
 *
 * Hack-forced differences:
 * - HHVM's serialize() never calls __serialize()/__unserialize(), so the
 *   job stores its model with getSerializedPropertyValue() and restores it
 *   with getRestoredPropertyValue() and the model's generated jobModel(),
 *   where Laravel serializes the job object.
 * - The users are the fixture RelUser, with its posts, on an in-memory
 *   SQLite database behind Model's connection resolver.
 * - Restored collections are vecs of models.
 * - getQueryForModelRestoration() takes the model and the keys and returns
 *   its typed Builder; the generated jobModel() restores through the
 *   model's newQueryForRestoration(), so the hook is exercised directly.
 *
 * Left out:
 * - The multi-connection, morph map, custom collection, typed property and
 *   WithoutRelations cases: they depend on serializing the job object.
 * - testItCanRunModelBootsAndTraitInitializations: models boot when the
 *   generated jobModel() constructs them.
 *
 * Left out by name:
 * - Multi-connection, morph map, custom collection, typed property,
 *   queueable identifier and WithoutRelations cases, which depend on
 *   serializing the job object: testItSerializeUserOnDifferentConnection,
 *   testItFailsIfModelsOnMultiConnections,
 *   testItSerializesACollectionUsingQueueableIdentifiers,
 *   testItCanUnserializeCustomCollection, testItSerializesTypedProperties,
 *   test_model_serialization_structure,
 *   test_it_respects_without_relations_attribute,
 *   test_it_respects_without_relations_attribute_applied_to_class,
 *   test_it_respects_without_relations_attribute_applied_to_parent_class,
 *   test_serialization_types_empty_custom_eloquent_collection,
 *   test_it_users_morphmap_for_serialization,
 *   test_it_users_morphmap_for_serialization_of_collection.
 * - testItSerializesACollectionInCorrectOrder: covered by
 *   testItCanUnserializeACollectionInCorrectOrderAndHandleDeletedModels.
 * - testItReloadsRelationshipsOnlyOnce: it counts load() calls through a
 *   model subclass override.
 * - Nested, pivot and collection relation reloading, which need nested and
 *   pivot relation fixtures beyond RelUser's posts:
 *   testItReloadsNestedRelationships, testItReloadsRelationshipsForCollections,
 *   testItReloadsNestedRelationshipsForCollections,
 *   testItCanUnserializeNestedRelationshipsWithoutPivot.
 */
final class ModelSerializationTest extends TestCase {
    public async function testItSerializeUserOnDefaultConnection(
    ): Awaitable<void> {
        $db = await self::seed();
        $job = new ModelSerializationJob();
        $user = await Models\RelUser::query($db)->where(#id, 1)->firstOrFail();

        $stored = $job->store($user);
        self::assertTrue($stored is ModelIdentifier);
        $restored = await $job->restore($stored, Models\RelUser::jobModel());
        self::assertTrue($restored is Models\RelUser);
        self::assertSame(
            'mohamed@laravel.com',
            ($restored as Models\RelUser)->email,
        );
        self::assertNull($restored->getConnectionName());

        $users = new Collection(
            await Models\RelUser::query($db)->orderBy(#id)->get(),
        );
        $restored = await $job->restore(
            $job->store($users),
            Models\RelUser::jobModel(),
        );
        self::assertSame(
            vec['mohamed@laravel.com', 'taylor@laravel.com'],
            Vec\map(
                $restored as vec<_>,
                $user ==> ($user as Models\RelUser)->email,
            ),
        );
    }

    public async function testItReloadsRelationships(): Awaitable<void> {
        $db = await self::seed();
        $job = new ModelSerializationJob();
        $user = await Models\RelUser::query($db)
            ->with(#posts)
            ->where(#id, 1)
            ->firstOrFail();

        $stored = $job->store($user);
        self::assertSame(vec['posts'], ($stored as ModelIdentifier)->relations);
        $restored = await $job->restoreUser($stored);
        self::assertTrue($restored->relationLoaded(#posts));
        self::assertCount(2, $restored->getRelation(#posts));

        $withoutRelations = $job->store($user, false);
        self::assertSame(
            vec[],
            ($withoutRelations as ModelIdentifier)->relations,
        );
    }

    public async function testItSerializesAnEmptyCollection(): Awaitable<void> {
        await self::seed();
        $job = new ModelSerializationJob();
        $stored = $job->store(new Collection<Models\RelUser>());
        self::assertSame(vec[], ($stored as ModelIdentifier)->id);
        self::assertSame(
            vec[],
            await $job->restore($stored, Models\RelUser::jobModel()),
        );
    }

    public async function testItCanUnserializeACollectionInCorrectOrderAndHandleDeletedModels(
    ): Awaitable<void> {
        $db = await self::seed();
        await Models\RelUser::create(
            shape(
                'id' => 3,
                'email' => 'third@laravel.com',
                'country_id' => 0,
                'position_id' => 0,
            ),
            $db,
        );
        $job = new ModelSerializationJob();
        $stored = $job->store(new Collection(
            await Models\RelUser::query($db)->orderByDesc(#id)->get(),
        ));
        await (await Models\RelUser::query($db)->findOrFail(2))->delete();

        $restored = await $job->restore($stored, Models\RelUser::jobModel());
        self::assertSame(
            vec[3, 1],
            Vec\map(
                $restored as vec<_>,
                $user ==> ($user as Models\RelUser)->id,
            ),
        );
    }

    public async function testOtherValuesAreStoredAsTheyAre(): Awaitable<void> {
        $job = new ModelSerializationJob();
        self::assertSame('plain', $job->store('plain'));
        self::assertSame(
            'plain',
            await $job->restore('plain', Models\RelUser::jobModel()),
        );
    }

    public async function testRestorationQueryConstrainsTheKeysWithoutScopes(
    ): Awaitable<void> {
        $db = await self::seed();
        $job = new ModelSerializationJob();
        $model = new Models\RelUser($db);

        $users = await $job->restorationQuery($model, vec[2, 1])
            ->orderBy(#id)
            ->get();
        self::assertSame(vec[1, 2], Vec\map($users, $user ==> $user->id));

        $user = await $job->restorationQuery($model, 2)->first();
        self::assertSame('taylor@laravel.com', $user?->email);

        self::assertSame(
            vec[],
            await $job->restorationQuery($model, vec[])->get(),
        );
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await eloquent_database();
        foreach (
            vec[
                tuple(1, 'mohamed@laravel.com'),
                tuple(2, 'taylor@laravel.com'),
            ] as list($id, $email)
        )
            await Models\RelUser::create(
                shape(
                    'id' => $id,
                    'email' => $email,
                    'country_id' => 0,
                    'position_id' => 0,
                ),
                $db,
            );
        foreach (vec[1, 2] as $id)
            await Models\RelPost::create(
                shape('id' => $id, 'user_id' => 1, 'title' => 'Post '.$id),
                $db,
            );
        return $db;
    }
}

final class ModelSerializationJob {
    use \Illuminate\Queue\SerializesModels;

    public function store(mixed $value, bool $withRelations = true): mixed {
        return $this->getSerializedPropertyValue($value, $withRelations);
    }

    public function restore<TModel as nonnull, TKey as nonnull>(
        mixed $value,
        \Hacklar\JobModel<TModel, TKey> $model,
    ): Awaitable<mixed> {
        return $this->getRestoredPropertyValue($value, $model);
    }

    public function restorationQuery<
        TFields,
        TInsert,
        TUpdate,
        TModel,
        TRelations,
    >(
        \Illuminate\Database\Eloquent\Model<
            TFields,
            TInsert,
            TUpdate,
            TModel,
            TRelations,
        > $model,
        \Illuminate\Database\Eloquent\RestorationKeys<\HackCompat\Scalar> $ids,
    ): \Illuminate\Database\Eloquent\Builder<TFields, TModel, TRelations> {
        return $this->getQueryForModelRestoration($model, $ids);
    }

    public function restoreUser(
        ModelIdentifier $value,
    ): Awaitable<Models\RelUser> {
        return $this->restoreModel($value, Models\RelUser::jobModel());
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_model_serialization_test(
): Awaitable<void> {
    await (new ModelSerializationTest())->run();
}
