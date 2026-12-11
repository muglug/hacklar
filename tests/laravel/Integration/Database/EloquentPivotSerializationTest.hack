namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentPivotSerializationTest.php.
 *
 * The models are the generated DbtPvt* fixtures: collaborators uses the
 * DbtPvtCollaborator custom pivot and tags the DbtPvtTaggable morph pivot.
 * HHVM's serialize() never calls __serialize(), so where upstream
 * serializes a class using SerializesModels, the pivots are stored and
 * restored with their generated jobModel() (the queued identifier
 * SerializesModels writes), which restores a pivot by its composite key.
 * Related models are not hydrated with a pivot attribute, so the pivots
 * are the relation's newExistingPivot() of its pivot rows.
 */
final class EloquentPivotSerializationTest extends TestCase {
    public async function testPivotCanBeSerializedAndRestored(
    ): Awaitable<void> {
        $db = await pivot_database();
        $user = await pivot_user($db, 'taylor@laravel.com');
        $project = await pivot_project($db, 'Test Project');
        await $project->collaborators()->attach($db, keyset[$user->id]);

        $relation = $project->collaborators();
        $pivot = $relation->newExistingPivot(
            (await $relation->newPivotQuery()->get($db))[0],
        );
        $model = Models\DbtPvtCollaborator::jobModel();
        $restored = await $model->decode($db, $model->encode($pivot));

        self::assertEquals($pivot->user_id, $restored->user_id);
        self::assertEquals($pivot->project_id, $restored->project_id);
        self::assertTrue(await $restored->save());
    }

    public async function testMorphPivotCanBeSerializedAndRestored(
    ): Awaitable<void> {
        $db = await pivot_database();
        $project = await pivot_project($db, 'Test Project');
        $tag = await Models\DbtPvtTag::create(shape('name' => 'Test Tag'), $db);
        await $project->tags()->attach($db, keyset[$tag->id]);

        $relation = $project->tags();
        $pivot = $relation->newExistingPivot(
            (await $relation->newPivotQuery()->get($db))[0],
        );
        $model = Models\DbtPvtTaggable::jobModel();
        $restored = await $model->decode($db, $model->encode($pivot));

        self::assertEquals($pivot->tag_id, $restored->tag_id);
        self::assertEquals($pivot->taggable_id, $restored->taggable_id);
        self::assertEquals('project', $restored->taggable_type);
        self::assertEquals($pivot->taggable_type, $restored->taggable_type);
        self::assertTrue(await $restored->save());
    }

    public async function testCollectionOfPivotsCanBeSerializedAndRestored(
    ): Awaitable<void> {
        $db = await pivot_database();
        $user = await pivot_user($db, 'taylor@laravel.com');
        $user2 = await pivot_user($db, 'mohamed@laravel.com');
        $project = await pivot_project($db, 'Test Project');
        await $project->collaborators()->attach($db, keyset[$user->id]);
        await $project->collaborators()->attach($db, keyset[$user2->id]);

        $relation = $project->collaborators();
        $pivots = Vec\map(
            await $relation->newPivotQuery()->get($db),
            $row ==> $relation->newExistingPivot($row),
        );
        $model = Models\DbtPvtCollaborator::jobModel();
        $restored = await $model->decodeMany($db, $model->encodeMany($pivots));

        self::assertCount(2, $restored);
        self::assertEquals($pivots[0]->user_id, $restored[0]->user_id);
        self::assertEquals($pivots[1]->project_id, $restored[1]->project_id);
    }

    public async function testCollectionOfMorphPivotsCanBeSerializedAndRestored(
    ): Awaitable<void> {
        $db = await pivot_database();
        $tag =
            await Models\DbtPvtTag::create(shape('name' => 'Test Tag 1'), $db);
        $tag2 =
            await Models\DbtPvtTag::create(shape('name' => 'Test Tag 2'), $db);
        $project = await pivot_project($db, 'Test Project');
        await $project->tags()->attach($db, keyset[$tag->id]);
        await $project->tags()->attach($db, keyset[$tag2->id]);

        $relation = $project->tags();
        $pivots = Vec\map(
            await $relation->newPivotQuery()->get($db),
            $row ==> $relation->newExistingPivot($row),
        );
        $model = Models\DbtPvtTaggable::jobModel();
        $restored = await $model->decodeMany($db, $model->encodeMany($pivots));

        self::assertCount(2, $restored);
        foreach (vec[0, 1] as $i) {
            self::assertEquals($pivots[$i]->tag_id, $restored[$i]->tag_id);
            self::assertEquals(
                $pivots[$i]->taggable_id,
                $restored[$i]->taggable_id,
            );
            self::assertEquals(
                $pivots[$i]->taggable_type,
                $restored[$i]->taggable_type,
            );
        }
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_pivot_serialization_test(
): Awaitable<void> {
    await (new EloquentPivotSerializationTest())->run();
}
