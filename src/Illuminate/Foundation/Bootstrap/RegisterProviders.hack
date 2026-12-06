namespace Illuminate\Foundation\Bootstrap;

use type \Illuminate\Foundation\Application;

final class RegisterProviders extends \Hacklar\Bootstrapper {
    <<__Override>>
    public function bootstrap(Application $app): void {
        $app->registerConfiguredProviders();
    }
}
