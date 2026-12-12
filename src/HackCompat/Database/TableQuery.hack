namespace HackCompat\Database;

use type Hacklar\Executor;

// Enum members are shared. Store a factory so each DB::table() call starts
// with a fresh builder on the connection selected for that call.
final class TableQuery<+TQuery> {
    public function __construct(
        private (function(Executor, ?string): TQuery) $factory,
    )[write_props] {}

    public function query(Executor $db, ?string $as): TQuery {
        return ($this->factory)($db, $as);
    }
}
