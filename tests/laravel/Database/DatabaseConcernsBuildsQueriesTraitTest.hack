namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Database/DatabaseConcernsBuildsQueriesTraitTest.php.
 *
 * Hack-forced differences:
 * - The anonymous class using BuildsQueries becomes a model query, the
 *   builder that carries tap() here (Laravel's BuildsQueries trait
 *   requires a query builder in this port).
 */
final class DatabaseConcernsBuildsQueriesTraitTest extends TestCase {
    public async function testTapCallbackInstance(): Awaitable<void> {
        $mock = Models\DbtUpdate1::query(
            await \Hacklar\Test\Laravel\Integration\Database\integration_database(),
        );
        $called = new \HH\Lib\Ref(false);

        $result = $mock->tap($builder ==> {
            self::assertSame($mock, $builder);
            $called->value = true;
        });

        self::assertTrue($called->value);
        self::assertSame($mock, $result);
    }
}

<<__EntryPoint>>
async function laravel_database_concerns_builds_queries_trait_test(
): Awaitable<void> {
    await (new DatabaseConcernsBuildsQueriesTraitTest())->run();
}
