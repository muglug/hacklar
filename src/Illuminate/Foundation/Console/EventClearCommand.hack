namespace Illuminate\Foundation\Console;

use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application;

/**
 * Laravel's event:clear: removes the events cache file. Nothing here writes
 * that file (events are registered in code, so there is no event:cache),
 * but the path and the command are kept, as optimize:clear runs it.
 */
final class EventClearCommand extends \Illuminate\Console\Command {
    protected string $description = 'Clear all cached events and listeners';

    public function __construct(
        private Filesystem $files,
        private Application $laravel,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'event:clear',
            0,
            0,
            dict[],
            $input ==> $this->handle($input),
        );
        $artisan->describe('event:clear', $this->description);
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $this->files->delete($this->laravel->getCachedEventsPath());

        await $this->components->info('Cached events cleared successfully.');
    }
}
