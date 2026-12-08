namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\Model;

/**
 * Port of parts of laravel/framework tests/Database/DatabaseEloquentIntegrationTest.php:
 * destroy(), whereAttachedTo() and the static query forwarding.
 *
 * Hack-forced differences:
 * - The users and achievements become the relation fixtures RelUser,
 *   RelPost and RelTag over an in-memory SQLite database, registered as
 *   the default connection of Model's resolver for the static calls.
 * - destroy() takes the keys as arguments; Laravel also takes an array, a
 *   collection of keys or a collection of models.
 * - whereAttachedTo() takes one related model and the relation label;
 *   Laravel guesses the relation and also takes a collection, which is
 *   orWhereAttachedTo() per model here.
 * - testWhereBelongsTo and testStaticQueryForwarding are additions: Laravel
 *   checks whereBelongsTo() against builder mocks in
 *   DatabaseEloquentBuilderTest and forwards statics through __callStatic.
 *
 * Left out:
 * - The rest of the file.
 */
final class DatabaseEloquentIntegrationTest extends TestCase {
    public async function testDestroyAcceptsVariousIdentifierShapes(
    ): Awaitable<void> {
        $db = await self::database();
        try {
            foreach (vec[1, 2, 3, 4, 5, 6, 7, 8] as $id)
                await self::user($db, $id);

            self::assertSame(3, await Models\RelUser::destroy(1, 2, 3));
            self::assertSame(1, await Models\RelUser::destroy(4));
            self::assertSame(2, await Models\RelUser::destroy('5', 6, 99));
            self::assertSame(1, await Models\RelUser::forceDestroy(7));

            self::assertSame(
                vec[8],
                await Models\RelUser::query($db)->pluck(#id),
            );
        } finally {
            Model::unsetConnectionResolver();
        }
    }

    public async function testDestroyWithNoIdentifiersDeletesNothing(
    ): Awaitable<void> {
        $db = await self::database();
        try {
            await self::user($db, 1);

            self::assertSame(0, await Models\RelUser::destroy());
            self::assertSame(1, await Models\RelUser::query($db)->count());
        } finally {
            Model::unsetConnectionResolver();
        }
    }

    public async function testDestroyFiresDeleteEvents(): Awaitable<void> {
        $db = await self::database();
        $deleted = new \HH\Lib\Ref(vec[]);
        Models\RelUser::deleted($user ==> {
            $deleted->value[] = $user->id;
            return null;
        });
        try {
            await self::user($db, 1);
            await self::user($db, 2);
            await Models\RelUser::destroy(2);
            self::assertSame(vec[2], $deleted->value);
        } finally {
            Models\RelUser::flushEventListeners();
            Model::unsetConnectionResolver();
        }
    }

    public async function testWhereAttachedTo(): Awaitable<void> {
        $db = await self::database();
        try {
            await self::user($db, 1);
            $posts = vec[];
            $tags = vec[];
            foreach (vec[1, 2, 3] as $id) {
                $posts[] = await Models\RelPost::create(
                    $db,
                    shape('id' => $id, 'user_id' => 1, 'title' => 'Post'),
                );
                $tags[] = await Models\RelTag::create(
                    $db,
                    shape('id' => $id, 'name' => 'Tag'),
                );
            }
            await $posts[0]->tags()->attach($db, keyset[1]);
            await $posts[1]->tags()->attach($db, keyset[1, 3]);
            await $posts[2]->tags()->attach($db, keyset[2, 3]);

            self::assertSame(
                vec[1, 2],
                await Models\RelPost::query($db)
                    ->whereAttachedTo($tags[0], Models\RelPostRelations::tags)
                    ->orderBy(#id)
                    ->pluck(#id),
            );
            self::assertSame(
                vec[1, 3],
                await Models\RelTag::query($db)
                    ->orWhereAttachedTo(
                        $posts[0],
                        Models\RelTagRelations::posts,
                    )
                    ->orWhereAttachedTo(
                        $posts[1],
                        Models\RelTagRelations::posts,
                    )
                    ->orderBy(#id)
                    ->pluck(#id),
            );
        } finally {
            Model::unsetConnectionResolver();
        }
    }

    public async function testWhereBelongsTo(): Awaitable<void> {
        $db = await self::database();
        try {
            $first = await self::user($db, 1);
            $second = await self::user($db, 2);
            await $first->posts()->create(shape('id' => 1, 'title' => 'One'));
            await $second->posts()->create(shape('id' => 2, 'title' => 'Two'));
            await $second->posts()
                ->create(shape('id' => 3, 'title' => 'Three'));

            self::assertSame(
                vec[2, 3],
                await Models\RelPost::query($db)
                    ->whereBelongsTo($second, Models\RelPostRelations::user)
                    ->orderBy(#id)
                    ->pluck(#id),
            );
            self::assertSame(
                vec[1, 2, 3],
                await Models\RelPost::query($db)
                    ->whereBelongsTo($first, Models\RelPostRelations::user)
                    ->orWhereBelongsTo($second, Models\RelPostRelations::user)
                    ->orderBy(#id)
                    ->pluck(#id),
            );
            $one = await Models\RelPost::query($db)->findOrFail(1);
            self::assertSame(
                vec[2, 3],
                await Models\RelPost::query($db)
                    ->except($one)
                    ->orderBy(#id)
                    ->pluck(#id),
            );
        } finally {
            Model::unsetConnectionResolver();
        }
    }

    public async function testStaticQueryForwarding(): Awaitable<void> {
        $db = await self::database();
        try {
            $first = await self::user($db, 1);
            await self::user($db, 2);
            await $first->posts()->create(shape('id' => 1, 'title' => 'One'));

            self::assertSame(
                vec[1],
                await Models\RelUser::whereHas(Models\RelUserRelations::posts)
                    ->pluck(#id),
            );
            self::assertSame(
                vec[2],
                await Models\RelUser::whereDoesntHave(
                    Models\RelUserRelations::posts,
                )
                    ->pluck(#id),
            );
            self::assertCount(2, await Models\RelUser::get());
            self::assertStringContainsString(
                'rel_users',
                Models\RelUser::toBase()->toRawSql(),
            );
        } finally {
            Model::unsetConnectionResolver();
        }
    }

    private static async function database(): Awaitable<Connection> {
        $db = await relation_database();
        $connections = new \Illuminate\Database\DatabaseManager();
        $connections->add('default', $db, null);
        Model::setConnectionResolver($connections);
        return $db;
    }

    private static async function user(
        Connection $db,
        int $id,
    ): Awaitable<Models\RelUser> {
        return await Models\RelUser::create($db, shape(
            'id' => $id,
            'email' => 'user'.$id.'@example.com',
            'country_id' => 0,
            'position_id' => 0,
        ));
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_integration_test(): Awaitable<void> {
    await (new DatabaseEloquentIntegrationTest())->run();
}
