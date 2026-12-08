namespace Illuminate\Queue\Failed;

interface CountableFailedJobProvider {
    public function count(
        ?string $connection = null,
        ?string $queue = null,
    ): Awaitable<int>;
}
