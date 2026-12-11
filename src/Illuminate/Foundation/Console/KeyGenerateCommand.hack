namespace Illuminate\Foundation\Console;

use namespace HH\Lib\Str;
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Encryption\Encrypter;
use type Illuminate\Foundation\Application;
use type Hacklar\{EncryptionConfig, OptionType};

/**
 * Laravel's key:generate. Configuration is read from the environment, so
 * the current key is APP_KEY and the cipher is the configured encryption
 * cipher; after writing the .env file the command updates the process
 * environment, where Laravel sets config('app.key'). A prohibited
 * command warns and does nothing, as Laravel's returns.
 */
final class KeyGenerateCommand extends \Illuminate\Console\Command {
    use \Illuminate\Console\ConfirmableTrait;
    use \Illuminate\Console\Prohibitable;

    public function __construct(private Application $laravel) {}

    public function getLaravel(): Application {
        return $this->laravel;
    }

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'key:generate [--show] [--force]',
            0,
            0,
            dict['show' => OptionType::FLAG, 'force' => OptionType::FLAG],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        if (await $this->isProhibited()) return;
        $key = $this->generateRandomKey();

        if ($this->option('show') is nonnull) {
            await $this->line($key, 'comment');
            return;
        }

        // Next, we will replace the application key in the environment file
        // so it is automatically setup for this developer.
        $written = await $this->setKeyInEnvironmentFile($key);
        if (!$written) {
            return;
        }

        \putenv('APP_KEY='.$key);

        await $this->components->info('Application key set successfully.');
    }

    // Generate a random key for the application.
    protected function generateRandomKey(): string {
        return 'base64:'.
            \base64_encode(
                Encrypter::generateKey(EncryptionConfig::configuredCipher()),
            );
    }

    // Set the application key in the environment file.
    protected async function setKeyInEnvironmentFile(
        string $key,
    ): Awaitable<bool> {
        $currentKey = self::currentKey();

        if (Str\length($currentKey) !== 0) {
            $confirmed = await $this->confirmToProceed();
            if (!$confirmed) return false;
        }

        return await $this->writeNewEnvironmentFileWith($key);
    }

    // Write a new environment file with the given key.
    protected async function writeNewEnvironmentFileWith(
        string $key,
    ): Awaitable<bool> {
        $path = $this->laravel->environmentFilePath();
        $input = \is_file($path) ? \file_get_contents($path) as string : null;
        $replaced = $input is string
            ? \preg_replace(
                $this->keyReplacementPattern(),
                'APP_KEY='.$key,
                $input,
            )
            : null;

        if ($replaced === $input || !($replaced is string)) {
            $environment = \HH\global_get('_ENV');
            if (
                $environment is dict<_, _> &&
                \HH\idx($environment, 'APP_KEY') is nonnull
            ) {
                await $this->components->error(
                    'Unable to set application key. APP_KEY is already present in the environment.',
                );
            } else {
                await $this->components->error(
                    'Unable to set application key. No APP_KEY variable was found in the .env file.',
                );
            }

            return false;
        }

        \file_put_contents($path, $replaced);

        return true;
    }

    // Get a regex pattern that will match env APP_KEY with any random key.
    protected function keyReplacementPattern(): string {
        $escaped = \preg_quote('='.self::currentKey(), '/');

        return '/^APP_KEY'.$escaped.'/m';
    }

    // Hack-only: the configured key, from the environment.
    private static function currentKey(): string {
        $key = \getenv('APP_KEY');
        return $key is string ? $key : '';
    }
}
