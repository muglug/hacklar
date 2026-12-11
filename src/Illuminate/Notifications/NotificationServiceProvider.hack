namespace Illuminate\Notifications;

use type Illuminate\Contracts\Notifications\{
    Dispatcher as DispatcherContract,
    Factory as FactoryContract,
};
use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's Illuminate\Notifications\NotificationServiceProvider: binds
 * the ChannelManager as the notification Dispatcher and Factory. Laravel's
 * boot() registers and publishes its Blade mail templates under
 * notifications::; views are XHP, and the mail channel renders
 * MailMessage itself, so there are no templates to register.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class NotificationServiceProvider extends ServiceProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->app->withServices($services ==> {
            $services->singleton<ChannelManager>(
                $container ==> new ChannelManager($container),
            );
            $services->bind<DispatcherContract>(
                $container ==> $container->get<ChannelManager>(),
            );
            $services->bind<FactoryContract>(
                $container ==> $container->get<ChannelManager>(),
            );
        });
    }
}
