namespace Illuminate\Console\Events;

use type Illuminate\Console\Scheduling\{Event, ScheduledTaskSkipReason};

final class ScheduledTaskSkipped {
    public function __construct(
        public Event $task,
        public ?ScheduledTaskSkipReason $reason = null,
    ) {}
}
