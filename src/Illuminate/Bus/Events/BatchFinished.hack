namespace Illuminate\Bus\Events;

// Laravel's BatchFinished event: the batch's last pending job succeeded.
final class BatchFinished {
    // Create a new event instance.
    public function __construct(public \Illuminate\Bus\Batch $batch) {}
}
