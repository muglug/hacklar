namespace Hacklar\Foundation\Bootstrap;

use type \Hacklar\Foundation\Application;

final class BootProviders extends \Hacklar\Bootstrapper {
    <<__Override>>
    public function bootstrap(Application $app): void {
        $app->boot();
    }
}
