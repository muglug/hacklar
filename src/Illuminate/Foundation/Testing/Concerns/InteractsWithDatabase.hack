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
 *   forms (a model as the table, assertModelExists/Missing) are not
 *   ported, since a model's table and key come from its typed records.
 *   Several tables or rows are checked with a loop.
 * - The connection is resolved from the container's DatabaseManager by
 *   name, or is the bound Connection.
 * - expectsDatabaseQueryCount() and castAsJson() are not ported.
 */
trait InteractsWithDatabase {
    require class \Illuminate\Foundation\Testing\TestCase;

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

    // Assert that a given where condition does not exist in the database.
    protected async function assertDatabaseMissing(
        string $table,
        dict<string, Scalar> $data = dict[],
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
    protected function assertDatabaseEmpty(
        string $table,
        ?string $connection = null,
    ): Awaitable<this> {
        return $this->assertDatabaseCount($table, 0, $connection);
    }

    // Assert that the given record has been "soft deleted".
    protected async function assertSoftDeleted(
        string $table,
        dict<string, Scalar> $data = dict[],
        ?string $connection = null,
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
    protected async function assertNotSoftDeleted(
        string $table,
        dict<string, Scalar> $data = dict[],
        ?string $connection = null,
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
    public async function seed(string $class = 'DatabaseSeeder'): Awaitable<this> {
        await $this->artisan('db:seed', vec['--class='.$class])->run();
        return $this;
    }

    // Get the database connection.
    protected function getConnection(?string $connection = null): Connection {
        if ($this->app->bound<DatabaseManager>())
            return $this->app->get<DatabaseManager>()
                ->connection($connection)
                ->writer();
        return $this->app->get<Connection>();
    }
}
