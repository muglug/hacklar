namespace Illuminate\Queue\Failed;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Exposes the Laravel failed-job count contract. */
interface CountableFailedJobProvider {
    public function count(
        ?string $connection = null,
        ?string $queue = null,
    ): Awaitable<int>;
}
