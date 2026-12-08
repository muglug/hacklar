namespace Illuminate\Queue\Events;

// queue:monitor found a queue holding more jobs than its threshold.
final class QueueBusy {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public string $connectionName,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public string $queue,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public int $size,
    ) {}
}
