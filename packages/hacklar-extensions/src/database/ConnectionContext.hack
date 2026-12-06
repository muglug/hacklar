namespace Hacklar;
// Async-local scopes let ordinary connection calls join the current transaction
// without admitting unrelated concurrent callers to that connection.
abstract final class ConnectionContext extends \HH\MemoAgnosticImplicitContext {
    const type TData = dict<string, \Hacklar\ConnectionScope>;
    const ctx CRun = [defaults];

    public static function current(
        \Hacklar\Driver $driver,
    ): ?\Hacklar\ConnectionScope {
        return (parent::get() ?? dict[])[\spl_object_hash($driver) as string] ??
            null;
    }

    public static function using<T>(
        \Hacklar\Driver $driver,
        \Hacklar\ConnectionScope $scope,
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        $scopes = parent::get() ?? dict[];
        $scopes[\spl_object_hash($driver) as string] = $scope;
        return parent::runWithAsync($scopes, $work);
    }
}
