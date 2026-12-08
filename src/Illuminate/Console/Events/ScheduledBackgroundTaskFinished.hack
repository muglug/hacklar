namespace Illuminate\Console\Events;

use type Illuminate\Console\Scheduling\Event;

final class ScheduledBackgroundTaskFinished {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public Event $task,
    ) {}
}
