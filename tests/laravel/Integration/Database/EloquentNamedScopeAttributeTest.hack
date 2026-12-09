namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Attributes\Scope as LocalScope;
use type Illuminate\Database\Eloquent\Builder;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentNamedScopeAttributeTest.php.
 *
 * NamedScopeUser extends the fixture DbtNsUser over in-memory SQLite.
 *
 * Hack-forced differences:
 * - There is no __call or __callStatic, so the <<Scope>> methods are
 *   applied with scopes(), from a model's query and from the static
 *   query(); hasNamedScope() still finds them by their attribute.
 * - The typed builder selects the table's columns by name and quotes with
 *   backticks, so the assertions check the FROM and WHERE tail of toSql()
 *   instead of toRawSql().
 */
final class EloquentNamedScopeAttributeTest extends TestCase {
    const string QUERY =
        ' FROM `dbt_ns_users` WHERE (`email_verified_at` IS NOT NULL)';

    public async function test_it_can_query_named_scoped_from_the_query_builder(
    ): Awaitable<void> {
        $model = new NamedScopeUser(await SQLiteConnector::open(':memory:'));
        self::assertTrue($model->hasNamedScope('verified'));
        self::assertTrue($model->hasNamedScope('verifiedWithoutReturn'));

        self::assertSql(
            $model->newQuery()->scopes($q ==> $model->callVerified($q, true)),
        );
        self::assertSql(
            $model->newQuery()
                ->scopes($q ==> $model->callVerifiedWithoutReturn($q, true)),
        );
    }

    public async function test_it_can_query_named_scoped_from_static_query(
    ): Awaitable<void> {
        $db = await SQLiteConnector::open(':memory:');
        $model = new NamedScopeUser($db);

        self::assertSql(
            NamedScopeUser::query($db)
                ->scopes($q ==> $model->callVerified($q, true)),
        );
        self::assertSql(
            NamedScopeUser::query($db)
                ->scopes($q ==> $model->callVerifiedWithoutReturn($q, true)),
        );
    }

    private static function assertSql(
        Builder<
            Models\DbtNsUserFields,
            Models\DbtNsUser,
            Models\DbtNsUserRelations,
        > $query,
    ): void {
        self::assertStringEndsWith(self::QUERY, $query->toSql()->text());
    }
}

final class NamedScopeUser extends Models\DbtNsUser {
    public function callVerified(
        Models\DbtNsUserQuery $builder,
        bool $email,
    ): Models\DbtNsUserQuery {
        return $this->verified($builder, $email);
    }

    public function callVerifiedWithoutReturn(
        Models\DbtNsUserQuery $builder,
        bool $email,
    ): void {
        $this->verifiedWithoutReturn($builder, $email);
    }

    <<LocalScope>>
    protected function verified(
        Models\DbtNsUserQuery $builder,
        bool $email = true,
    ): Models\DbtNsUserQuery {
        return $email
            ? $builder->whereNotNull(#email_verified_at)
            : $builder->whereNull(#email_verified_at);
    }

    <<LocalScope>>
    protected function verifiedWithoutReturn(
        Models\DbtNsUserQuery $builder,
        bool $email = true,
    ): void {
        $this->verified($builder, $email);
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_named_scope_attribute_test(
): Awaitable<void> {
    await (new EloquentNamedScopeAttributeTest())->run();
}
