namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\Builder;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentWhereHasTest.php.
 *
 * Hack-forced differences:
 * - Relations are the generated typed labels (RelUserRelations::posts,
 *   RelPostRelations::tags) instead of names, and whereRelation() takes a
 *   column label and value; Laravel's closure form of whereRelation() is
 *   whereHas(). The callback cases compare whereRelation() with whereHas()
 *   and its callback, where Laravel also compares a hand-built
 *   whereExists() query.
 * - Dot-separated nested relations are nested whereHas() callbacks, over
 *   the posts' tags where Laravel uses the posts' texts.
 * - The fixture posts have no public column; the title marks them.
 *
 * Left out:
 * - testWhereMorphRelation, testOrWhereMorphRelation,
 *   testWhereMorphDoesntHaveRelation and testOrWhereMorphDoesntHaveRelation:
 *   whereMorphRelation() is not ported, since a morph-to label has no
 *   single related query to constrain.
 */
final class EloquentWhereHasTest extends TestCase {
    public async function testWhereRelationCallback(): Awaitable<void> {
        $db = await self::seeded();
        foreach (
            vec[tuple('public', 1), tuple('private', 2)] as list($title, $id)
        ) {
            $whereRelation = Models\RelUser::query($db)
                ->whereRelation(Models\RelUserRelations::posts, #title, $title);
            $whereHas = Models\RelUser::query($db)->whereHas(
                Models\RelUserRelations::posts,
                $query ==> $query->where(#title, $title),
            );
            self::assertSame($whereHas->toRawSql(), $whereRelation->toRawSql());
            self::assertSame(vec[$id], await $whereRelation->pluck(#id));
            self::assertSame(vec[$id], await $whereHas->pluck(#id));
        }
    }

    public async function testOrWhereRelationCallback(): Awaitable<void> {
        $db = await self::seeded();
        $orWhereRelation = Models\RelUser::query($db)
            ->orWhereRelation(Models\RelUserRelations::posts, #title, 'public');
        $orWhereHas = Models\RelUser::query($db)->orWhereHas(
            Models\RelUserRelations::posts,
            $query ==> $query->where(#title, 'public'),
        );
        self::assertSame($orWhereHas->toRawSql(), $orWhereRelation->toRawSql());
        self::assertSame(vec[1], await $orWhereRelation->pluck(#id));
    }

    public async function testWhereDoesntRelationCallback(): Awaitable<void> {
        $db = await self::seeded();
        $whereDoesntHaveRelation = Models\RelUser::query($db)
            ->whereDoesntHaveRelation(
                Models\RelUserRelations::posts,
                #title,
                'public',
            );
        $whereDoesntHave = Models\RelUser::query($db)->whereDoesntHave(
            Models\RelUserRelations::posts,
            $query ==> $query->where(#title, 'public'),
        );
        self::assertSame(
            $whereDoesntHave->toRawSql(),
            $whereDoesntHaveRelation->toRawSql(),
        );
        self::assertSame(vec[2], await $whereDoesntHaveRelation->pluck(#id));
    }

    public async function testOrWhereDoesntRelationCallback(): Awaitable<void> {
        $db = await self::seeded();
        $orWhereDoesntHaveRelation = Models\RelUser::query($db)
            ->orWhereDoesntHaveRelation(
                Models\RelUserRelations::posts,
                #title,
                'private',
            );
        $orWhereDoesntHave = Models\RelUser::query($db)->orWhereDoesntHave(
            Models\RelUserRelations::posts,
            $query ==> $query->where(#title, 'private'),
        );
        self::assertSame(
            $orWhereDoesntHave->toRawSql(),
            $orWhereDoesntHaveRelation->toRawSql(),
        );
        self::assertSame(vec[1], await $orWhereDoesntHaveRelation->pluck(#id));
    }

    public async function testWhereRelation(): Awaitable<void> {
        $db = await self::seeded();
        self::assertSame(
            vec[1],
            await Models\RelUser::query($db)
                ->whereRelation(
                    Models\RelUserRelations::posts,
                    #title,
                    'public',
                )
                ->pluck(#id),
        );
    }

    public async function testOrWhereRelation(): Awaitable<void> {
        $db = await self::seeded();
        self::assertSame(
            vec[1, 2],
            await Models\RelUser::query($db)
                ->whereRelation(
                    Models\RelUserRelations::posts,
                    #title,
                    'public',
                )
                ->orWhereRelation(
                    Models\RelUserRelations::posts,
                    #title,
                    'private',
                )
                ->orderBy(#id)
                ->pluck(#id),
        );
    }

    public async function testNestedWhereRelation(): Awaitable<void> {
        $db = await self::seeded();
        self::assertSame(
            vec[1],
            await Models\RelUser::query($db)
                ->whereHas(
                    Models\RelUserRelations::posts,
                    $posts ==> $posts->whereRelation(
                        Models\RelPostRelations::tags,
                        #name,
                        'test',
                    ),
                )
                ->pluck(#id),
        );
    }

    public async function testNestedOrWhereRelation(): Awaitable<void> {
        $db = await self::seeded();
        self::assertSame(
            vec[1, 2],
            await Models\RelUser::query($db)
                ->whereHas(Models\RelUserRelations::posts, self::tagged('test'))
                ->orWhereHas(
                    Models\RelUserRelations::posts,
                    self::tagged('test2'),
                )
                ->orderBy(#id)
                ->pluck(#id),
        );
    }

    public async function testWhereDoesntHaveRelation(): Awaitable<void> {
        $db = await self::seeded();
        self::assertSame(
            vec[2],
            await Models\RelUser::query($db)
                ->whereDoesntHaveRelation(
                    Models\RelUserRelations::posts,
                    #title,
                    'public',
                )
                ->pluck(#id),
        );
    }

    public async function testOrWhereDoesntHaveRelation(): Awaitable<void> {
        $db = await self::seeded();
        self::assertSame(
            vec[1, 2],
            await Models\RelUser::query($db)
                ->whereDoesntHaveRelation(
                    Models\RelUserRelations::posts,
                    #title,
                    'public',
                )
                ->orWhereDoesntHaveRelation(
                    Models\RelUserRelations::posts,
                    #title,
                    'private',
                )
                ->orderBy(#id)
                ->pluck(#id),
        );
    }

    public async function testNestedWhereDoesntHaveRelation(): Awaitable<void> {
        $db = await self::seeded();
        self::assertSame(
            vec[2],
            await Models\RelUser::query($db)
                ->whereDoesntHave(
                    Models\RelUserRelations::posts,
                    self::tagged('test'),
                )
                ->pluck(#id),
        );
    }

    public async function testNestedOrWhereDoesntHaveRelation(
    ): Awaitable<void> {
        $db = await self::seeded();
        self::assertSame(
            vec[1, 2],
            await Models\RelUser::query($db)
                ->whereDoesntHave(
                    Models\RelUserRelations::posts,
                    self::tagged('test'),
                )
                ->orWhereDoesntHave(
                    Models\RelUserRelations::posts,
                    self::tagged('test2'),
                )
                ->orderBy(#id)
                ->pluck(#id),
        );
    }

    public async function testWithCount(): Awaitable<void> {
        $db = await self::seeded();
        $users = await Models\RelUser::query($db)
            ->whereHas(Models\RelUserRelations::posts)
            ->withCount(Models\RelUserRelations::posts)
            ->get();
        self::assertCount(2, $users);
    }

    private static function tagged(string $name): (function(
        Builder<Models\RelPostFields, Models\RelPost>,
    ): mixed) {
        return (Builder<Models\RelPostFields, Models\RelPost> $posts) ==>
            $posts->whereRelation(Models\RelPostRelations::tags, #name, $name);
    }

    private static async function seeded(): Awaitable<Connection> {
        $db = await relation_database();
        foreach (
            vec[tuple(1, 'public', 'test'), tuple(2, 'private', 'test2')] as
                list($id, $title, $tag)
        ) {
            $user = await Models\RelUser::create(
                shape(
                    'id' => $id,
                    'email' => 'user'.$id.'@example.com',
                    'country_id' => 0,
                    'position_id' => 0,
                ),
                $db,
            );
            $post = await $user->posts()
                ->create(shape('id' => $id, 'title' => $title));
            await Models\RelTag::create(
                shape('id' => $id, 'name' => $tag),
                $db,
            );
            await $post->tags()->attach($db, keyset[$id]);
        }
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_where_has_test(): Awaitable<void> {
    await (new EloquentWhereHasTest())->run();
}
