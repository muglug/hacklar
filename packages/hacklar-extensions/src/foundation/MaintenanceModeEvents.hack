namespace Hacklar;

use type Illuminate\Events\Dispatcher;
use type Illuminate\Foundation\Events\{
    MaintenanceModeDisabled,
    MaintenanceModeEnabled,
};

case type MaintenanceModeEvent = MaintenanceModeEnabled
    | MaintenanceModeDisabled;

final class MaintenanceModeEvents {
    public Dispatcher<MaintenanceModeEvent> $dispatcher;

    public function __construct() {
        $this->dispatcher = new Dispatcher<MaintenanceModeEvent>();
    }
}
