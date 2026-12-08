namespace Illuminate\Database\Console\Concerns;

use namespace HH\Lib\{C, Str};

/**
 * Laravel's InteractsWithPooledConnections: a console command uses a
 * connection's "<name>::direct" endpoint when it has one. Only PostgreSQL
 * connections have one, so the named connection is used as it is unless
 * a "::direct" connection was registered for it.
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait InteractsWithPooledConnections {
    protected function resolveDirectConnectionIfPossible(
        \Illuminate\Database\DatabaseManager $connections,
        ?string $database,
    ): \Hacklar\ReadWriteConnection {
        $name = $database is null || $database === ''
            ? $connections->getDefaultConnection()
            : $database;
        $connection = $connections->connection($name);
        $direct = $name.'::direct';
        return $connection->writer()->hasDirectConnection() &&
            !C\any(
                vec['::read', '::write', '::direct'],
                $suffix ==> Str\ends_with($name, $suffix),
            ) &&
            C\contains_key($connections->getConnections(), $direct)
            ? $connections->connection($direct)
            : $connection;
    }
}
