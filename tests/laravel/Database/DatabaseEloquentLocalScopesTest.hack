namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Builder;
use function Hacklar\Test\Laravel\Integration\Database\integration_database;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentLocalScopesTest.php.
 *
 * The model is a subclass of the fixture DbtLsItem over an in-memory
 * SQLite database.
 *
 * Hack-forced differences:
 * - Local scopes are methods over the generated query, applied with
 *   scopes() since there is no __call; hasNamedScope() still finds the
 *   scope* methods by name. The dynamic scope's parameter is bound in a
 *   closure.
 * - Booleans bind as 1, and whereNot()/orWhereNot() take a group of
 *   clauses, which compiles as NOT COALESCE(..., 0).
 * - The typed builder selects the table's columns by name and quotes
 *   identifiers with backticks, so the assertions check the FROM and WHERE
 *   tail of the SQL and the bindings; each where of an or-group is
 *   parenthesized.
 */
final class DatabaseEloquentLocalScopesTest extends TestCase {
    public async function testCanCheckExistenceOfLocalScope(): Awaitable<void> {
        $model = new LsModel(await integration_database());
        self::assertTrue($model->hasNamedScope('active'));
        self::assertTrue($model->hasNamedScope('type'));
        self::assertFalse($model->hasNamedScope('nonExistentLocalScope'));
    }

    public async function testLocalScopeIsApplied(): Awaitable<void> {
        $model = new LsModel(await integration_database());
        $query = $model->newQuery()->scopes($q ==> $model->scopeActive($q));
        self::assertSql(' FROM `dbt_ls_items` WHERE (`active` = ?)', $query);
        self::assertEquals(vec[1], $query->getBindings());
    }

    public async function testDynamicLocalScopeIsApplied(): Awaitable<void> {
        $model = new LsModel(await integration_database());
        $query =
            $model->newQuery()->scopes($q ==> $model->scopeType($q, 'foo'));
        self::assertSql(' FROM `dbt_ls_items` WHERE (`type` = ?)', $query);
        self::assertEquals(vec['foo'], $query->getBindings());
    }

    public async function testLocalScopesCanChained(): Awaitable<void> {
        $model = new LsModel(await integration_database());
        $query = $model->newQuery()
            ->scopes(
                $q ==> $model->scopeActive($q),
                $q ==> $model->scopeType($q, 'foo'),
            );
        self::assertSql(
            ' FROM `dbt_ls_items` WHERE (`active` = ?) AND (`type` = ?)',
            $query,
        );
        self::assertEquals(vec[1, 'foo'], $query->getBindings());
    }

    public async function testLocalScopeNestingDoesntDoubleFirstWhereClauseNegation(
    ): Awaitable<void> {
        $model = new LsModel(await integration_database());
        $query = $model->newQuery()
            ->whereNot($q ==> $q->where(#firstWhere, 1))
            ->orWhere(#secondWhere, 1)
            ->scopes($q ==> $model->scopeActive($q));
        self::assertSql(
            ' FROM `dbt_ls_items` WHERE ((NOT COALESCE(`firstWhere` = ?, 0)) OR ((`secondWhere` = ?))) AND (`active` = ?)',
            $query,
        );
        self::assertEquals(vec[1, 1, 1], $query->getBindings());
    }

    public async function testLocalScopeNestingGroupsOrNotWhereClause(
    ): Awaitable<void> {
        $model = new LsModel(await integration_database());
        $query = $model->newQuery()
            ->where(#firstWhere, 1)
            ->orWhereNot($q ==> $q->where(#secondWhere, 1))
            ->scopes($q ==> $model->scopeActive($q));
        self::assertSql(
            ' FROM `dbt_ls_items` WHERE ((`firstWhere` = ?) OR ((NOT COALESCE(`secondWhere` = ?, 0)))) AND (`active` = ?)',
            $query,
        );
        self::assertEquals(vec[1, 1, 1], $query->getBindings());
    }

    private static function assertSql(
        string $tail,
        Builder<
            Models\DbtLsItemFields,
            Models\DbtLsItem,
            Models\DbtLsItemRelations,
        > $query,
    ): void {
        self::assertStringEndsWith($tail, $query->toSql()->text());
    }
}

final class LsModel extends Models\DbtLsItem {
    public function scopeActive(
        Models\DbtLsItemQuery $query,
    ): Models\DbtLsItemQuery {
        return $query->where(#active, 1);
    }

    public function scopeType(
        Models\DbtLsItemQuery $query,
        string $type,
    ): Models\DbtLsItemQuery {
        return $query->where(#type, $type);
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_local_scopes_test(): Awaitable<void> {
    await (new DatabaseEloquentLocalScopesTest())->run();
}
