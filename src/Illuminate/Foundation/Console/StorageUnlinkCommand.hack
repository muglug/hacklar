namespace Illuminate\Foundation\Console;

use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application;

// Laravel's storage:unlink, over the links storage:link creates.
final class StorageUnlinkCommand extends \Illuminate\Console\Command {
    /* HAKANA_IGNORE[UnusedOptionalParameter] Applications can pass their links. */
    public function __construct(
        private Application $laravel,
        private ?dict<string, string> $links = null,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'storage:unlink',
            0,
            0,
            dict[],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $files = new Filesystem();
        foreach ($this->links() as $link => $_target) {
            if (!\file_exists($link) || !\is_link($link)) {
                continue;
            }

            $files->delete($link);

            await $this->components
                ->info('The ['.$link.'] link has been deleted.');
        }
    }

    // Get the symbolic links that are configured for the application.
    protected function links(): dict<string, string> {
        return \HackCompat\Foundation\StorageLinks::configured(
            $this->laravel,
            $this->links,
        );
    }
}
