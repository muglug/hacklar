namespace Hacklar;

use type Illuminate\Events\Dispatcher;
use type Illuminate\Foundation\Events\{DiagnosingHealth, Terminating};
use type Illuminate\Foundation\Http\Events\RequestHandled;

case type HttpLifecycleEvent = RequestHandled | Terminating;

final class HttpLifecycleEvents {
    public Dispatcher<HttpLifecycleEvent> $dispatcher;
    public Dispatcher<DiagnosingHealth> $diagnostics;

    public function __construct() {
        $this->dispatcher = new Dispatcher<HttpLifecycleEvent>();
        $this->diagnostics = new Dispatcher<DiagnosingHealth>();
    }
}
