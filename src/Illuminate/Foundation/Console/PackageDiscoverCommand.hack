namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Foundation\{Application, PackageManifest};

/**
 * Laravel's package:discover. Packages are installed in code and the
 * package manifest is computed on read, so there is nothing to build;
 * the command removes the cached provider manifest, which the provider
 * repository writes again on the next boot, and lists the discovered
 * packages of the bound PackageManifest
 * (ApplicationBuilder::withPackageManifest() binds it).
 */
final class PackageDiscoverCommand extends \Illuminate\Console\Command {
    public function __construct(private Application $laravel) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'package:discover',
            0,
            0,
            dict[],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        await $this->components->info('Discovering packages');

        $cache = $this->laravel->getCachedServicesPath();
        if ($cache is nonnull && \is_file($cache)) \unlink($cache);

        $packages = $this->laravel->bound<PackageManifest>()
            ? Vec\keys($this->laravel->make<PackageManifest>()->manifest())
            : vec[];
        foreach ($packages as $description) {
            await $this->components->task($description);
        }
        if (!C\is_empty($packages)) await $this->newLine();
    }
}
