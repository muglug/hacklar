namespace Hacklar;

use type Illuminate\Events\Dispatcher;

final class ModelEvents {
    public Dispatcher<ModelLifecycleEvent> $dispatcher;

    public function __construct() {
        $this->dispatcher = new Dispatcher<ModelLifecycleEvent>();
    }
}
