namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{Str, Vec};
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Events\PublishingStubs;
use type Hacklar\OptionType;

/**
 * Laravel's stub:publish: copies the generator stubs into the
 * application's stubs/ directory, where the make:* commands look first.
 * The stubs are the Hack stubs in this directory; the database and
 * routing stubs Laravel also publishes are not ported. Listeners of the
 * PublishingStubs event can add stubs, as in Laravel.
 */
final class StubPublishCommand extends \Illuminate\Console\Command {
    public function __construct(private Application $laravel) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'stub:publish [--existing] [--force]',
            0,
            0,
            dict['existing' => OptionType::FLAG, 'force' => OptionType::FLAG],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $stubsPath = $this->laravel->basePath('stubs');
        if (!\is_dir($stubsPath)) {
            (new Filesystem())->makeDirectory($stubsPath, 0755, true);
        }

        $existing = $this->option('existing') is nonnull;
        $force = $this->option('force') is nonnull;
        $event = new PublishingStubs(self::stubs());
        await $event->dispatch();

        foreach ($event->stubs as $from => $to) {
            $to = $stubsPath.
                \DIRECTORY_SEPARATOR.
                Str\trim_left($to, \DIRECTORY_SEPARATOR);
            if (
                (!$existing && (!\file_exists($to) || $force)) ||
                ($existing && \file_exists($to))
            ) {
                \file_put_contents($to, \file_get_contents($from));
            }
        }

        await $this->components->info('Stubs published successfully.');
    }

    // Hack-only: the stubs to publish, by source path.
    private static function stubs(): dict<string, string> {
        $entries = \scandir(__DIR__.'/stubs');
        invariant($entries is vec<_>, 'Cannot list the stubs');
        $names = Vec\sort(Vec\filter(
            Vec\map($entries, $name ==> (string)$name),
            $name ==> Str\ends_with($name, '.stub'),
        ));
        $stubs = dict[];
        foreach ($names as $name) {
            $stubs[__DIR__.'/stubs/'.$name] = $name;
        }
        return $stubs;
    }
}
