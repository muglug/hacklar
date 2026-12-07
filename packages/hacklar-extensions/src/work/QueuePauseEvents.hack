namespace Hacklar;

use type Hacklar\Events\Dispatcher;
use type Hacklar\Queue\QueuePauseEvent;

final class QueuePauseEvents {
    public Dispatcher<QueuePauseEvent> $dispatcher;

    public function __construct() {
        $this->dispatcher = new Dispatcher<QueuePauseEvent>();
    }
}
