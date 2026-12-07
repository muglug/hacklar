namespace Hacklar;

use type Hacklar\Events\Dispatcher;

final class ModelEvents {
    public Dispatcher<ModelLifecycleEvent> $dispatcher;

    public function __construct() {
        $this->dispatcher = new Dispatcher<ModelLifecycleEvent>();
    }
}
