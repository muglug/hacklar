namespace Illuminate\Foundation\Queue;

/**
 * Laravel's Queueable trait for application jobs: the Bus Dispatchable,
 * InteractsWithQueue, Bus Queueable and SerializesModels traits together.
 * Queued payloads here are explicit (toQueuedCommand()); a job stores and
 * restores its models with SerializesModels' getSerializedPropertyValue()
 * and getRestoredPropertyValue().
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait Queueable {
    use \Illuminate\Foundation\Bus\Dispatchable;
    use \Illuminate\Queue\InteractsWithQueue;
    use \Illuminate\Bus\Queueable;
    use \Illuminate\Queue\SerializesModels;
}
