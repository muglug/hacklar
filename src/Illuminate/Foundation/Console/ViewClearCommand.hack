namespace Illuminate\Foundation\Console;

use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application;

/**
 * Laravel's view:clear. Blade is not ported, so nothing compiles views;
 * the command empties storage/framework/views, Laravel's compiled view
 * path, for files other tools leave there. A missing directory is not an
 * error, where Laravel throws when view.compiled is unset.
 */
final class ViewClearCommand extends \Illuminate\Console\Command {
    public function __construct(
        private Filesystem $files,
        private Application $laravel,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'view:clear',
            0,
            0,
            dict[],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $path = $this->laravel->storagePath('framework/views');

        foreach ($this->files->glob($path.'/*') ?? vec[] as $view) {
            if ($this->files->isDirectory($view)) {
                $this->files->deleteDirectory($view);
            } else {
                $this->files->delete($view);
            }
        }

        await $this->components->info('Compiled views cleared successfully.');
    }
}
