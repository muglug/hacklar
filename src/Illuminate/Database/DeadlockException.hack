namespace Illuminate\Database;

// A concurrency error inside a nested transaction, which cannot be retried
// from the savepoint because the engine rolled back the whole transaction.
final class DeadlockException extends \PDOException {}
