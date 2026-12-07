namespace Hacklar\Foundation\Console;

use type Hacklar\Console\Application as Artisan;
use type Hacklar\Console\OutputStyle;
use type Hacklar\Foundation\Application;
use type Hacklar\Foundation\Events\MaintenanceModeDisabled;
use type Hacklar\{CommandFailed, MaintenanceModeEvents};

final class UpCommand {
    public function __construct(private Application $app) {}

    public function register(Artisan $artisan): void {
        $artisan->interactive('up', 0, 0, ($_args, $io) ==> $this->handle($io));
    }

    public async function handle(OutputStyle $io): Awaitable<void> {
        try {
            $mode = $this->app->maintenanceMode();
            $active = await $mode->active();
            if (!$active) {
                await $io->line('Application is already up.');
                return;
            }
            await $mode->deactivate();
            await $this->app
                ->service<MaintenanceModeEvents>()
                ->dispatcher
                ->dispatch(new MaintenanceModeDisabled());
        } catch (\Exception $error) {
            throw new CommandFailed(
                'Failed to disable maintenance mode: '.$error->getMessage().'.',
                1,
                $error,
            );
        }
        await $io->line('Application is now live.');
    }
}
