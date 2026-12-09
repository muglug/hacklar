namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\C;
use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\Relations\MorphToMany;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentPolymorphicRelationsIntegrationTest.php.
 *
 * The models are the generated relation fixtures: RelPost and RelImage
 * morph to many RelTag through rel_taggables, and RelTag is morphed by
 * many of each. The morph classes are the configured aliases 'post' and
 * 'image', so the test needs no morph map. Pivot writes take the
 * connection and a keyset of ids.
 */
final class DatabaseEloquentPolymorphicRelationsIntegrationTest
    extends TestCase {
    public async function testCreation(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        $image = await Models\RelImage::create(
            shape('id' => 1, 'name' => 'image'),
            $db,
        );
        $tag = await self::tag($db, 1);
        $tag2 = await self::tag($db, 2);

        await $post->morphTags()->attach($db, keyset[$tag->id]);
        await $post->morphTags()->attach($db, keyset[$tag2->id]);
        await $image->tags()->attach($db, keyset[$tag->id]);

        self::assertCount(2, await $post->morphTags()->getResults());
        self::assertCount(1, await $image->tags()->getResults());
        self::assertCount(1, await $tag->taggedPosts()->getResults());
        self::assertCount(1, await $tag->taggedImages()->getResults());
        self::assertCount(1, await $tag2->taggedPosts()->getResults());
        self::assertCount(0, await $tag2->taggedImages()->getResults());
    }

    public async function testEagerLoading(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        $tag = await self::tag($db, 1);
        await $post->morphTags()->attach($db, keyset[$tag->id]);

        $post = await Models\RelPost::query($db)
            ->with(Models\RelPostRelations::morphTags)
            ->where(#id, 1)
            ->firstOrFail();
        $tag = await Models\RelTag::query($db)
            ->with(Models\RelTagRelations::taggedPosts)
            ->where(#id, 1)
            ->firstOrFail();

        self::assertTrue(
            $post->relationLoaded(Models\RelPostRelations::morphTags),
        );
        self::assertTrue(
            $tag->relationLoaded(Models\RelTagRelations::taggedPosts),
        );
        self::assertSame(
            $tag->id,
            C\firstx($post->getRelation(Models\RelPostRelations::morphTags))
                ->id,
        );
        self::assertSame(
            $post->id,
            C\firstx($tag->getRelation(Models\RelTagRelations::taggedPosts))
                ->id,
        );
    }

    public async function testChunkById(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        foreach (vec[1, 2, 3] as $id)
            await self::tag($db, $id);
        await $post->morphTags()->attach($db, keyset[1, 2, 3]);

        $count = new Ref(0);
        $iterations = new Ref(0);
        await $post->morphTags()->chunkById(
            2,
            async ($tags, $_page) ==> {
                self::assertInstanceOf(Models\RelTag::class, C\firstx($tags));
                $count->value += C\count($tags);
                $iterations->value++;
                return null;
            },
            #id,
        );

        self::assertSame(2, $iterations->value);
        self::assertSame(3, $count->value);
    }

    // MorphToMany's accessors and the alias written with each pivot row.
    public async function testMorphAccessorsAndPivots(): Awaitable<void> {
        $db = await relation_database();
        $post = await self::post($db, 1);
        $image = await Models\RelImage::create(
            shape('id' => 1, 'name' => 'image'),
            $db,
        );
        await self::tag($db, 1);
        await $post->morphTags()->attach($db, keyset[1]);
        await $image->tags()->attach($db, keyset[1]);

        $relation = $post->morphTags();
        self::assertInstanceOf(MorphToMany::class, $relation);
        self::assertSame('taggable_type', $relation->getMorphType());
        self::assertSame(
            'rel_taggables.taggable_type',
            $relation->getQualifiedMorphTypeName(),
        );
        self::assertSame('post', $relation->getMorphClass());
        self::assertFalse($relation->getInverse());
        $inverse = (await Models\RelTag::find(1, $db))?->taggedImages();
        self::assertTrue($inverse?->getInverse() ?? false);
        self::assertSame('image', $inverse?->getMorphClass());

        $pivot = $relation->newPivot(dict['tag_id' => 1, 'taggable_id' => 1]);
        self::assertSame('post', $pivot->taggable_type);
        self::assertSame('taggable_type', $pivot->getMorphType());

        self::assertSame(1, await $post->morphTags()->detach($db));
        self::assertCount(1, await $image->tags()->getResults());
        self::assertCount(0, await $post->morphTags()->getResults());
    }

    private static async function post(
        Connection $db,
        int $id,
    ): Awaitable<Models\RelPost> {
        return await Models\RelPost::create(
            shape('id' => $id, 'user_id' => 1, 'title' => 'Post '.$id),
            $db,
        );
    }

    private static async function tag(
        Connection $db,
        int $id,
    ): Awaitable<Models\RelTag> {
        return await Models\RelTag::create(
            shape('id' => $id, 'name' => 'tag'.$id),
            $db,
        );
    }
}

<<__EntryPoint>>
async function laravel_database_polymorphic_relations_integration_test(
): Awaitable<void> {
    await (new DatabaseEloquentPolymorphicRelationsIntegrationTest())->run();
}
