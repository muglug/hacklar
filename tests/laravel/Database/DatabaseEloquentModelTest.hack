namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Model;
use type Illuminate\Database\Eloquent\Relations\Relation;

/**
 * Port of parts of laravel/framework tests/Database/DatabaseEloquentModelTest.php:
 * push, the boot lifecycle, morph classes, touch suppression, queueable
 * identity, runtime relation resolvers and route binding.
 *
 * Hack-forced differences:
 * - The model stubs are the generated relation fixtures (RelUser, RelPost,
 *   RelContract, RelTag) over an in-memory SQLite database, so the push
 *   tests check stored rows where Laravel checks query builder mocks.
 * - The boot stubs extend the generated RelTag and override boot() and
 *   booted(); Laravel's boot also calls boot<Trait>() methods by name.
 * - withoutTouching() and withoutTouchingOn() take an async callback, as
 *   withoutTimestamps() does, and the suppression follows the callback's
 *   async descendants.
 * - resolveRelationUsing() callbacks receive the model as an argument,
 *   where Laravel binds it as $this and calls them through __call.
 *
 * Left out:
 * - The mock-based query, attribute, cast, event and serialization cases
 *   (getDates and fromEncryptedString are checked directly),
 *   and the rest of the file not touched by these APIs.
 * - testModelIsBootedOnUnserialize: models are not PHP-serialized.
 */
final class DatabaseEloquentModelTest extends TestCase {
    public async function testPushNoRelations(): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);
        $user->email = 'changed@example.com';

        self::assertTrue(await $user->push());
        self::assertSame(
            'changed@example.com',
            (await Models\RelUser::query($db)->firstOrFail())->email,
        );
    }

    public async function testPushEmptyOneRelation(): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);
        $user->setRelation(Models\RelUserRelations::contract, null);

        self::assertTrue(await $user->push());
        self::assertSame(1, await Models\RelUser::query($db)->count());
    }

    public async function testPushOneRelation(): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);
        $contract = new Models\RelContract(
            $db,
            shape('id' => 1, 'user_id' => 1, 'title' => 'Draft'),
        );
        $user->setRelation(Models\RelUserRelations::contract, $contract);

        self::assertTrue(await $user->push());
        self::assertTrue($contract->exists);
        self::assertSame(
            'Draft',
            (await Models\RelContract::query($db)->firstOrFail())->title,
        );
    }

    public async function testPushEmptyManyRelation(): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);
        $user->setRelation(Models\RelUserRelations::posts, vec[]);

        self::assertTrue(await $user->push());
        self::assertSame(0, await Models\RelPost::query($db)->count());
    }

    public async function testPushManyRelation(): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);
        $first = new Models\RelPost(
            $db,
            shape('id' => 1, 'user_id' => 1, 'title' => 'First'),
        );
        $second = new Models\RelPost(
            $db,
            shape('id' => 2, 'user_id' => 1, 'title' => 'Second'),
        );
        $user->setRelation(
            Models\RelUserRelations::posts,
            vec[$first, $second],
        );

        self::assertTrue(await $user->push());
        self::assertTrue($first->exists);
        self::assertTrue($second->exists);
        self::assertSame(
            vec['First', 'Second'],
            await Models\RelPost::query($db)->orderBy(#id)->pluck(#title),
        );
    }

    public async function testPushCircularRelations(): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);
        $post = new Models\RelPost(
            $db,
            shape('id' => 1, 'user_id' => 1, 'title' => 'First'),
        );
        $post->setRelation(Models\RelPostRelations::user, $user);
        $user->setRelation(Models\RelUserRelations::posts, vec[$post]);

        self::assertTrue(await $user->push());
        self::assertSame(1, await Models\RelPost::query($db)->count());
    }

    public async function testPushQuietlyDoesNotFireEvents(): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);
        $saved = new \HH\Lib\Ref(0);
        Models\RelUser::saved($_ ==> {
            $saved->value++;
            return null;
        });
        try {
            $user->email = 'quiet@example.com';
            self::assertTrue(await $user->pushQuietly());
            self::assertSame(0, $saved->value);
            await $user->push();
            self::assertSame(1, $saved->value);
        } finally {
            Models\RelUser::flushEventListeners();
        }
    }

    public async function testCorrectMorphClassIsReturned(): Awaitable<void> {
        $db = await relation_database();
        Relation::morphMap(dict['alias' => Models\RelImage::class]);
        try {
            self::assertSame(
                Models\RelTag::class,
                (new Models\RelTag($db))->getMorphClass(),
            );
            self::assertSame(
                'alias',
                (new Models\RelImage($db))->getMorphClass(),
            );
        } finally {
            Relation::morphMap(dict[], false);
        }
    }

    public async function testCallbacksCanBeRunAfterBootingHasFinished(
    ): Awaitable<void> {
        $db = await relation_database();
        self::assertFalse(BootingCallbackTag::$bootHasFinished);
        new BootingCallbackTag($db);
        self::assertTrue(BootingCallbackTag::$bootHasFinished);
        BootingCallbackTag::$bootHasFinished = false;
        Model::clearBootedModels();
    }

    public async function testBootedCallbacksAreSeparatedByClass(
    ): Awaitable<void> {
        $db = await relation_database();
        self::assertSame(0, BootedCountTag::$booted);
        self::assertSame(0, OtherBootedCountTag::$booted);
        new BootedCountTag($db);
        new BootedCountTag($db);
        self::assertSame(1, BootedCountTag::$booted);
        self::assertSame(0, OtherBootedCountTag::$booted);
        new OtherBootedCountTag($db);
        self::assertSame(1, BootedCountTag::$booted);
        self::assertSame(1, OtherBootedCountTag::$booted);
        Model::clearBootedModels();
        new BootedCountTag($db);
        self::assertSame(2, BootedCountTag::$booted);
    }

    public async function testNestedModelBootingIsDisallowed(
    ): Awaitable<void> {
        $db = await relation_database();
        RecursiveBootTag::$db = $db;
        try {
            new RecursiveBootTag($db);
            self::fail('Nested booting should throw');
        } catch (\LogicException $exception) {
            self::assertMatchesRegularExpression(
                '/The \[(.+)::bootIfNotBooted\] method may not be called on model \[(.+)\] while it is being booted\./',
                $exception->getMessage(),
            );
        }
    }

    public async function testWithoutTouchingCallback(): Awaitable<void> {
        $called = new \HH\Lib\Ref(false);
        self::assertFalse(Models\RelTag::isIgnoringTouch());
        await Models\RelTag::withoutTouching(async () ==> {
            self::assertTrue(Models\RelTag::isIgnoringTouch());
            self::assertFalse(Models\RelPost::isIgnoringTouch());
            $called->value = true;
        });
        self::assertTrue($called->value);
        self::assertFalse(Models\RelTag::isIgnoringTouch());
    }

    public async function testWithoutTouchingOnCallback(): Awaitable<void> {
        $called = new \HH\Lib\Ref(false);
        await Model::withoutTouchingOn(
            vec[Models\RelTag::class],
            async () ==> {
                self::assertTrue(Models\RelTag::isIgnoringTouch());
                self::assertTrue(Model::isIgnoringTouch(nameof BootedCountTag));
                self::assertFalse(Models\RelPost::isIgnoringTouch());
                $called->value = true;
            },
        );
        self::assertTrue($called->value);
    }

    public async function testQueueableIdentity(): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);
        self::assertSame(1, $user->getQueueableId());
        self::assertNull($user->getQueueableConnection());
    }

    public async function testResolveRelationUsing(): Awaitable<void> {
        $db = await relation_database();
        Models\RelTag::resolveRelationUsing(
            'label',
            $model ==> 'tag:'.(string)$model->getKey(),
        );
        $tag = new Models\RelTag($db, shape('id' => 7, 'name' => 'x'));
        $resolver = $tag->relationResolver(nameof BootedCountTag, 'label');
        invariant($resolver is nonnull, 'The resolver is registered');
        self::assertSame('tag:7', $resolver($tag));
        self::assertNull($tag->relationResolver(nameof Models\RelTag, 'none'));
    }

    public async function testResolveRouteBinding(): Awaitable<void> {
        $db = await relation_database();
        await self::user($db);
        $model = new Models\RelUser($db);

        self::assertSame(1, (await $model->resolveRouteBinding('1'))?->id);
        self::assertSame(
            1,
            (await $model->resolveRouteBinding('user1@example.com', 'email'))
                ?->id,
        );
        self::assertNull(await $model->resolveRouteBinding('2'));
        self::assertNull(await $model->resolveRouteBinding(vec[1]));
    }

    public async function testGetDates(): Awaitable<void> {
        $db = await relation_database();
        // The fixtures disable timestamps, so no column is a date.
        self::assertSame(vec[], (await self::user($db))->getDates());
    }

    public async function testFromEncryptedString(): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);
        $encrypter = new \Illuminate\Encryption\Encrypter(
            '0123456789abcdef0123456789abcdef',
            \Hacklar\Cipher::AES256CBC,
        );
        Model::encryptUsing($encrypter);
        try {
            self::assertSame(
                'secret',
                $user->fromEncryptedString(
                    $encrypter->encrypt('secret', false),
                ),
            );
        } finally {
            Model::encryptUsing(null);
        }
    }

    private static async function user(
        \Hacklar\Executor $db,
    ): Awaitable<Models\RelUser> {
        return await Models\RelUser::create($db, shape(
            'id' => 1,
            'email' => 'user1@example.com',
            'country_id' => 0,
            'position_id' => 0,
        ));
    }
}

final class BootingCallbackTag extends Models\RelTag {
    public static bool $bootHasFinished = false;

    <<__Override>>
    protected static function boot(): void {
        static::whenBooted(() ==> {
            self::$bootHasFinished = true;
        });
        parent::boot();
    }
}

final class BootedCountTag extends Models\RelTag {
    public static int $booted = 0;

    <<__Override>>
    protected static function booted(): void {
        self::$booted++;
    }
}

final class OtherBootedCountTag extends Models\RelTag {
    public static int $booted = 0;

    <<__Override>>
    protected static function booted(): void {
        self::$booted++;
    }
}

final class RecursiveBootTag extends Models\RelTag {
    <<__LateInit>> public static \Hacklar\Executor $db;

    <<__Override>>
    protected static function boot(): void {
        parent::boot();
        new static(self::$db);
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_model_test(): Awaitable<void> {
    await (new DatabaseEloquentModelTest())->run();
}
