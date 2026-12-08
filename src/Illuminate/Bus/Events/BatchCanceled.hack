namespace Illuminate\Bus\Events;

// Laravel's BatchCanceled event, with the exception that caused it.
final class BatchCanceled {
    // Create a new event instance.
    public function __construct(
        public \Illuminate\Bus\Batch $batch,
        public ?\Throwable $exception = null,
    ) {}
}
