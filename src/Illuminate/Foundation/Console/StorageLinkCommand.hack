namespace Illuminate\Foundation\Console;

use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application;
use type Hacklar\OptionType;

/**
 * Laravel's storage:link. The links come from filesystems.links in a
 * bound configuration repository when there is one, otherwise from the
 * constructor, otherwise public/storage to storage/app/public as in
 * Laravel.
 */
final class StorageLinkCommand extends \Illuminate\Console\Command {
    /* HAKANA_IGNORE[UnusedOptionalParameter] Applications can pass their links. */
    public function __construct(
        private Application $laravel,
        private ?dict<string, string> $links = null,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'storage:link [--relative] [--force]',
            0,
            0,
            dict['relative' => OptionType::FLAG, 'force' => OptionType::FLAG],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $relative = $this->option('relative') is nonnull;
        $files = new Filesystem();

        foreach ($this->links() as $link => $target) {
            if (
                \file_exists($link) &&
                !$this->isRemovableSymlink(
                    $link,
                    $this->option('force') is nonnull,
                )
            ) {
                await $this->components
                    ->error('The ['.$link.'] link already exists.');
                continue;
            }

            if (\is_link($link)) {
                $files->delete($link);
            }

            if ($relative) {
                $files->relativeLink($target, $link);
            } else {
                $files->link($target, $link);
            }

            await $this->components->info(
                'The ['.$link.'] link has been connected to ['.$target.'].',
            );
        }
    }

    // Get the symbolic links that are configured for the application.
    protected function links(): dict<string, string> {
        return \HackCompat\Foundation\StorageLinks::configured(
            $this->laravel,
            $this->links,
        );
    }

    // Determine if the provided path is a symlink that can be removed.
    protected function isRemovableSymlink(string $link, bool $force): bool {
        return \is_link($link) && $force;
    }
}
