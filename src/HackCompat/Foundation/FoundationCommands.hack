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
        $console->addCommand(new Console\DownCommand($app, $maintenanceView));
        $console->addCommand(new Console\UpCommand($app));
        $console->addCommand(new Console\VendorPublishCommand($app));

        $console->addCommand(new Console\AboutCommand($app));
        $console->addCommand(new Console\ChannelListCommand($app));
        $console->addCommand(new Console\ClearCompiledCommand($app));
        $console->addCommand(new Console\ConfigClearCommand($files, $app));
        $console->addCommand(new Console\ConfigShowCommand($app));
        $console->addCommand(new Console\DevCommand($app));
        $console->addCommand(new Console\DevListCommand());
        $console->addCommand(new Console\DocsCommand($app));
        $console->addCommand(new Console\EnvironmentCommand($app));
        $console->addCommand(
            new Console\EnvironmentDecryptCommand($files, $app),
        );
        $console->addCommand(
            new Console\EnvironmentEncryptCommand($files, $app),
        );
        $console->addCommand(new Console\EventClearCommand($files, $app));
        $console->addCommand(new Console\KeyGenerateCommand($app));
        $console->addCommand(new Console\LangPublishCommand($app));
        $console->addCommand(new Console\OptimizeClearCommand());
        $console->addCommand(new Console\OptimizeCommand());
        $console->addCommand(new Console\PackageDiscoverCommand($app));
        $console->addCommand(new Console\ReloadCommand());
        $console->addCommand(new Console\RouteClearCommand($files, $app));
        $console->addCommand(new Console\RouteListCommand($app->router()));
        $console->addCommand(new Console\ServeCommand($app));
        $console->addCommand(new Console\StorageLinkCommand($app));
        $console->addCommand(new Console\StorageUnlinkCommand($app));
        $console->addCommand(new Console\StubPublishCommand($app));
        $console->addCommand(new Console\ViewClearCommand($files, $app));

        $console->addCommand(new Console\CastMakeCommand($files, $app));
        $console->addCommand(new Console\ChannelMakeCommand($files, $app));
        $console->addCommand(new Console\ClassMakeCommand($files, $app));
        $console->addCommand(new Console\ComponentMakeCommand($files, $app));
        $console->addCommand(new Console\ConsoleMakeCommand($files, $app));
        $console->addCommand(new Console\EnumMakeCommand($files, $app));
        $console->addCommand(new Console\EventMakeCommand($files, $app));
        $console->addCommand(new Console\ExceptionMakeCommand($files, $app));
        $console->addCommand(new Console\InterfaceMakeCommand($files, $app));
        $console->addCommand(new Console\JobMakeCommand($files, $app));
        $console->addCommand(
            new Console\JobMiddlewareMakeCommand($files, $app),
        );
        $console->addCommand(new Console\ListenerMakeCommand($files, $app));
        $console->addCommand(new Console\MailMakeCommand($files, $app));
        $console->addCommand(new Console\ModelMakeCommand($files, $app));
        $console->addCommand(new Console\NotificationMakeCommand($files, $app));
        $console->addCommand(new Console\ObserverMakeCommand($files, $app));
        $console->addCommand(new Console\PolicyMakeCommand($files, $app));
        $console->addCommand(new Console\ProviderMakeCommand($files, $app));
        $console->addCommand(new Console\RequestMakeCommand($files, $app));
        $console->addCommand(new Console\ResourceMakeCommand($files, $app));
        $console->addCommand(new Console\RuleMakeCommand($files, $app));
        $console->addCommand(new Console\ScopeMakeCommand($files, $app));
        $console->addCommand(new Console\TestMakeCommand($files, $app));
        $console->addCommand(new Console\TraitMakeCommand($files, $app));
        $console->addCommand(new Console\ViewMakeCommand($files, $app));
        $console->addCommand(
            new \Illuminate\Routing\Console\ControllerMakeCommand($files, $app),
        );
        $console->addCommand(
            new \Illuminate\Routing\Console\MiddlewareMakeCommand($files, $app),
        );
        (
            new \Illuminate\Database\Console\Factories\FactoryMakeCommand(
                $files,
                $app,
            )
        )->register($console);
        $console->addCommand(
            new \Illuminate\Database\Console\Seeds\SeederMakeCommand(
                $files,
                $app,
            ),
        );
    }
}
