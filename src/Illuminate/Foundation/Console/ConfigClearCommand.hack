namespace Illuminate\Foundation\Console;

use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application;

/**
 * Laravel's config:clear: removes the configuration cache file. Nothing
 * here writes that file (configuration is typed per service, so there is
 * no config:cache), but the path and configurationIsCached() are kept.
 */
final class ConfigClearCommand extends \Illuminate\Console\Command {
    public function __construct(
        private Filesystem $files,
        private Application $laravel,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'config:clear',
            0,
            0,
            dict[],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $this->files->delete($this->laravel->getCachedConfigPath());

        await $this->components
            ->info('Configuration cache cleared successfully.');
    }
}
