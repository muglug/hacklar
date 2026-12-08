namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Attributes\Scope as LocalScope;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelScopeTest.php.
 *
 * TestScopeModel1 extends the fixture DbtUser over an in-memory SQLite
 * database.
 */
final class EloquentModelScopeTest extends TestCase {
    public async function testModelHasScope(): Awaitable<void> {
        $model = new DbtScopeModel(await integration_database());

        self::assertTrue($model->hasNamedScope('exists'));
    }

    public async function testModelDoesNotHaveScope(): Awaitable<void> {
        $model = new DbtScopeModel(await integration_database());

        self::assertFalse($model->hasNamedScope('doesNotExist'));
    }

    public async function testModelHasAttributedScope(): Awaitable<void> {
        $model = new DbtScopeModel(await integration_database());

        self::assertTrue($model->hasNamedScope('existsAsWell'));
    }

    public async function testModelDoesNotHaveScopeWhenPrivateVisibility(
    ): Awaitable<void> {
        $model = new DbtScopeModel(await integration_database());

        self::assertFalse($model->hasNamedScope('existsAsPrivate'));
    }
}

/* HAKANA_IGNORE[UnusedClass] Constructed by the scope tests. */
final class DbtScopeModel extends Models\DbtUser {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Found by hasNamedScope(). */
    public function scopeExists(
        Models\DbtUserQuery $builder,
    ): Models\DbtUserQuery {
        return $builder;
    }

    <<LocalScope>>
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Found by hasNamedScope(). */
    protected function existsAsWell(
        Models\DbtUserQuery $builder,
    ): Models\DbtUserQuery {
        return $builder;
    }

    <<LocalScope>>
    /* HAKANA_IGNORE[UnusedPrivateMethod] Private scopes are not named scopes. */
    private function existsAsPrivate(
        Models\DbtUserQuery $builder,
    ): Models\DbtUserQuery {
        return $builder;
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_model_scope_test(
): Awaitable<void> {
    await (new EloquentModelScopeTest())->run();
}
