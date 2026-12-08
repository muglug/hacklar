namespace HackCompat\Testing;

/**
 * Thrown at the end of a test to roll back the transaction that
 * DatabaseTransactions and RefreshDatabase wrap it in. Laravel calls
 * rollBack() on the connection; a transaction here ends with its callback.
 */
final class RollbackTestTransaction extends \Exception {}
