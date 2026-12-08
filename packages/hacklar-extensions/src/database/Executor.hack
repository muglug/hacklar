namespace Hacklar;
interface Executor {
    public function dialect(): \Hacklar\Dialect;
    public function execute(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult>;
}
