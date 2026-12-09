namespace Hacklar\Test\Laravel\Database;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBelongsToManyWithAttributesPendingTest.php.
 *
 * The cases are DatabaseEloquentBelongsToManyWithAttributesTest's with
 * withAttributes(..., false), Laravel's asConditions: false: the
 * pending values are written on create, and the relation queries have no
 * where clause on them. testCreatesPendingAttributesAndPivotValues,
 * testQueriesPendingAttributesAndPivotValues,
 * testMorphToManyPendingAttributes and testMorphedByManyPendingAttributes
 * are the parent's cases of the same names with "WithAttributes".
 */
final class DatabaseEloquentBelongsToManyWithAttributesPendingTest
    extends DatabaseEloquentBelongsToManyWithAttributesTest {
    <<__Override>>
    protected static function asConditions(): bool {
        return false;
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_belongs_to_many_with_attributes_pending_test(
): Awaitable<void> {
    await (new DatabaseEloquentBelongsToManyWithAttributesPendingTest())->run();
}
