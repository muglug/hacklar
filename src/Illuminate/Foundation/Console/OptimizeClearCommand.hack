namespace Illuminate\Foundation\Console;

use namespace HH\Lib\Dict;
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Console\View\TaskResult;
use type Illuminate\Support\ServiceProvider;
use type Hacklar\OptionType;

/**
 * Laravel's optimize:clear. Like optimize, it skips the tasks whose
 * commands the application does not register (event:clear and
 * route:clear here).
 */
final class OptimizeClearCommand extends \Illuminate\Console\Command {
    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'optimize:clear [--except=KEYS]',
            0,
            0,
            dict['except' => OptionType::VALUE],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        await $this->components->info('Clearing cached bootstrap files.');

        $tasks = OptimizeCommand::tasks(
            $this->getOptimizeClearTasks(),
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

    // Get the commands that should be run to clear the "optimization" files.
    public function getOptimizeClearTasks(): dict<string, string> {
        return Dict\merge(
            dict[
                'config' => 'config:clear',
                'cache' => 'cache:clear',
                'compiled' => 'clear-compiled',
                'events' => 'event:clear',
                'routes' => 'route:clear',
                'views' => 'view:clear',
            ],
            ServiceProvider::$optimizeClearCommands,
        );
    }
}
