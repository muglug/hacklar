namespace Illuminate\Foundation\Console;

use namespace HH\Lib\Dict;
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Console\View\TaskResult;
use type Illuminate\Support\ServiceProvider;
use type Hacklar\OptionType;

/**
 * Laravel's reload: runs queue:restart, schedule:interrupt and the
 * commands packages register with ServiceProvider::reloads(). Like
 * optimize, it skips the commands the application does not register.
 * Options are long only (--except, not -e).
 */
final class ReloadCommand extends \Illuminate\Console\Command {
    protected string $description = 'Reload running services';

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'reload [--except=EXCEPT]',
            0,
            0,
            dict['except' => OptionType::VALUE],
            $input ==> $this->handle($input),
        );
        $artisan->describe('reload', $this->description);
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        await $this->components->info('Reloading services.');

        $tasks = OptimizeCommand::tasks(
            $this->getReloadTasks(),
            $this->option('except'),
            $this->getApplication(),
        );
        foreach ($tasks as $description => $command) {
            await $this->components->task(
                $description,
                async () ==> {
                    $status = await $this->callSilently($command);
                    return $status === 0
                        ? TaskResult::Success
                        : TaskResult::Failure;
                },
            );
        }

        await $this->newLine();
    }

    // Get the commands that should be run to reload services.
    public function getReloadTasks(): dict<string, string> {
        return Dict\merge(
            dict[
                'queue' => 'queue:restart',
                'schedule' => 'schedule:interrupt',
            ],
            ServiceProvider::$reloadCommands,
        );
    }
}
