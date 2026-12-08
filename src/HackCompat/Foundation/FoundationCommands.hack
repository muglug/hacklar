namespace HackCompat\Foundation;

use type Illuminate\Console\Application as Artisan;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application;
use namespace Illuminate\Foundation\Console;

/**
 * The framework's Artisan commands, which Laravel's ArtisanServiceProvider
 * registers from its command lists. The application registers them on
 * its console application; commands are built here directly, as Hack
 * cannot construct them from class names.
 */
abstract final class FoundationCommands {
    public static function register(
        Application $app,
        Artisan $console,
        ?\Hacklar\MaintenanceModeView $maintenanceView = null,
    ): void {
        $files = new Filesystem();
        (new Console\DownCommand($app, $maintenanceView))->register($console);
        (new Console\UpCommand($app))->register($console);
        (new Console\VendorPublishCommand($app))->register($console);

        (new Console\AboutCommand($app))->register($console);
        (new Console\ChannelListCommand($app))->register($console);
        (new Console\ClearCompiledCommand($app))->register($console);
        (new Console\ConfigClearCommand($files, $app))->register($console);
        (new Console\ConfigShowCommand($app))->register($console);
        (new Console\DevCommand($app))->register($console);
        (new Console\DevListCommand())->register($console);
        (new Console\DocsCommand($app))->register($console);
        (new Console\EnvironmentCommand($app))->register($console);
        (new Console\EnvironmentDecryptCommand($files, $app))
            ->register($console);
        (new Console\EnvironmentEncryptCommand($files, $app))
            ->register($console);
        (new Console\EventClearCommand($files, $app))->register($console);
        (new Console\KeyGenerateCommand($app))->register($console);
        (new Console\LangPublishCommand($app))->register($console);
        (new Console\OptimizeClearCommand())->register($console);
        (new Console\OptimizeCommand())->register($console);
        (new Console\PackageDiscoverCommand($app))->register($console);
        (new Console\ReloadCommand())->register($console);
        (new Console\RouteClearCommand($files, $app))->register($console);
        (new Console\RouteListCommand($app->router()))->register($console);
        (new Console\ServeCommand($app))->register($console);
        (new Console\StorageLinkCommand($app))->register($console);
        (new Console\StorageUnlinkCommand($app))->register($console);
        (new Console\StubPublishCommand($app))->register($console);
        (new Console\ViewClearCommand($files, $app))->register($console);

        (new Console\CastMakeCommand($files, $app))->register($console);
        (new Console\ChannelMakeCommand($files, $app))->register($console);
        (new Console\ClassMakeCommand($files, $app))->register($console);
        (new Console\ComponentMakeCommand($files, $app))->register($console);
        (new Console\ConsoleMakeCommand($files, $app))->register($console);
        (new Console\EnumMakeCommand($files, $app))->register($console);
        (new Console\EventMakeCommand($files, $app))->register($console);
        (new Console\ExceptionMakeCommand($files, $app))->register($console);
        (new Console\InterfaceMakeCommand($files, $app))->register($console);
        (new Console\JobMakeCommand($files, $app))->register($console);
        (new Console\JobMiddlewareMakeCommand($files, $app))
            ->register($console);
        (new Console\ListenerMakeCommand($files, $app))->register($console);
        (new Console\MailMakeCommand($files, $app))->register($console);
        (new Console\ModelMakeCommand($files, $app))->register($console);
        (new Console\NotificationMakeCommand($files, $app))
            ->register($console);
        (new Console\ObserverMakeCommand($files, $app))->register($console);
        (new Console\PolicyMakeCommand($files, $app))->register($console);
        (new Console\ProviderMakeCommand($files, $app))->register($console);
        (new Console\RequestMakeCommand($files, $app))->register($console);
        (new Console\ResourceMakeCommand($files, $app))->register($console);
        (new Console\RuleMakeCommand($files, $app))->register($console);
        (new Console\ScopeMakeCommand($files, $app))->register($console);
        (new Console\TestMakeCommand($files, $app))->register($console);
        (new Console\TraitMakeCommand($files, $app))->register($console);
        (new Console\ViewMakeCommand($files, $app))->register($console);
        (new \Illuminate\Routing\Console\ControllerMakeCommand($files, $app))
            ->register($console);
        (new \Illuminate\Routing\Console\MiddlewareMakeCommand($files, $app))
            ->register($console);
        (
            new \Illuminate\Database\Console\Factories\FactoryMakeCommand(
                $files,
                $app,
            )
        )->register($console);
        (new \Illuminate\Database\Console\Seeds\SeederMakeCommand($files, $app))
            ->register($console);
    }
}
