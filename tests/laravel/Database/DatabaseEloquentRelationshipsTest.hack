namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Relations\{
    BelongsTo,
    BelongsToMany,
    HasMany,
    HasManyThrough,
    HasOne,
    HasOneThrough,
    MorphMany,
    MorphTo,
    MorphToMany,
};

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentRelationshipsTest.php.
 *
 * Upstream's Post stub declares every relation type; here the relations
 * come from the generated fixtures (DbtEb*, Rel*, DbtMo*), which declare
 * them in their bin/models schemas. Has-through relations are built with
 * through()->has() over the DbtEb users, posts and comments. A generated
 * morph-many method returns the related query and a morph-to method its
 * results, so the relation itself is
 * its <name>Relation() method.
 *
 * Left out:
 * - testOverriddenRelationships: Laravel lets a model override the
 *   newHasOne()/newBelongsTo()/... factories to return custom relation
 *   classes; generated relations construct the typed relation directly.
 * - testAlwaysUnsetBelongsToRelationWhenReceivedModelId's id form:
 *   associate() takes the typed related model; the model form is kept.
 * - testStringyHasThroughApi and testHigherOrderHasThroughApi: through()
 *   and has() take relation labels, not names, and the magic
 *   throughX()/hasX() methods are PHP-only. The label form is
 *   testPendingHasThroughRelationship.
 * - testPendingHasThroughRelationship's ClassicMechanic and ClassicProject
 *   side: the generated has-through relations of RelCountry and
 *   RelPosition are compared instead.
 */
final class DatabaseEloquentRelationshipsTest extends TestCase {
    // assertInstanceOf() with the relation's class name in the failure,
    // since exporting a relation recurses through its models.
    private static function assertRelation(
        classname<nonnull> $expected,
        nonnull $relation,
    ): void {
        self::assertTrue(
            \is_a($relation, $expected),
            \get_class($relation).' is not a '.$expected,
        );
    }

    public async function testStandardRelationships(): Awaitable<void> {
        $db = await eloquent_database();
        $user = new Models\DbtEbUser($db);
        self::assertRelation(BelongsTo::class, $user->parent());
        self::assertRelation(HasMany::class, $user->posts());
        self::assertRelation(MorphMany::class, $user->commentsRelation());
        self::assertRelation(BelongsToMany::class, $user->roles());
        self::assertRelation(
            MorphTo::class,
            (new Models\DbtEbComment($db))->commentableRelation(),
        );
        self::assertRelation(
            HasOne::class,
            (new Models\RelUser($db))->contract(),
        );
        self::assertRelation(
            HasManyThrough::class,
            (new Models\RelCountry($db))->posts(),
        );
        self::assertRelation(
            HasOneThrough::class,
            (new Models\RelPosition($db))->contract(),
        );
        self::assertRelation(
            MorphToMany::class,
            (new Models\RelPost($db))->morphTags(),
        );
    }

    public async function testAlwaysUnsetBelongsToRelationWhenReceivedModelId(
    ): Awaitable<void> {
        $db = await eloquent_builder_database();
        $user1 = await Models\DbtEbUser::create(shape('name' => 'one'), $db);
        $user2 = await Models\DbtEbUser::create(shape('name' => 'two'), $db);

        $post = new Models\DbtEbPost($db);
        $post->user()->associate($user1);
        $post->syncOriginal();

        $post->user()->associate($user2);
        self::assertTrue($post->isDirty());
        self::assertTrue($post->relationLoaded(#user));
        self::assertTrue($post->getRelation(#user) === $user2);

        $post->user()->associate($user1);
        self::assertTrue($post->isClean());
        self::assertTrue($post->getRelation(#user) === $user1);
    }

    public async function testPendingHasThroughRelationship(): Awaitable<void> {
        $db = await eloquent_builder_database();
        $fluent = (new Models\DbtEbUser($db))->through(#posts)->has(#notes);
        self::assertRelation(HasManyThrough::class, $fluent);
        self::assertSame('id', $fluent->getLocalKeyName());
        self::assertSame('id', $fluent->getSecondLocalKeyName());
        self::assertSame('user_id', $fluent->getFirstKeyName());
        self::assertSame('post_id', $fluent->getForeignKeyName());
        self::assertSame(
            'dbt_eb_users.id',
            $fluent->getQualifiedLocalKeyName(),
        );
        self::assertSame(
            'dbt_eb_posts.user_id',
            $fluent->getQualifiedFirstKeyName(),
        );

        $classic = (new Models\RelCountry($db))->posts();
        self::assertSame('id', $classic->getLocalKeyName());
        self::assertSame('id', $classic->getSecondLocalKeyName());
        self::assertSame('country_id', $classic->getFirstKeyName());
        self::assertSame('user_id', $classic->getForeignKeyName());
        self::assertSame(
            'rel_countries.id',
            $classic->getQualifiedLocalKeyName(),
        );
        self::assertSame(
            'rel_users.country_id',
            $classic->getQualifiedFirstKeyName(),
        );

        $one = (new Models\DbtEbUser($db))->through(#posts)->has(#notes)->one();
        self::assertRelation(HasOneThrough::class, $one);
        self::assertSame('post_id', $one->getForeignKeyName());
    }

    public async function testPendingHasThroughRelationshipLoadsTheDistantModels(
    ): Awaitable<void> {
        $db = await eloquent_builder_database();
        await seed_eloquent_builder($db);
        $user = await Models\DbtEbUser::findOrFail(1, $db);
        $notes = await $user->through(#posts)->has(#notes)->get();
        self::assertSame(
            vec['nice', 'great'],
            \HH\Lib\Vec\map($notes, $note ==> $note->body),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_relationships_test(): Awaitable<void> {
    await (new DatabaseEloquentRelationshipsTest())->run();
}
