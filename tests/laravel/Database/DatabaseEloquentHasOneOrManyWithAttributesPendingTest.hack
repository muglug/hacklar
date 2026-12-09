namespace Hacklar\Test\Laravel\Database;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentHasOneOrManyWithAttributesPendingTest.php.
 *
 * The cases are those of DatabaseEloquentHasOneOrManyWithAttributesTest
 * with withAttributes(..., false), Laravel's withAttributes(...,
 * asConditions: false): testPendingAttributesCanBeOverridden is its
 * testWithAttributesCanBeOverridden, and testWheresAreNotSet its
 * testWheresAreSet, which checks the where clause is absent here.
 *
 * Additions: the parent's testHasManyForceCreateAddsAttributes and
 * testMorphManyForceCreateAddsAttributes run here too, though Laravel's
 * pending test lacks them.
 */
final class DatabaseEloquentHasOneOrManyWithAttributesPendingTest
    extends DatabaseEloquentHasOneOrManyWithAttributesTest {
    <<__Override>>
    protected static function asConditions(): bool {
        return false;
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_has_one_or_many_with_attributes_pending_test(
): Awaitable<void> {
    await (new DatabaseEloquentHasOneOrManyWithAttributesPendingTest())->run();
}
