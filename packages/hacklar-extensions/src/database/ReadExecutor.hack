namespace Hacklar;

interface ReadExecutor extends \Hacklar\Executor {
    public function select(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult>;
}
