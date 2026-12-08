namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\Integration\Database\EloquentMorphLazyEagerLoadingTest as Fixtures
;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of parts of laravel/framework
 * tests/Database/DatabaseEloquentWithCastsTest.php.
 *
 * Hack-forced differences:
 * - The model is the generated Users over an in-memory SQLite database.
 *   Typed attribute reads come from the generated columns, so a cast
 *   added by withCasts() shows in getCasts() and the array form (toArray),
 *   where Laravel also changes the property read; the time column becomes
 *   the integer score cast to a string.
 *
 * Left out:
 * - testWithFirstOrNew, testWithFirstOrCreate and testWithCreateOrFirst:
 *   they check that a string cast leaves a time column unparsed on the
 *   property read.
 * - The relation cases: the generated relations make related models
 *   through the related model's makers rather than the relation query's
 *   newModelInstance(), so withCasts() on a relation applies to the models
 *   it retrieves only.
 */
final class DatabaseEloquentWithCastsTest extends TestCase {
    public async function testWithCastsOnClonedQueryDoesNotAffectOriginalQuery(
    ): Awaitable<void> {
        $db = await Fixtures::database();
        $query = Models\Users::query($db);

        $cast = await $query->clone()
            ->withCasts(dict['score' => 'string'])
            ->firstOrFail();
        $plain = await $query->firstOrFail();

        self::assertSame('string', $cast->getCasts()['score'] ?? null);
        self::assertSame('0', $cast->toArray()['score'] ?? null);
        self::assertSame(0, $plain->toArray()['score'] ?? null);
    }

    public async function testWithCastsAppliesToMadeModels(): Awaitable<void> {
        $db = await Fixtures::database();
        $model = Models\Users::query($db)
            ->withCasts(dict['score' => 'string'])
            ->newModelInstance();

        self::assertSame('string', $model->getCasts()['score'] ?? null);
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_with_casts_test(): Awaitable<void> {
    await (new DatabaseEloquentWithCastsTest())->run();
}
