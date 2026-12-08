namespace Illuminate\Foundation\Console;

use namespace HH\Lib\Str;
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application;
use type Hacklar\OptionType;

/**
 * Laravel's lang:publish: copies the framework's English language files
 * into lang/en. They are JSON files here, as Hack cannot include PHP
 * arrays at run time.
 */
final class LangPublishCommand extends \Illuminate\Console\Command {
    public function __construct(private Application $laravel) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'lang:publish [--existing] [--force]',
            0,
            0,
            dict['existing' => OptionType::FLAG, 'force' => OptionType::FLAG],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $langPath = $this->laravel->basePath('lang/en');
        if (!\is_dir($langPath)) {
            (new Filesystem())->makeDirectory($langPath, 0755, true);
        }

        $source = \dirname(\dirname(__DIR__)).'/Translation/lang/en/';
        $stubs = dict[
            $source.'auth.json' => 'auth.json',
            $source.'pagination.json' => 'pagination.json',
            $source.'passwords.json' => 'passwords.json',
            $source.'validation.json' => 'validation.json',
        ];

        $existing = $this->option('existing') is nonnull;
        $force = $this->option('force') is nonnull;
        foreach ($stubs as $from => $to) {
            $to = $langPath.
                \DIRECTORY_SEPARATOR.
                Str\trim_left($to, \DIRECTORY_SEPARATOR);
            if (
                (!$existing && (!\file_exists($to) || $force)) ||
                ($existing && \file_exists($to))
            ) {
                \file_put_contents($to, \file_get_contents($from));
            }
        }

        await $this->components->info('Language files published successfully.');
    }
}
