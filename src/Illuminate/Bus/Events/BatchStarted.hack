namespace Illuminate\Bus\Events;

// Laravel's BatchStarted event: the batch's first job was processed.
final class BatchStarted {
    // Create a new event instance.
    public function __construct(public \Illuminate\Bus\Batch $batch) {}
}
