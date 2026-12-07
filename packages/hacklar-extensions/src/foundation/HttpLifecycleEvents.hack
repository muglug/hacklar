namespace Hacklar;

use type Hacklar\Events\Dispatcher;
use type Hacklar\Foundation\Events\{DiagnosingHealth, Terminating};
use type Hacklar\Foundation\Http\Events\RequestHandled;

case type HttpLifecycleEvent = RequestHandled | Terminating;

final class HttpLifecycleEvents {
    public Dispatcher<HttpLifecycleEvent> $dispatcher;
    public Dispatcher<DiagnosingHealth> $diagnostics;

    public function __construct() {
        $this->dispatcher = new Dispatcher<HttpLifecycleEvent>();
        $this->diagnostics = new Dispatcher<DiagnosingHealth>();
    }
}
