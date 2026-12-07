namespace Illuminate\Queue\Failed;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Exposes the Laravel failed-job pruning contract. */
interface PrunableFailedJobProvider {
    public function prune(\DateTimeInterface $before): Awaitable<int>;
}
