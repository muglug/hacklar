namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Relations\HasOne;
use type Illuminate\Support\Str;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentHasManyTest.php.
 *
 * The users, posts and logins tables become the fixtures DbtHmUser,
 * DbtHmPost and DbtHmLogin over an in-memory SQLite database, with
 * user_id as the foreign key. latestLogin() and oldestLogin() are built
 * from logins()->one() in the test, as Laravel's model methods build them.
 *
 * Hack-forced differences:
 * - firstOrCreate(), createOrFirst() and incrementOrCreate() on the
 *   relation take the related model's insert shape, so the attributes
 *   carry user_id; the relation query still constrains it.
 */
final class EloquentHasManyTest extends TestCase {
    public async function testCanGetHasOneFromHasManyRelationship(
    ): Awaitable<void> {
        $db = await integration_database();
        $user = await Models\DbtHmUser::create(shape(), $db);

        await $user->logins()
            ->create(shape('login_time' => '2024-01-01 00:00:00'));

        self::assertInstanceOf(HasOne::class, $user->logins()->one());
    }

    public async function testHasOneRelationshipFromHasMany(): Awaitable<void> {
        $db = await integration_database();
        $user = await Models\DbtHmUser::create(shape(), $db);

        await Models\DbtHmLogin::create(
            shape('user_id' => $user->id, 'login_time' => '2020-09-29'),
            $db,
        );
        $latestLogin = await Models\DbtHmLogin::create(
            shape('user_id' => $user->id, 'login_time' => '2023-03-14'),
            $db,
        );
        $oldestLogin = await Models\DbtHmLogin::create(
            shape('user_id' => $user->id, 'login_time' => '2010-01-01'),
            $db,
        );

        $oldest = await $user->logins()
            ->one()
            ->oldestOfMany(#login_time)
            ->getResults();
        $latest = await $user->logins()
            ->one()
            ->latestOfMany(#login_time)
            ->getResults();
        self::assertSame($oldestLogin->id, $oldest?->id);
        self::assertSame($latestLogin->id, $latest?->id);
    }

    public async function testFirstOrCreate(): Awaitable<void> {
        $db = await integration_database();
        $user = await Models\DbtHmUser::create(shape(), $db);

        $post1 = await $user->posts()->create(shape('title' => Str::random()));
        $post2 = await $user->posts()->firstOrCreate(
            shape('user_id' => $user->id, 'title' => $post1->title),
        );

        self::assertTrue($post1->is($post2));
        self::assertCount(1, await $user->posts()->get());
    }

    public async function testFirstOrCreateWithinTransaction(
    ): Awaitable<void> {
        $db = await integration_database();
        $user = await Models\DbtHmUser::create(shape(), $db);

        $post1 = await $user->posts()->create(shape('title' => Str::random()));

        await $db->transaction(async $_ ==> {
            $post2 = await $user->posts()->firstOrCreate(
                shape('user_id' => $user->id, 'title' => $post1->title),
            );

            self::assertTrue($post1->is($post2));
        });

        self::assertCount(1, await $user->posts()->get());
    }

    public async function testIncrementOrCreate(): Awaitable<void> {
        $db = await integration_database();
        $user = await Models\DbtHmUser::create(shape(), $db);

        $post1 = await $user->posts()->incrementOrCreate(
            shape('user_id' => $user->id, 'title' => 'foo'),
            #views,
        );
        $post2 = await $user->posts()->incrementOrCreate(
            shape('user_id' => $user->id, 'title' => 'foo'),
            #views,
        );

        self::assertTrue($post1->is($post2));
        self::assertTrue($post1->wasRecentlyCreated);
        self::assertFalse($post2->wasRecentlyCreated);
        self::assertSame($user->id, $post2->user_id);
        self::assertSame(2, (await $post2->fresh())?->views);
        self::assertCount(1, await $user->posts()->get());
    }

    public async function testCreateOrFirst(): Awaitable<void> {
        $db = await integration_database();
        $user = await Models\DbtHmUser::create(shape(), $db);

        $post1 = await $user->posts()->createOrFirst(
            shape('user_id' => $user->id, 'title' => Str::random()),
        );
        $post2 = await $user->posts()->createOrFirst(
            shape('user_id' => $user->id, 'title' => $post1->title),
        );

        self::assertTrue($post1->is($post2));
        self::assertCount(1, await $user->posts()->get());
    }

    public async function testCreateOrFirstWithinTransaction(
    ): Awaitable<void> {
        $db = await integration_database();
        $user = await Models\DbtHmUser::create(shape(), $db);

        $post1 = await $user->posts()->create(shape('title' => Str::random()));

        await $db->transaction(async $_ ==> {
            $post2 = await $user->posts()->createOrFirst(
                shape('user_id' => $user->id, 'title' => $post1->title),
            );

            self::assertTrue($post1->is($post2));
        });

        self::assertCount(1, await $user->posts()->get());
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_has_many_test(): Awaitable<void> {
    await (new EloquentHasManyTest())->run();
}
