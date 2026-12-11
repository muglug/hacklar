namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Database/DatabaseConcernsHasAttributesTest.php.
 *
 * The models are generated fixtures: DbtEbUser for relationsToArray() and
 * the DbtPvtCollaborator pivot, whose JSON permissions column has the
 * array cast, for the empty-string cast.
 *
 * Left out:
 * - testWithoutConstructor, testWithConstructorArguments: Attribute
 *   accessor methods are discovered by reflection upstream; generated
 *   models declare their accessors.
 * - testUnsettingCachedAttribute: unset() of a magic attribute property.
 * - The json_last_error() assertion: HHVM's Hack has no json_last_error();
 *   the cast returns null without throwing.
 * - testRelationsToArray's non-arrayable 'invalid' relation: relations are
 *   typed labels, so a relation cannot hold a string.
 */
final class DatabaseConcernsHasAttributesTest extends TestCase {
    public async function testRelationsToArray(): Awaitable<void> {
        $db = await eloquent_builder_database();
        $user = new Models\DbtEbUser($db);
        $post = new Models\DbtEbPost(
            $db,
            shape('id' => 1, 'user_id' => 1, 'title' => 'foo', 'views' => 0),
        );
        $user->setRelation(#posts, vec[$post]);
        $user->setRelation(#parent, null);

        $relations = $user->relationsToArray();
        self::assertSame(vec['posts', 'parent'], \HH\Lib\Vec\keys($relations));
        self::assertTrue(\HH\Lib\C\contains_key($relations, 'parent'));
        self::assertNull($relations['parent'] ?? null);
        self::assertEquals(vec[$post->toArray()], $relations['posts'] ?? null);
    }

    public async function testCastingEmptyStringToArrayDoesNotError(
    ): Awaitable<void> {
        $db = await eloquent_builder_database();
        $pivot = new Models\DbtPvtCollaborator($db);
        $pivot->setRawAttributes(dict['permissions' => '']);
        self::assertSame(
            dict['permissions' => null],
            $pivot->attributesToArray(),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_concerns_has_attributes_test(
): Awaitable<void> {
    await (new DatabaseConcernsHasAttributesTest())->run();
}
