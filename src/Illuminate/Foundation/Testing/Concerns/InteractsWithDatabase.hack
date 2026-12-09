namespace Illuminate\Foundation\Testing\Concerns;

use type HackCompat\Scalar;
use type HackCompat\Testing\LogicalNot;
use type Illuminate\Database\{Connection, DatabaseManager};
use type Illuminate\Testing\Constraints\{
    CountInDatabase,
    HasInDatabase,
    NotSoftDeletedInDatabase,
    SoftDeletedInDatabase,
};

/**
 * Laravel's database assertions for tests. Hack differences:
 * - The assertions query the database, so they are async and must be
 *   awaited.
 * - Tables are named by string, and data values are scalars; the model
 *   forms (a model as the table, newModelFor) are not ported, since a
 *   model class cannot be built from its name. assertModelExists() and
 *   assertModelMissing() take a model and check its table, key and
 *   connection. getTable(), getTableConnection() and getDeletedAtColumn()
 *   take the table name. Several tables or rows are checked with a loop.
 * - The connection is resolved from the container's DatabaseManager by
 *   name, or is the bound Connection.
 * - castAsJson() is not ported: the query builder takes typed values.
 */
trait InteractsWithDatabase {
    require extends \HackCompat\Testing\TestCase;

    // Provided by InteractsWithTestCaseLifecycle.
    abstract public function app(): \Illuminate\Foundation\Application;

    // Provided by InteractsWithConsole.
    abstract public function artisan(
        string $command,
        vec<string> $parameters = vec[],
    ): \Illuminate\Testing\PendingCommand;

    // Assert that a given where condition exists in the database.
    protected async function assertDatabaseHas(
        string $table,
        dict<string, Scalar> $data = dict[],
        ?string $connection = null,
    ): Awaitable<this> {
        $constraint =
            await (new HasInDatabase($this->getConnection($connection), $data))
                ->load($table);
        static::assertThat($table, $constraint);
        return $this;
    }

    // Assert the given model exists in the database.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function assertModelExists<TFields, TInsert, TUpdate, TModel, TRelations>(
        \Illuminate\Database\Eloquent\Model<
            TFields,
            TInsert,
            TUpdate,
            TModel,
            TRelations,
        > $model,
    ): Awaitable<this> {
        return $this->assertDatabaseHas(
            $model->getTable(),
            self::modelKey($model),
            $model->getConnectionName(),
        );
    }

    // Assert the given model does not exist in the database.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function assertModelMissing<TFields, TInsert, TUpdate, TModel, TRelations>(
        \Illuminate\Database\Eloquent\Model<
            TFields,
            TInsert,
            TUpdate,
            TModel,
            TRelations,
        > $model,
    ): Awaitable<this> {
        return $this->assertDatabaseMissing(
            $model->getTable(),
            self::modelKey($model),
            $model->getConnectionName(),
        );
    }

    // The where condition that finds the model: its key column and value.
    private static function modelKey<
        TFields,
        TInsert,
        TUpdate,
        TModel,
        TRelations,
    >(
        \Illuminate\Database\Eloquent\Model<
            TFields,
            TInsert,
            TUpdate,
            TModel,
            TRelations,
        > $model,
    ): dict<string, Scalar> {
        $key = $model->getKey();
        invariant(
            $key is null || $key is arraykey || $key is float,
            'The model key must be a scalar',
        );
        return dict[$model->getKeyName() => $key];
    }

    // Assert that a given where condition does not exist in the database.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected async function assertDatabaseMissing(
        string $table,
        dict<string, Scalar> $data = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $connection = null,
    ): Awaitable<this> {
        $constraint =
            await (new HasInDatabase($this->getConnection($connection), $data))
                ->load($table);
        static::assertThat($table, new LogicalNot($constraint));
        return $this;
    }

    // Assert the count of table entries.
    protected async function assertDatabaseCount(
        string $table,
        int $count,
        ?string $connection = null,
    ): Awaitable<this> {
        $constraint = await (
            new CountInDatabase($this->getConnection($connection), $count)
        )->load($table);
        static::assertThat($table, $constraint);
        return $this;
    }

    // Assert that the given table has no entries.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function assertDatabaseEmpty(
        string $table,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $connection = null,
    ): Awaitable<this> {
        return $this->assertDatabaseCount($table, 0, $connection);
    }

    // Assert that the given record has been "soft deleted".
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected async function assertSoftDeleted(
        string $table,
        dict<string, Scalar> $data = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $connection = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $deletedAtColumn = 'deleted_at',
    ): Awaitable<this> {
        $constraint = await (
            new SoftDeletedInDatabase(
                $this->getConnection($connection),
                $data,
                $deletedAtColumn,
            )
        )->load($table);
        static::assertThat($table, $constraint);
        return $this;
    }

    // Assert that the given record has not been "soft deleted".
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected async function assertNotSoftDeleted(
        string $table,
        dict<string, Scalar> $data = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $connection = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $deletedAtColumn = 'deleted_at',
    ): Awaitable<this> {
        $constraint = await (
            new NotSoftDeletedInDatabase(
                $this->getConnection($connection),
                $data,
                $deletedAtColumn,
            )
        )->load($table);
        static::assertThat($table, $constraint);
        return $this;
    }

    // Seed a given database connection.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function seed(
        string $class = 'DatabaseSeeder',
    ): Awaitable<this> {
        await $this->artisan('db:seed', vec['--class='.$class])->run();
        return $this;
    }

    // Get the database connection.
    protected function getConnection(?string $connection = null): Connection {
        if ($this->app()->bound<DatabaseManager>())
            return $this->app()
                ->get<DatabaseManager>()
                ->connection($connection)
                ->writer();
        return $this->app()->get<Connection>();
    }

    // Assert, when the application is destroyed, that the given number of
    // queries ran on the connection.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function expectsDatabaseQueryCount(
        int $expected,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $connection = null,
    ): this {
        $connectionInstance = $this->getConnection($connection);
        $actual = new \HH\Lib\Ref(0);
        $connectionInstance->listen($_ ==> {
            $actual->value++;
        });
        $this->beforeApplicationDestroyed(async () ==> {
            static::assertSame(
                $expected,
                $actual->value,
                'Expected '.
                (string)$expected.
                ' database queries on the ['.
                $connectionInstance->getName().
                '] connection. '.
                (string)$actual->value.
                ' occurred.',
            );
        });
        return $this;
    }

    // Provided by InteractsWithTestCaseLifecycle.
    abstract protected function beforeApplicationDestroyed(
        (function(): Awaitable<mixed>) $callback,
    ): void;

    protected function isSoftDeletableModel(mixed $model): bool {
        return $model is \Illuminate\Database\Eloquent\Model<_, _, _, _, _> &&
            $model->isSoftDeletable();
    }

    // The table name; Laravel also reads it from a model.
    protected function getTable(string $table): string {
        return $table;
    }

    // The table's connection; Laravel reads it from a model.
    protected function getTableConnection(string $_table): ?string {
        return null;
    }

    protected function getDeletedAtColumn(
        string $_table,
        string $defaultColumnName = 'deleted_at',
    ): string {
        return $defaultColumnName;
    }
}
