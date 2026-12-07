namespace Hacklar;

use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\QueuePauseEvent;

final class QueuePauseEvents {
    public Dispatcher<QueuePauseEvent> $dispatcher;

    public function __construct() {
        $this->dispatcher = new Dispatcher<QueuePauseEvent>();
    }
}
