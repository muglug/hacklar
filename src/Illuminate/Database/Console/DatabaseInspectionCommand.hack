namespace Illuminate\Database\Console;

use namespace HH\Lib\Dict;
use type Illuminate\Database\{Connection, DatabaseManager};

/**
 * Laravel's base for the database inspection commands. Connections come
 * from the manager by name (the write connection of a read/write pair),
 * and the configuration Laravel reads from config('database.connections')
 * is given to the constructor by connection name, without passwords.
 */
abstract class DatabaseInspectionCommand extends \Illuminate\Console\Command {
    public function __construct(
        protected DatabaseManager $connections,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected dict<string, dict<string, string>> $configs = dict[],
    ) {}

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getConnectionName(
        Connection $connection,
        ?string $_database,
    ): string {
        return $connection->getDriverTitle();
    }

    protected function getConnectionCount(
        Connection $connection,
    ): Awaitable<?int> {
        return $connection->threadCount();
    }

    protected function getConfigFromDatabase(
        ?string $database,
    ): dict<string, string> {
        $database ??= $this->connections->getDefaultConnection();
        return Dict\filter_keys(
            $this->configs[$database] ?? dict[],
            $key ==> $key !== 'password',
        );
    }

    // Laravel's resolveDirectConnectionIfPossible(): the named connection.
    protected function resolveConnection(?string $database): Connection {
        return $this->connections->connection($database)->writer();
    }
}
