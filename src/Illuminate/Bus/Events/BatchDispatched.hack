namespace Illuminate\Bus\Events;

// Laravel's BatchDispatched event: a batch and its jobs were dispatched.
final class BatchDispatched {
    // Create a new event instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public function __construct(public \Illuminate\Bus\Batch $batch) {}
}
