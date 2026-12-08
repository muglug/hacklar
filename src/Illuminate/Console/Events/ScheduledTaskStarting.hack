namespace Illuminate\Console\Events;

use type Illuminate\Console\Scheduling\Event;

final class ScheduledTaskStarting {
    public function __construct(public Event $task) {}
}
