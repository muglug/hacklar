namespace Illuminate\Foundation\Bootstrap;

use namespace HH\Lib\C;
use type Illuminate\Foundation\Application;
use type Illuminate\Support\ServiceProvider;

final class RegisterProviders extends \Hacklar\Bootstrapper {
    // Providers every application registers after its configured ones.
    private static vec<class<ServiceProvider>> $merge = vec[];

    <<__Override>>
    public function bootstrap(Application $app): void {
        $this->mergeAdditionalProviders($app);
        $app->registerConfiguredProviders();
    }

    protected function mergeAdditionalProviders(Application $app): void {
        if (self::$merge !== vec[]) $app->configureProviders(self::$merge);
    }

    // Laravel also takes a bootstrap/providers.php path to require; Hack
    // applications list those providers in code, so only the list remains.
    public static function merge(vec<class<ServiceProvider>> $providers): void {
        foreach ($providers as $provider)
            if (!C\contains(self::$merge, $provider))
                self::$merge[] = $provider;
    }

    public static function flushState(): void {
        self::$merge = vec[];
    }
}
