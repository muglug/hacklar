namespace Illuminate\Foundation\Console;

use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Foundation\Application;

/**
 * Laravel's clear-compiled: removes the cached provider manifest (when a
 * cache path is configured) and the packages cache file.
 */
final class ClearCompiledCommand extends \Illuminate\Console\Command {
    public function __construct(private Application $laravel) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'clear-compiled',
            0,
            0,
            dict[],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $servicesPath = $this->laravel->getCachedServicesPath();
        if ($servicesPath is nonnull && \is_file($servicesPath)) {
            \unlink($servicesPath);
        }

        $packagesPath = $this->laravel->getCachedPackagesPath();
        if (\is_file($packagesPath)) {
            \unlink($packagesPath);
        }

        await $this->components->info(
            'Compiled services and packages files removed successfully.',
        );
    }
}
