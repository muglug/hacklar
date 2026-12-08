namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\{C, Vec};
use type Hacklar\Comparison;
use type Hacklar\Direction;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\ModelNotFoundException;
use function Hacklar\Test\Laravel\Database\relation_database;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentBelongsToManyTest.php.
 *
 * The models are the generated relation fixtures: RelPost belongs to many
 * RelTag through the rel_post_tag pivot (post_id, tag_id, flag and
 * timestamps). Pivot writes take the connection and a keyset of related
 * ids; pivot attributes are raw values shared by every id, so Laravel's
 * per-id attribute maps are split into one call per value. Related models
 * are not hydrated with a pivot attribute, so the pivot rows are read with
 * newPivotQuery(). Relation lookups take one key.
 *
 * Left out:
 * - testCustomPivotClass*, testDetachMethodWithCustomPivot: using() is not
 *   ported; the pivot model is the pivot table's generated model.
 * - testRefreshOnOtherModelWorks, testSyncMethodWithModels,
 *   testCanUpdateExistingPivotUsing*: writes take ids, not models.
 * - testFindMethodStringyKey, testCustomRelatedKey, testGlobalScopeColumns,
 *   testPivotDoesntHavePrimaryKey: fixtures use integer keys and no scopes.
 * - testFirstOrNew*, testFirstOrCreate*, testCreateOrFirst*,
 *   testUpdateOrCreate*, testIncrementOrCreate*, testForceCreate*: these
 *   take untyped attribute arrays; use the related query and save().
 * - testTouching*, testCanTouchRelatedModels, testNoTouchingHappensIfNotConfigured:
 *   relation touches are not ported.
 * - testWherePivotWithClosure*, testWherePivotOnBoolean,
 *   testOrWherePivotOnBoolean: pivot filters take a typed comparison and a
 *   scalar value.
 * - testChaperone*: pivot inverse relations are not ported.
 */
final class EloquentBelongsToManyTest extends TestCase {
    public async function testBasicCreateAndRetrieve(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        $tag = await self::tag($db, 1, 'one');
        $tag2 = await self::tag($db, 2, 'two');
        $tag3 = await self::tag($db, 3, 'three');

        await $post->tags()
            ->attach($db, keyset[$tag->id], dict['flag' => 'taylor']);
        await $post->tags()->attach($db, keyset[$tag2->id], dict['flag' => '']);
        await $post->tags()
            ->attach($db, keyset[$tag3->id], dict['flag' => 'exclude']);

        $tags = await $post->tags()
            ->wherePivotNotIn('flag', vec['exclude'])
            ->orderBy(#id)
            ->get();
        self::assertCount(2, $tags);
        self::assertSame($tag->name, $tags[0]->name);
        self::assertSame($tag2->name, $tags[1]->name);

        $pivot = $post->tags()->newExistingPivot(
            C\firstx(await $post->tags()->newPivotQuery()->get($db)),
        );
        self::assertInstanceOf(Models\RelPostTag::class, $pivot);
        self::assertSame($post->id, $pivot->post_id);
        self::assertSame('post_id', $pivot->getForeignKey());
        self::assertSame('tag_id', $pivot->getOtherKey());
        self::assertSame('rel_post_tag', $pivot->getTable());
        self::assertSame($post, $pivot->pivotParent);
        self::assertTrue($pivot->exists);
        self::assertSame(
            nameof Models\RelPostTag,
            $post->tags()->getPivotClass(),
        );
    }

    public async function testAttachMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        foreach (Vec\range(1, 6) as $id)
            await self::tag($db, $id, 'tag'.$id);

        await $post->tags()->attach($db, keyset[1]);
        self::assertSame('tag1', (await $post->tags()->getResults())[0]->name);

        await $post->tags()->attach($db, keyset[2], dict['flag' => 'taylor']);
        self::assertSame(
            'taylor',
            (await self::pivotFlags($db, $post))[2] ?? null,
        );

        await $post->tags()->attach($db, keyset[3, 4]);
        self::assertSame(
            vec[1, 2, 3, 4],
            await $post->tags()->orderBy(#id)->pluck(#id),
        );

        await $post->tags()->attach($db, keyset[5], dict['flag' => 'mohamed']);
        await $post->tags()->attach($db, keyset[6], dict['flag' => 'adam']);
        $flags = await self::pivotFlags($db, $post);
        self::assertSame('mohamed', $flags[5] ?? null);
        self::assertSame('adam', $flags[6] ?? null);
    }

    public async function testCloneKeepsTheRelationQuery(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        $other = await self::post($db, 2);
        await self::tag($db, 1, 'one');
        await self::tag($db, 2, 'two');
        await $other->tags()->attach($db, keyset[2]);
        await $post->tags()->attach($db, keyset[1]);

        self::assertSame(
            vec[1],
            Vec\map(await $post->tags()->clone()->get(), $tag ==> $tag->id),
        );
    }

    public async function testDetachMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        foreach (Vec\range(1, 7) as $id)
            await self::tag($db, $id, 'tag'.$id);
        await $post->tags()->attach($db, keyset[1, 2, 3, 4, 5, 6, 7]);

        self::assertSame(1, await $post->tags()->detach($db, keyset[1]));
        self::assertSame(
            vec[2, 3, 4, 5, 6, 7],
            await $post->tags()->orderBy(#id)->pluck(#id),
        );

        self::assertSame(2, await $post->tags()->detach($db, keyset[2, 3]));
        self::assertSame(
            vec[4, 5, 6, 7],
            await $post->tags()->orderBy(#id)->pluck(#id),
        );

        await $post->tags()->detachOrFail($db, keyset[4, 5]);
        self::assertCount(2, await $post->tags()->getResults());
        self::assertSame(2, await $post->tags()->detach($db));
        self::assertCount(0, await $post->tags()->getResults());
    }

    public async function testFirstMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        $tag = await self::tag($db, 1, 'one');
        await $post->tags()->attach($db, keyset[1]);

        self::assertSame($tag->name, (await $post->tags()->first())?->name);
    }

    public async function testFirstOrFailMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);

        await self::assertThrowsAsync(
            ModelNotFoundException::class,
            () ==> $post->tags()->firstOrFail(),
        );
    }

    public async function testFindMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        $tag = await self::tag($db, 1, 'one');
        $tag2 = await self::tag($db, 2, 'two');
        await $post->tags()->attach($db, keyset[1, 2]);

        self::assertSame(
            $tag2->name,
            (await $post->tags()->find($tag2->id))?->name,
        );
        self::assertCount(0, await $post->tags()->findMany(vec[]));
        self::assertCount(2, await $post->tags()
            ->findMany(vec[$tag->id, $tag2->id]));
    }

    public async function testFindOrFailMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        await self::tag($db, 1, 'one');
        await $post->tags()->attach($db, keyset[1]);

        await self::assertThrowsAsync(
            ModelNotFoundException::class,
            () ==> $post->tags()->findOrFail(10),
            'No query results for model ['.nameof Models\RelTag.'] 10',
        );
    }

    public async function testFindOrNewMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        await self::tag($db, 1, 'one');
        await $post->tags()->attach($db, keyset[1]);

        self::assertSame(1, (await $post->tags()->findOrNew(1))->id);
        $new = await $post->tags()->findOrNew(666);
        self::assertFalse($new->exists);
        self::assertInstanceOf(Models\RelTag::class, $new);
    }

    public async function testFindOrMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        await self::tag($db, 1, 'one');
        await $post->tags()->attach($db, keyset[1]);

        self::assertSame(
            1,
            (
                await $post->tags()
                    ->findOr(1, async () ==> new Models\RelTag($db))
            )
                ->id,
        );
        $callback = new Models\RelTag($db);
        self::assertSame(
            $callback,
            await $post->tags()->findOr(2, async () ==> $callback),
        );
    }

    public async function testSyncMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        foreach (Vec\range(1, 4) as $id)
            await self::tag($db, $id, 'tag'.$id);

        await $post->tags()->sync($db, keyset[1, 2]);
        self::assertSame(
            vec[1, 2],
            await $post->tags()->orderBy(#id)->pluck(#id),
        );

        $output = await $post->tags()->sync($db, keyset[1, 3, 4]);
        self::assertSame(
            vec[1, 3, 4],
            await $post->tags()->orderBy(#id)->pluck(#id),
        );
        self::assertSame(
            shape(
                'attached' => vec[3, 4],
                'detached' => vec[2],
                'updated' => vec[],
            ),
            $output,
        );

        await $post->tags()->sync($db, keyset[]);
        self::assertEmpty(await $post->tags()->getResults());

        $output = await $post->tags()
            ->syncWithPivotValues($db, keyset[1, 2], dict['flag' => 'taylor']);
        self::assertSame(vec[1, 2], $output['attached']);
        self::assertSame(
            dict[1 => 'taylor', 2 => 'taylor'],
            await self::pivotFlags($db, $post),
        );
        $output = await $post->tags()
            ->syncWithPivotValuesOrFail(
                $db,
                keyset[2],
                dict['flag' => 'mohamed'],
            );
        self::assertSame(
            shape(
                'attached' => vec[],
                'detached' => vec[1],
                'updated' => vec[2],
            ),
            $output,
        );
        self::assertSame(
            dict[2 => 'mohamed'],
            await self::pivotFlags($db, $post),
        );
    }

    public async function testSyncWithoutDetachingMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        await self::tag($db, 1, 'one');
        await self::tag($db, 2, 'two');

        await $post->tags()->syncOrFail($db, keyset[1]);
        self::assertSame(vec[1], await $post->tags()->pluck(#id));

        await $post->tags()->syncWithoutDetaching($db, keyset[2]);
        self::assertSame(
            vec[1, 2],
            await $post->tags()->orderBy(#id)->pluck(#id),
        );
        await $post->tags()->syncWithoutDetachingOrFail($db, keyset[1]);
        self::assertSame(
            vec[1, 2],
            await $post->tags()->orderBy(#id)->pluck(#id),
        );
    }

    public async function testSyncMethodWithEmptyValueDoesNotQueryWhenDetachingDisabled(
    ): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);

        self::assertSame(
            shape('attached' => vec[], 'detached' => vec[], 'updated' => vec[]),
            await $post->tags()->sync($db, keyset[], false),
        );
    }

    public async function testToggleMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        await self::tag($db, 1, 'one');
        await self::tag($db, 2, 'two');

        await $post->tags()->toggle($db, keyset[1]);
        self::assertSame(vec[1], await $post->tags()->pluck(#id));

        $output = await $post->tags()->toggleOrFail($db, keyset[2, 1]);
        self::assertSame(vec[2], await $post->tags()->pluck(#id));
        self::assertSame(vec[2], $output['attached']);
        self::assertSame(vec[1], $output['detached']);
    }

    public async function testCanRetrieveRelatedIds(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        await self::tag($db, 1, 'excluded');
        await self::tag($db, 2, 'two');
        await self::pivot($db, $post->id, 1, '');
        await self::pivot($db, $post->id, 2, 'exclude');
        await self::pivot($db, $post->id, 3, '');

        self::assertSame(
            vec[1, 3],
            Vec\sort(
                await $post->tags()
                    ->wherePivotNotIn('flag', vec['exclude'])
                    ->allRelatedIds(),
            ),
        );
    }

    public async function testWherePivotOnString(): Awaitable<void> {
        $db = await relation_database();
        $tag = await self::tag($db, 1, 'one');
        $post = await self::post($db, 1);
        await self::pivot($db, $post->id, $tag->id, 'foo');

        $relationTag = await $post->tags()
            ->wherePivot('flag', Comparison::EQ, 'foo')
            ->first();
        self::assertSame($tag->getAttributes(), $relationTag?->getAttributes());
    }

    public async function testFirstWhere(): Awaitable<void> {
        $db = await relation_database();
        $tag = await self::tag($db, 1, 'foo');
        $post = await self::post($db, 1);
        await self::pivot($db, $post->id, $tag->id, 'foo');

        $relationTag = await $post->tags()->firstWhere(#name, 'foo');
        self::assertSame($tag->getAttributes(), $relationTag?->getAttributes());
    }

    public async function testWherePivotNotBetween(): Awaitable<void> {
        $db = await relation_database();
        $tag = await self::tag($db, 1, 'one');
        $post = await self::post($db, 1);
        await self::pivot($db, $post->id, $tag->id, '3');

        $relationTag = await $post->tags()
            ->wherePivotNotBetween('flag', 1, 2)
            ->orWherePivotNotBetween('flag', 3, 4)
            ->first();
        self::assertSame($tag->getAttributes(), $relationTag?->getAttributes());
    }

    public async function testWherePivotBetweenIsAppliedToPivotTableOperations(
    ): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        foreach (Vec\range(1, 4) as $id)
            await self::tag($db, $id, 'tag'.$id);
        await self::pivot($db, $post->id, 1, '2024');
        await self::pivot($db, $post->id, 2, '2025');
        await self::pivot($db, $post->id, 3, '2026');

        await $post->tags()
            ->wherePivotBetween('flag', 2026, 2026)
            ->syncWithPivotValues($db, keyset[4], dict['flag' => '2026']);
        self::assertSame(
            vec[1, 2, 4],
            await $post->tags()->orderBy(#id)->pluck(#id),
        );

        await $post->tags()
            ->wherePivotNotBetween('flag', 2024, 2025)
            ->detach($db);
        self::assertSame(
            vec[1, 2],
            await $post->tags()->orderBy(#id)->pluck(#id),
        );

        await $post->tags()
            ->wherePivotBetween('flag', 2025, 2025)
            ->updateExistingPivot($db, 1, dict['flag' => 'updated']);
        self::assertSame(
            '2024',
            (await self::pivotFlags($db, $post))[1] ?? null,
        );
    }

    public async function testWherePivotInMethod(): Awaitable<void> {
        $db = await relation_database();
        $tag = await self::tag($db, 1, 'one');
        $post = await self::post($db, 1);
        await self::pivot($db, $post->id, $tag->id, 'foo');

        $relationTag =
            await $post->tags()->wherePivotIn('flag', vec['foo'])->first();
        self::assertSame($tag->getAttributes(), $relationTag?->getAttributes());
    }

    public async function testOrWherePivotInMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        foreach (Vec\range(1, 3) as $id)
            await self::tag($db, $id, 'tag'.$id);
        await self::pivot($db, $post->id, 1, 'foo');
        await self::pivot($db, $post->id, 2, 'bar');
        await self::pivot($db, $post->id, 3, 'baz');

        $relationTags = await $post->tags()
            ->wherePivotIn('flag', vec['foo'])
            ->orWherePivotIn('flag', vec['baz'])
            ->orderBy(#id)
            ->pluck(#id);
        self::assertSame(vec[1, 3], $relationTags);
    }

    public async function testWherePivotNotInMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        await self::tag($db, 1, 'one');
        $tag2 = await self::tag($db, 2, 'two');
        await self::pivot($db, $post->id, 1, 'foo');
        await self::pivot($db, $post->id, 2, 'bar');

        $relationTag =
            await $post->tags()->wherePivotNotIn('flag', vec['foo'])->first();
        self::assertSame(
            $tag2->getAttributes(),
            $relationTag?->getAttributes(),
        );
    }

    public async function testOrWherePivotNotInMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        foreach (Vec\range(1, 3) as $id)
            await self::tag($db, $id, 'tag'.$id);
        await self::pivot($db, $post->id, 1, 'foo');
        await self::pivot($db, $post->id, 2, 'bar');
        await self::pivot($db, $post->id, 3, 'baz');

        $relationTags = await $post->tags()
            ->wherePivotIn('flag', vec['foo'])
            ->orWherePivotNotIn('flag', vec['baz'])
            ->orderBy(#id)
            ->pluck(#id);
        self::assertSame(vec[1, 2], $relationTags);
    }

    public async function testWherePivotNullMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        await self::tag($db, 1, 'one');
        $tag2 = await self::tag($db, 2, 'two');
        await self::pivot($db, $post->id, 1, 'foo');
        await self::pivot($db, $post->id, 2, null);

        $relationTag = await $post->tags()->wherePivotNull('flag')->first();
        self::assertSame(
            $tag2->getAttributes(),
            $relationTag?->getAttributes(),
        );
    }

    public async function testWherePivotNotNullMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        $tag1 = await self::tag($db, 1, 'one');
        await self::tag($db, 2, 'two');
        await self::pivot($db, $post->id, 1, 'foo');
        await self::pivot($db, $post->id, 2, null);

        $relationTag = await $post->tags()
            ->wherePivotNotNull('flag')
            ->orWherePivotNotNull('flag')
            ->first();
        self::assertSame(
            $tag1->getAttributes(),
            $relationTag?->getAttributes(),
        );
    }

    public async function testCanUpdateExistingPivot(): Awaitable<void> {
        $db = await relation_database();
        $tag = await self::tag($db, 1, 'one');
        $post = await self::post($db, 1);
        await self::pivot($db, $post->id, $tag->id, 'empty');

        self::assertSame(
            1,
            await $post->tags()
                ->updateExistingPivot($db, $tag->id, dict['flag' => 'exclude']),
        );
        self::assertSame(
            0,
            await $post->tags()
                ->updateExistingPivotOrFail($db, 99, dict['flag' => 'exclude']),
        );
        self::assertSame(
            dict[1 => 'exclude'],
            await self::pivotFlags($db, $post),
        );
    }

    public async function testOrderByPivotMethod(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        $tags = vec[];
        foreach (Vec\range(1, 4) as $id)
            $tags[] = await self::tag($db, $id, 'tag'.$id);
        await self::pivot($db, $post->id, 1, 'foo3');
        await self::pivot($db, $post->id, 2, 'foo1');
        await self::pivot($db, $post->id, 3, 'foo4');
        await self::pivot($db, $post->id, 4, 'foo2');

        $relationTag1 =
            await $post->tags()->orderByPivot('flag', Direction::ASC)->first();
        self::assertSame(
            $tags[1]->getAttributes(),
            $relationTag1?->getAttributes(),
        );

        $relationTag2 = await $post->tags()->orderByPivotDesc('flag')->first();
        self::assertSame(
            $tags[2]->getAttributes(),
            $relationTag2?->getAttributes(),
        );
    }

    public async function testFirstOrMethod(): Awaitable<void> {
        $db = await relation_database();
        $post1 = await self::post($db, 1);
        $post2 = await self::post($db, 2);
        $tag1 = await self::tag($db, 1, 'one');
        await self::tag($db, 2, 'two');
        $tag3 = await self::tag($db, 3, 'three');
        await $post1->tags()->sync($db, keyset[1, 2]);

        self::assertSame(
            $tag1->id,
            (
                await $post1->tags()
                    ->orderBy(#id)
                    ->firstOr(async () ==> await self::tag($db, 4, 'four'))
            )
                ->id,
        );
        self::assertSame(
            $tag3->id,
            (await $post2->tags()->firstOr(async () ==> $tag3))->id,
        );
    }

    // withTimestamps() and withPivotValue() from the BelongsToMany API.
    public async function testPivotTimestampsAndValues(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        await self::tag($db, 1, 'one');
        await self::tag($db, 2, 'two');

        $relation = $post->tags()->withTimestamps();
        self::assertSame('created_at', $relation->createdAt());
        self::assertSame('updated_at', $relation->updatedAt());
        self::assertTrue($relation->hasPivotColumn('created_at'));
        await $relation->attach($db, keyset[1]);
        $row = C\firstx(await $post->tags()->newPivotQuery()->get($db));
        self::assertNotNull($row['created_at'] ?? null);
        self::assertSame(
            $row['created_at'] ?? null,
            $row['updated_at'] ?? null,
        );

        $flagged = $post->tags()->withPivotValue('flag', 'featured');
        await $flagged->attach($db, keyset[2]);
        self::assertSame(vec[2], await $flagged->pluck(#id));
        self::assertSame(
            'featured',
            (await self::pivotFlags($db, $post))[2] ?? null,
        );
        self::assertSame(vec[2], await $flagged->allRelatedIds());

        $relation = $post->tags()->withPivot('flag')->as('subscription');
        self::assertSame(vec['flag'], $relation->getPivotColumns());
        self::assertSame('subscription', $relation->getPivotAccessor());
        self::assertSame('tags', $relation->getRelationName());
        self::assertSame(
            'rel_post_tag.post_id',
            $relation->getExistenceCompareKey(),
        );
        self::assertSame(
            1,
            C\count(await $post->tags()->newPivotStatementForId(1)->get($db)),
        );
        self::assertSame(
            2,
            C\count(await $post->tags()->newPivotStatement()->get($db)),
        );
    }

    // save() and saveMany() persist the related models and attach them.
    public async function testSaveAttachesRelatedModels(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        $tag =
            Models\RelTag::query($db)->make(shape('id' => 1, 'name' => 'one'));

        await $post->tags()->save($db, $tag, dict['flag' => 'saved']);
        self::assertTrue($tag->exists);
        self::assertSame(
            dict[1 => 'saved'],
            await self::pivotFlags($db, $post),
        );

        await $post->tags()->saveMany($db, vec[
            Models\RelTag::query($db)->make(shape('id' => 2, 'name' => 'two')),
            Models\RelTag::query($db)->make(
                shape('id' => 3, 'name' => 'three'),
            ),
        ]);
        await $post->tags()->saveQuietly(
            $db,
            Models\RelTag::query($db)->make(shape('id' => 4, 'name' => 'four')),
        );
        await $post->tags()->saveManyQuietly($db, vec[]);
        self::assertSame(
            vec[1, 2, 3, 4],
            await $post->tags()->orderBy(#id)->pluck(#id),
        );
    }

    private static async function post(
        Connection $db,
        int $id,
    ): Awaitable<Models\RelPost> {
        return await Models\RelPost::create(
            $db,
            shape('id' => $id, 'user_id' => 1, 'title' => 'Post '.$id),
        );
    }

    private static async function tag(
        Connection $db,
        int $id,
        string $name,
    ): Awaitable<Models\RelTag> {
        return await Models\RelTag::create(
            $db,
            shape('id' => $id, 'name' => $name),
        );
    }

    private static async function pivot(
        Connection $db,
        int $post,
        int $tag,
        ?string $flag,
    ): Awaitable<void> {
        await Models\RelPostTag::insert(
            $db,
            shape('post_id' => $post, 'tag_id' => $tag, 'flag' => $flag),
        );
    }

    // The post's pivot flags keyed by tag id.
    private static async function pivotFlags(
        Connection $db,
        Models\RelPost $post,
    ): Awaitable<dict<int, ?string>> {
        $flags = dict[];
        foreach (await $post->tags()->newPivotQuery()->get($db) as $row) {
            $flag = $row['flag'] ?? null;
            $flags[(int)($row['tag_id'] ?? 0)] =
                $flag is null ? null : (string)$flag;
        }
        return $flags;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_belongs_to_many_test(
): Awaitable<void> {
    await (new EloquentBelongsToManyTest())->run();
}
