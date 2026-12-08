namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Console\View\TaskResult;
use type Illuminate\Support\ServiceProvider;
use type Hacklar\OptionType;

/**
 * Laravel's optimize. It runs Laravel's tasks (config:cache, event:cache,
 * route:cache and view:cache) and the commands packages register with
 * ServiceProvider::optimizes(), skipping the commands this application
 * does not register: configuration is typed per service, events and
 * routes are registered in code and views are compiled into the HHVM
 * repo, so the framework registers none of the four.
 */
final class OptimizeCommand extends \Illuminate\Console\Command {
    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'optimize [--except=KEYS]',
            0,
            0,
            dict['except' => OptionType::VALUE],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        await $this->components
            ->info('Caching framework bootstrap, configuration, and metadata.');

        foreach (
            self::tasks(
                $this->getOptimizeTasks(),
                $this->option('except'),
                $this->getApplication(),
            ) as $description => $command
        ) {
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

    // Get the commands that should be run to optimize the framework.
    protected function getOptimizeTasks(): dict<string, string> {
        return Dict\merge(
            dict[
                'config' => 'config:cache',
                'events' => 'event:cache',
                'routes' => 'route:cache',
                'views' => 'view:cache',
            ],
            ServiceProvider::$optimizeCommands,
        );
    }

    // Hack-only: the tasks left after --except and the registered-command
    // filter, shared with optimize:clear.
    public static function tasks(
        dict<string, string> $tasks,
        ?string $except,
        ?Artisan $artisan,
    ): dict<string, string> {
        $exceptions = keyset(Vec\filter(
            Vec\map(Str\split($except ?? '', ','), $name ==> Str\trim($name)),
            $name ==> $name !== '',
        ));

        return Dict\filter_with_key(
            $tasks,
            ($key, $command) ==> !C\contains_key($exceptions, $key) &&
                !C\contains_key($exceptions, $command) &&
                ($artisan?->has($command) ?? false),
        );
    }
}
