namespace Illuminate\Foundation\Console;

use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application;

/**
 * Laravel's route:clear: removes the route cache file. Nothing here writes
 * that file (routes are closures registered in code, so there is no
 * route:cache), but the path and the command are kept, as optimize:clear
 * runs it.
 */
final class RouteClearCommand extends \Illuminate\Console\Command {
    protected string $description = 'Remove the route cache file';

    public function __construct(
        private Filesystem $files,
        private Application $laravel,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'route:clear',
            0,
            0,
            dict[],
            $input ==> $this->handle($input),
        );
        $artisan->describe('route:clear', $this->description);
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $this->files->delete($this->laravel->getCachedRoutesPath());

        await $this->components->info('Route cache cleared successfully.');
    }
}
