namespace Illuminate\Foundation\Console;

use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\OutputStyle;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Events\MaintenanceModeDisabled;
use type Hacklar\{CommandFailed, MaintenanceModeEvents};

final class UpCommand extends \Illuminate\Console\Command {
    public function __construct(private Application $app) {}

    public function register(Artisan $artisan): void {
        $artisan->interactive('up', 0, 0, ($_args, $io) ==> $this->handle($io));
    }

    public async function handle(OutputStyle $io): Awaitable<void> {
        $this->setOutput($io);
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
