namespace Hacklar;

use type Hacklar\Events\Dispatcher;
use type Hacklar\Foundation\Events\{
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
