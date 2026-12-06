namespace Lara;

use type Illuminate\Events\Dispatcher;
use type Illuminate\Foundation\Events\Terminating;
use type Illuminate\Foundation\Http\Events\RequestHandled;

case type HttpLifecycleEvent = RequestHandled | Terminating;

final class HttpLifecycleEvents {
    public Dispatcher<HttpLifecycleEvent> $dispatcher;

    public function __construct() {
        $this->dispatcher = new Dispatcher<HttpLifecycleEvent>();
    }
}
