namespace Illuminate\Console\Events;

use type Illuminate\Console\Scheduling\Event;

// $runtime is in seconds, rounded to hundredths, when the task started.
final class ScheduledTaskFailed {
    public function __construct(
        public Event $task,
        public \Throwable $exception,
        public ?float $runtime = null,
    ) {}
}
