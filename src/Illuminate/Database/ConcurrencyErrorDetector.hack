namespace Illuminate\Database;

use namespace HH\Lib\{C, Str};

final class ConcurrencyErrorDetector
    implements \Illuminate\Contracts\Database\ConcurrencyErrorDetector {
    // A deadlock or serialization failure, by SQLSTATE 40001 or message.
    public function causedByConcurrencyError(\Throwable $e): bool {
        if ($e is \PDOException) {
            // PDO reports the SQLSTATE as a string code.
            if ((string)$e->getCode() === '40001') return true;
        }
        $message = $e->getMessage();
        return C\any(
            vec[
                'Deadlock found when trying to get lock',
                'deadlock detected',
                'The database file is locked',
                'database is locked',
                'database table is locked',
                'A table in the database is locked',
                'has been chosen as the deadlock victim',
                'Lock wait timeout exceeded; try restarting transaction',
                'WSREP detected deadlock/conflict and aborted the transaction. Try restarting the transaction',
                'Record has changed since last read in table',
            ],
            $needle ==> Str\contains($message, $needle),
        );
    }
}
