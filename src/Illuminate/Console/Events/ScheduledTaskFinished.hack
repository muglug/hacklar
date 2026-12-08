namespace Illuminate\Console\Events;

use type Illuminate\Console\Scheduling\Event;

// $runtime is in seconds, rounded to hundredths.
final class ScheduledTaskFinished {
    public function __construct(public Event $task, public float $runtime) {}
}
