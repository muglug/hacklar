namespace Hacklar;

use type Hacklar\Events\Dispatcher;
use type Hacklar\Queue\WorkerEvent;

final class WorkerEvents {
    public Dispatcher<WorkerEvent> $dispatcher;

    public function __construct() {
        $this->dispatcher = new Dispatcher<WorkerEvent>();
    }
}
