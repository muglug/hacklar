namespace Illuminate\Foundation\Providers;

use type Illuminate\Console\Application as Artisan;
use type Illuminate\Filesystem\Filesystem;
use namespace Illuminate\Foundation\Console;

/**
 * Laravel's ArtisanServiceProvider: the framework's Artisan commands.
 * Laravel binds each command class in the container (a register*Command
 * method per command) and hands the class names to Artisan; Hack cannot
 * construct commands from class names, so registerCommands() builds them
 * directly and adds them to the console application. The Foundation
 * Application's console singleton calls it when the console is built (so
 * register() binds nothing), passing the bound maintenance-mode view.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class ArtisanServiceProvider extends \Illuminate\Support\ServiceProvider {
    // Register the service provider: the commands are registered when the
    // console application is built (see registerCommands()).
    <<__Override>>
    public function register(): void {}

    // Register the given commands on the console application.
    public function registerCommands(
        Artisan $console,
        ?\Hacklar\MaintenanceModeView $maintenanceView = null,
    ): void {
        $app = $this->app;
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
