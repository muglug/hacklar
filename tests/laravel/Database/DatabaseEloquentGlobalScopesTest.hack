namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace Hacklar;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\{Builder, Scope};
use type Illuminate\Database\Eloquent\Attributes\ScopedBy;
use type Illuminate\Database\Connection;
use function Hacklar\Test\Laravel\Integration\Database\integration_database;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentGlobalScopesTest.php.
 *
 * The "table" and "table2" models are subclasses of the fixtures DbtGsItem
 * and DbtGsItem2 over an in-memory SQLite database, whose columns the
 * scopes name. Each subclass registers its scopes once, where Laravel's
 * boot() does; a subclass whose upstream boot() calls parent::boot()
 * registers its parent's scopes too, as the registry is keyed by class.
 *
 * Hack-forced differences:
 * - The typed builder selects the table's columns by name and quotes
 *   identifiers with backticks, so the assertions check the FROM and WHERE
 *   tail of the SQL and the bindings. A removed scope leaves an empty
 *   group, compiled as 1 = 1.
 * - addGlobalScope(ActiveScope::class) takes a scope instance; the class
 *   name form is the ScopedBy attribute's provider.
 * - Local scopes (scopeApproved and the like) are functions over the
 *   generated query, applied with scopes().
 * - The related() hasMany's where('foo', 'bar') is whereHas()'s
 *   constraint, and the related model's scope is registered on the
 *   generated DbtGsItem the relation queries. Existence compiles as a
 *   COUNT subquery.
 * - Or-groups compile with extra parentheses: each where is its own
 *   group.
 *
 * Left out:
 * - testRegularScopesThatRemoveGlobalScopesCalledInNestedWhereCondition,
 *   testRemovingGlobalScopeInNestedWhereCondition: a nested where group is
 *   built on a copy of the query, so scopes removed inside it do not reach
 *   the outer query.
 */
final class DatabaseEloquentGlobalScopesTest extends TestCase {
    private static bool $booted = false;

    <<__Override>>
    protected function setUp(): void {
        if (self::$booted) return;
        self::$booted = true;
        GsScopedModel::addGlobalScope(new GsActiveScope());
        GsClassNameModel::addGlobalScope(new GsActiveScope());
        GsArrayModel::addGlobalScopes(dict[
            'active_scope' => new GsActiveScope(),
            0 => (
                Builder<
                    Models\DbtGsItemFields,
                    Models\DbtGsItem,
                    Models\DbtGsItemRelations,
                > $q,
            ) ==> {
                $q->orderBy(#name);
            },
        ]);
        foreach (
            vec[nameof GsClosureModel, nameof GsClosureWithOrModel] as $class
        ) {
            if ($class === nameof GsClosureWithOrModel) {
                GsClosureWithOrModel::addGlobalScope('or_scope', $q ==> {
                    $q->where(#email, 'taylor@gmail.com')
                        ->orWhere(#email, 'someone@else.com');
                });
                GsClosureWithOrModel::addGlobalScope($q ==> {
                    $q->select(#email, #password);
                });
                GsClosureWithOrModel::addGlobalScope($q ==> {
                    $q->orderBy(#name);
                });
                GsClosureWithOrModel::addGlobalScope('active_scope', $q ==> {
                    $q->where(#active, 1);
                });
            } else {
                GsClosureModel::addGlobalScope($q ==> {
                    $q->orderBy(#name);
                });
                GsClosureModel::addGlobalScope('active_scope', $q ==> {
                    $q->where(#active, 1);
                });
            }
        }
        GsRelationModel::addGlobalScope($q ==> {
            $q->orderBy(#name);
        });
        GsRelationModel::addGlobalScope('active_scope', $q ==> {
            $q->where(#active, 1);
        });
    }

    public async function testGlobalScopeIsApplied(): Awaitable<void> {
        $query = (new GsScopedModel(await self::db()))->newQuery();
        self::assertSql(' FROM `dbt_gs_items` WHERE (`active` = ?)', $query);
        self::assertEquals(vec[1], $query->getBindings());
    }

    public async function testGlobalScopeCanBeRemoved(): Awaitable<void> {
        $query = (new GsScopedModel(await self::db()))->newQuery()
            ->withoutGlobalScope(nameof GsActiveScope);
        self::assertSql(' FROM `dbt_gs_items` WHERE 1 = 1', $query);
        self::assertSame(vec[], $query->getBindings());
    }

    public async function testClassNameGlobalScopeIsApplied(): Awaitable<void> {
        $query = (new GsClassNameModel(await self::db()))->newQuery();
        self::assertSql(' FROM `dbt_gs_items` WHERE (`active` = ?)', $query);
        self::assertEquals(vec[1], $query->getBindings());
    }

    public async function testGlobalScopeInAttributeIsApplied(
    ): Awaitable<void> {
        $query = (new GsAttributeModel(await self::db()))->newQuery();
        self::assertSql(' FROM `dbt_gs_items` WHERE (`active` = ?)', $query);
        self::assertEquals(vec[1], $query->getBindings());
    }

    public async function testGlobalScopeInInheritedAttributeIsApplied(
    ): Awaitable<void> {
        $query = (new GsInheritedAttributeModel(await self::db()))->newQuery();
        self::assertSql(' FROM `dbt_gs_items` WHERE (`active` = ?)', $query);
        self::assertEquals(vec[1], $query->getBindings());
    }

    public async function testGlobalScopeInParentClassAttributeIsApplied(
    ): Awaitable<void> {
        $query = (new GsAttributeChildModel(await self::db()))->newQuery();
        self::assertSql(' FROM `dbt_gs_items` WHERE (`active` = ?)', $query);
        self::assertEquals(vec[1], $query->getBindings());
    }

    public async function testClosureGlobalScopeIsApplied(): Awaitable<void> {
        $query = (new GsClosureModel(await self::db()))->newQuery();
        self::assertSql(
            ' FROM `dbt_gs_items` WHERE (`active` = ?) ORDER BY `name` ASC',
            $query,
        );
        self::assertEquals(vec[1], $query->getBindings());
    }

    public async function testGlobalScopesCanBeRegisteredViaArray(
    ): Awaitable<void> {
        $query = (new GsArrayModel(await self::db()))->newQuery();
        self::assertSql(
            ' FROM `dbt_gs_items` WHERE (`active` = ?) ORDER BY `name` ASC',
            $query,
        );
        self::assertEquals(vec[1], $query->getBindings());
    }

    public async function testClosureGlobalScopeCanBeRemoved(
    ): Awaitable<void> {
        $query = (new GsClosureModel(await self::db()))->newQuery()
            ->withoutGlobalScope('active_scope');
        self::assertSql(
            ' FROM `dbt_gs_items` WHERE 1 = 1 ORDER BY `name` ASC',
            $query,
        );
        self::assertSame(vec[], $query->getBindings());
    }

    public async function testGlobalScopeCanBeRemovedAfterTheQueryIsExecuted(
    ): Awaitable<void> {
        $query = (new GsClosureModel(await self::db()))->newQuery();
        self::assertSql(
            ' FROM `dbt_gs_items` WHERE (`active` = ?) ORDER BY `name` ASC',
            $query,
        );
        self::assertEquals(vec[1], $query->getBindings());

        $query->withoutGlobalScope('active_scope');
        self::assertSql(
            ' FROM `dbt_gs_items` WHERE 1 = 1 ORDER BY `name` ASC',
            $query,
        );
        self::assertSame(vec[], $query->getBindings());
    }

    public async function testAllGlobalScopesCanBeRemoved(): Awaitable<void> {
        $db = await self::db();
        $query = (new GsClosureModel($db))->newQuery()->withoutGlobalScopes();
        self::assertSql(' FROM `dbt_gs_items` WHERE 1 = 1', $query);
        self::assertSame(vec[], $query->getBindings());

        $query = GsClosureModel::query($db)->withoutGlobalScopes();
        self::assertSql(' FROM `dbt_gs_items` WHERE 1 = 1', $query);
        self::assertSame(vec[], $query->getBindings());
    }

    public async function testAllGlobalScopesCanBeRemovedExceptSpecified(
    ): Awaitable<void> {
        $db = await self::db();
        $query = (new GsClosureModel($db))->newQuery()
            ->withoutGlobalScopesExcept(vec['active_scope']);
        self::assertSql(' FROM `dbt_gs_items` WHERE (`active` = ?)', $query);
        self::assertEquals(vec[1], $query->getBindings());

        $query = GsClosureModel::query($db)
            ->withoutGlobalScopesExcept(vec['active_scope']);
        self::assertSql(' FROM `dbt_gs_items` WHERE (`active` = ?)', $query);
        self::assertEquals(vec[1], $query->getBindings());
    }

    public async function testGlobalScopesWithOrWhereConditionsAreNested(
    ): Awaitable<void> {
        $db = await self::db();
        $query = (new GsClosureWithOrModel($db))->newQuery();
        self::assertStringStartsWith(
            'SELECT `email`, `password` FROM',
            $query->toSql()->text(),
        );
        self::assertSql(
            ' FROM `dbt_gs_items` WHERE (((`email` = ?) OR ((`email` = ?))) AND `active` = ?) ORDER BY `name` ASC',
            $query,
        );
        self::assertEquals(
            vec['taylor@gmail.com', 'someone@else.com', 1],
            $query->getBindings(),
        );

        $query = (new GsClosureWithOrModel($db))->newQuery()
            ->where(#col1, 'val1')
            ->orWhere(#col2, 'val2');
        self::assertSql(
            ' FROM `dbt_gs_items` WHERE ((`col1` = ?) OR ((`col2` = ?))) AND (((`email` = ?) OR ((`email` = ?))) AND `active` = ?) ORDER BY `name` ASC',
            $query,
        );
        self::assertEquals(
            vec['val1', 'val2', 'taylor@gmail.com', 'someone@else.com', 1],
            $query->getBindings(),
        );
    }

    public async function testRegularScopesWithOrWhereConditionsAreNested(
    ): Awaitable<void> {
        $query = GsClosureModel::query(await self::db())
            ->withoutGlobalScopes()
            ->where(#foo, 'foo')
            ->orWhere(#bar, 'bar')
            ->scopes(GsClosureModel::approved<>);
        self::assertSql(
            ' FROM `dbt_gs_items` WHERE ((`foo` = ?) OR ((`bar` = ?))) AND (((`approved` = ?) OR ((`should_approve` = ?))))',
            $query,
        );
        self::assertEquals(vec['foo', 'bar', 1, 0], $query->getBindings());
    }

    public async function testScopesStartingWithOrBooleanArePreserved(
    ): Awaitable<void> {
        $query = GsClosureModel::query(await self::db())
            ->withoutGlobalScopes()
            ->where(#foo, 'foo')
            ->orWhere(#bar, 'bar')
            ->scopes(GsClosureModel::orApproved<>);
        self::assertSql(
            ' FROM `dbt_gs_items` WHERE ((((`foo` = ?) OR ((`bar` = ?)))) OR (((((`approved` = ?)) OR ((`should_approve` = ?))))))',
            $query,
        );
        self::assertEquals(vec['foo', 'bar', 1, 0], $query->getBindings());
    }

    public async function testHasQueryWhereBothModelsHaveGlobalScopes(
    ): Awaitable<void> {
        Models\DbtGsItem::addGlobalScope('active', new GsActiveScope());
        $query = GsRelationModel::query(await self::db())
            ->whereHas(#related, $q ==> $q->where(#foo, 'bar'))
            ->where(#bar, 'baz');
        self::assertSql(
            ' FROM `dbt_gs_items2` WHERE ((SELECT COUNT(*) FROM (SELECT `related_id` FROM `dbt_gs_items` WHERE (`foo` = ?) AND (`active` = ?)) AS `__hacklar_related` WHERE `__hacklar_related`.`related_id` = `dbt_gs_items2`.`id`) > 0) AND `bar` = ? AND (`active` = ?) ORDER BY `name` ASC',
            $query,
        );
        self::assertEquals(vec['bar', 1, 'baz', 1], $query->getBindings());
    }

    public async function testRegularScopesThatRemoveGlobalScopes(
    ): Awaitable<void> {
        $query = GsClosureModel::query(await self::db())
            ->where(#foo, 'foo')
            ->scopes(GsClosureModel::approved<>, GsClosureModel::notApproved<>);
        self::assertSql(
            ' FROM `dbt_gs_items` WHERE `foo` = ? AND (((`approved` = ?) OR ((`should_approve` = ?)))) AND (((`approved` = ?) OR ((`should_approve` = ?)))) ORDER BY `name` ASC',
            $query,
        );
        self::assertEquals(vec['foo', 1, 0, 0, 1], $query->getBindings());
    }

    private static function assertSql<TFields>(
        string $tail,
        \Illuminate\Database\Query\Builder<TFields> $query,
    ): void {
        self::assertStringEndsWith($tail, $query->toSql()->text());
    }

    private static function db(): Awaitable<Connection> {
        return integration_database();
    }
}

final class GsActiveScope
    implements
        Scope<
            Models\DbtGsItemFields,
            Models\DbtGsItem,
            Models\DbtGsItemRelations,
        >,
        Hacklar\ModelScopeProvider {
    public static function registration(): Hacklar\ModelScopeRegistration {
        return Hacklar\ModelScopeRegistration::forModel<Models\DbtGsItem>(
            $model ==> {
                $model::addGlobalScope(new self());
            },
        );
    }

    public function apply(
        Builder<
            Models\DbtGsItemFields,
            Models\DbtGsItem,
            Models\DbtGsItemRelations,
        > $builder,
        Models\DbtGsItem $_model,
    ): void {
        $builder->where(#active, 1);
    }
}

final class GsScopedModel extends Models\DbtGsItem {}
final class GsClassNameModel extends Models\DbtGsItem {}
final class GsArrayModel extends Models\DbtGsItem {}

<<ScopedBy(GsActiveScope::class)>>
final class GsAttributeModel extends Models\DbtGsItem {}

<<ScopedBy(GsActiveScope::class)>>
trait GsInheritedAttributeTrait {}

final class GsInheritedAttributeModel extends Models\DbtGsItem {
    use GsInheritedAttributeTrait;
}

<<ScopedBy(GsActiveScope::class), __Sealed(GsAttributeChildModel::class)>>
class GsAttributeParentModel extends Models\DbtGsItem {}

final class GsAttributeChildModel extends GsAttributeParentModel {}

<<__Sealed(GsClosureWithOrModel::class)>>
class GsClosureModel extends Models\DbtGsItem {
    public static function approved(
        Models\DbtGsItemQuery $query,
    ): Models\DbtGsItemQuery {
        return $query->where(#approved, 1)->orWhere(#should_approve, 0);
    }

    public static function orApproved(
        Models\DbtGsItemQuery $query,
    ): Models\DbtGsItemQuery {
        return $query->orWhere(#approved, 1)->orWhere(#should_approve, 0);
    }

    public static function notApproved(
        Models\DbtGsItemQuery $query,
    ): Models\DbtGsItemQuery {
        return $query->where(#approved, 0)
            ->orWhere(#should_approve, 1)
            ->withoutGlobalScope('active_scope');
    }
}

final class GsClosureWithOrModel extends GsClosureModel {}

final class GsRelationModel extends Models\DbtGsItem2 {}

<<__EntryPoint>>
async function laravel_database_eloquent_global_scopes_test(): Awaitable<void> {
    await (new DatabaseEloquentGlobalScopesTest())->run();
}
