namespace Illuminate\Foundation\Bootstrap;

use type \Illuminate\Foundation\Application;

final class BootProviders extends \Lara\Bootstrapper {
    <<__Override>>
    public function bootstrap(Application $app): void {
        $app->boot();
    }
}
