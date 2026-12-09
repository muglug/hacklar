namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentPivotTest.php.
 *
 * Pivot models are the generated models of pivot tables, here the fixture
 * RelPostTag (a Pivot) and RelTaggable (a MorphPivot), so the doubles
 * become an in-memory SQLite database and fixture models. fromAttributes()
 * takes raw column values and checks the table against the model's own.
 *
 * Left out:
 * - testMutatorsAreCalledFromConstructor, testFromRawAttributesDoesNot*:
 *   attribute mutators and JSON casts on pivots are typed per model.
 * - testPivotModelTableNameIsSingular: a generated pivot names its table.
 * - The pivot-key delete in testDeleteMethodDeletesModelByKeys runs for
 *   pivots without a primary key; the fixture pivots have one, so the test
 *   checks that delete() removes exactly the pivot's row.
 */
final class DatabaseEloquentPivotTest extends TestCase {
    public async function testPropertiesAreSetCorrectly(): Awaitable<void> {
        $db = await relation_database();
        $parent = new Models\RelPost($db);
        $pivot = Models\RelPostTag::fromAttributes(
            $parent,
            dict[
                'post_id' => 1,
                'tag_id' => 2,
                'created_at' => '2015-09-12 00:00:00',
            ],
            'rel_post_tag',
            true,
        );

        self::assertSame(
            dict[
                'post_id' => 1,
                'tag_id' => 2,
                'created_at' => '2015-09-12 00:00:00',
            ],
            $pivot->getAttributes(),
        );
        self::assertSame('rel_post_tag', $pivot->getTable());
        self::assertTrue($pivot->exists);
        self::assertSame($parent, $pivot->pivotParent);
        self::assertSame($db, $pivot->getConnection());
    }

    public async function testPropertiesUnchangedAreNotDirty(
    ): Awaitable<void> {
        $db = await relation_database();
        $pivot = Models\RelPostTag::fromAttributes(
            new Models\RelPost($db),
            dict['post_id' => 1, 'tag_id' => 2, 'flag' => 'shake'],
            'rel_post_tag',
            true,
        );

        self::assertSame(dict[], $pivot->getDirty());
    }

    public async function testPropertiesChangedAreDirty(): Awaitable<void> {
        $db = await relation_database();
        $pivot = Models\RelPostTag::fromAttributes(
            new Models\RelPost($db),
            dict['post_id' => 1, 'tag_id' => 2, 'flag' => 'shake'],
            'rel_post_tag',
            true,
        );
        $pivot->flag = 'changed';

        self::assertSame(dict['flag' => 'changed'], $pivot->getDirty());
    }

    public async function testTimestampPropertyIsSetIfCreatedAtInAttributes(
    ): Awaitable<void> {
        $db = await relation_database();
        $parent = new Models\RelTag($db);
        $pivot = Models\RelPostTag::fromAttributes(
            $parent,
            dict['flag' => 'bar', 'created_at' => '2015-09-12 00:00:00'],
            'rel_post_tag',
        );
        self::assertTrue($pivot->timestamps);

        $pivot = Models\RelPostTag::fromAttributes(
            $parent,
            dict['flag' => 'bar'],
            'rel_post_tag',
        );
        self::assertFalse($pivot->timestamps);
    }

    public async function testTimestampPropertyIsTrueWhenCreatingFromRawAttributes(
    ): Awaitable<void> {
        $db = await relation_database();
        $pivot = Models\RelPostTag::fromRawAttributes(
            new Models\RelTag($db),
            dict['flag' => 'bar', 'created_at' => '2015-09-12 00:00:00'],
            'rel_post_tag',
        );
        self::assertTrue($pivot->timestamps);
    }

    public async function testKeysCanBeSetProperly(): Awaitable<void> {
        $db = await relation_database();
        $pivot = Models\RelPostTag::fromAttributes(
            new Models\RelPost($db),
            dict['flag' => 'bar'],
            'rel_post_tag',
        );
        $pivot->setPivotKeys('foreign', 'other');

        self::assertSame('foreign', $pivot->getForeignKey());
        self::assertSame('other', $pivot->getRelatedKey());
        self::assertSame('other', $pivot->getOtherKey());
    }

    public async function testDeleteMethodDeletesModelByKeys(
    ): Awaitable<void> {
        $db = await relation_database();
        $post = await Models\RelPost::create(
            shape('id' => 1, 'user_id' => 1, 'title' => 'Post'),
            $db,
        );
        await $post->tags()->attach($db, keyset[1, 2]);
        $pivot = await Models\RelPostTag::find(1, 1, $db);
        invariant($pivot is nonnull, 'Attached pivot row');
        $pivot->setPivotKeys('post_id', 'tag_id');

        self::assertTrue(await $pivot->delete());
        self::assertSame(vec[2], await $post->tags()->allRelatedIds());
    }

    public async function testPivotModelWithParentReturnsParentsTimestampColumns(
    ): Awaitable<void> {
        $db = await relation_database();
        $pivotWithParent = new Models\RelPostTag($db);
        $pivotWithParent->pivotParent = new Models\RelPost($db);

        self::assertNull($pivotWithParent->getCreatedAtColumn());
        self::assertNull($pivotWithParent->getUpdatedAtColumn());
    }

    public async function testPivotModelWithoutParentReturnsModelTimestampColumns(
    ): Awaitable<void> {
        $db = await relation_database();
        $pivotWithoutParent = new Models\RelPostTag($db);

        self::assertSame(
            'created_at',
            $pivotWithoutParent->getCreatedAtColumn(),
        );
        self::assertSame(
            'updated_at',
            $pivotWithoutParent->getUpdatedAtColumn(),
        );
    }

    public async function testWithoutRelations(): Awaitable<void> {
        $db = await relation_database();
        $original = new Models\RelPostTag($db);
        $original->pivotParent = 'foo';

        $pivot = $original->withoutRelations();

        self::assertNotSame($pivot, $original);
        self::assertSame('foo', $original->pivotParent);
        self::assertNull($pivot->pivotParent);

        $pivot = $original->unsetRelations();
        self::assertSame($pivot, $original);
        self::assertNull($pivot->pivotParent);
    }

    public async function testQueueableIdUsesPivotKeys(): Awaitable<void> {
        $db = await relation_database();
        $pivot = Models\RelPostTag::fromAttributes(
            new Models\RelPost($db),
            dict['post_id' => 1, 'tag_id' => 2],
            'rel_post_tag',
            true,
        );
        $pivot->setPivotKeys('post_id', 'tag_id');
        self::assertSame('post_id:1:tag_id:2', $pivot->getQueueableId());

        $morph = Models\RelTaggable::fromAttributes(
            new Models\RelTag($db),
            dict['tag_id' => 3, 'taggable_type' => 'post', 'taggable_id' => 4],
            'rel_taggables',
            true,
        );
        $morph->setPivotKeys('tag_id', 'taggable_id');
        $morph->setMorphType('taggable_type');
        $morph->setMorphClass('post');
        self::assertSame('taggable_type', $morph->getMorphType());
        self::assertSame(
            'tag_id:3:taggable_id:4:taggable_type:post',
            $morph->getQueueableId(),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_pivot_test(): Awaitable<void> {
    await (new DatabaseEloquentPivotTest())->run();
}
