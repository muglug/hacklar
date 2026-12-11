namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\Relations\Relation;

/**
 * Port of laravel/framework
 * tests/Database/DatabaseEloquentRelationNoConstraintsTest.php.
 *
 * Laravel's selectedUserTokens relation reads another model's morphTo
 * relation while eager loading builds it without constraints. Relations
 * here are generated, so the eager-loading build is
 * Relation::noConstraintsForRelation() (as Builder::getRelation() runs
 * it) around the lazy load of a post's user belongsTo (the token's
 * tokenable), over the Eloquent builder fixtures: the nested lazy load
 * keeps its constraints, and inside an explicit noConstraints() it stays
 * unconstrained. A generated morphTo finds its target by type and key
 * whatever the flag, so the relation read is a belongsTo.
 */
final class DatabaseEloquentRelationNoConstraintsTest extends TestCase {
    private static async function arrange(): Awaitable<
        (Connection, Models\DbtEbUser, Models\DbtEbUser, Models\DbtEbPost),
    > {
        $db = await eloquent_builder_database();
        $admin =
            await Models\DbtEbUser::create(shape('name' => 'Admin User'), $db);
        $normalUser =
            await Models\DbtEbUser::create(shape('name' => 'Normal User'), $db);
        $token = await Models\DbtEbPost::create(
            shape('title' => 'secret-token', 'user_id' => $normalUser->id),
            $db,
        );
        return tuple($db, $admin, $normalUser, $token);
    }

    public async function testRelationshipAccessWhileResolvingEagerLoadPreservesConstraints(
    ): Awaitable<void> {
        list($_, $_, $normalUser, $token) = await self::arrange();
        $resolved = await Relation::noConstraintsForRelation(
            () ==> $token->getRelationValue(#user),
        );
        self::assertTrue($normalUser->is($resolved));
    }

    public async function testRelationshipAccessInsideExplicitNoConstraintsRemainsUnconstrained(
    ): Awaitable<void> {
        list($_, $admin, $_, $token) = await self::arrange();
        $resolved = await Relation::noConstraints(
            () ==> $token->getRelationValue(#user),
        );
        self::assertTrue($admin->is($resolved));
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_relation_no_constraints_test(
): Awaitable<void> {
    await (new DatabaseEloquentRelationNoConstraintsTest())->run();
}
