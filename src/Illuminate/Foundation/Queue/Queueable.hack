namespace Illuminate\Foundation\Queue;

/**
 * Laravel's Queueable trait for application jobs: the Bus Dispatchable,
 * InteractsWithQueue and Bus Queueable traits together. SerializesModels
 * is left out; queued payloads here are explicit (toQueuedCommand()).
 */
trait Queueable {
    use \Illuminate\Foundation\Bus\Dispatchable;
    use \Illuminate\Queue\InteractsWithQueue;
    use \Illuminate\Bus\Queueable;
}
