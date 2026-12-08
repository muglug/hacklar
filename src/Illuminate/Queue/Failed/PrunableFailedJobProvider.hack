namespace Illuminate\Queue\Failed;

interface PrunableFailedJobProvider {
    public function prune(\DateTimeInterface $before): Awaitable<int>;
}
