namespace Hacklar;

use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\WorkerEvent;

final class WorkerEvents {
    public Dispatcher<WorkerEvent> $dispatcher;

    public function __construct() {
        $this->dispatcher = new Dispatcher<WorkerEvent>();
    }
}
