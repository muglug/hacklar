namespace Illuminate\Foundation\Console;

use namespace HH\Lib\Str;
use type HackCompat\Foundation\EnvironmentFileLines;
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Encryption\Encrypter;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application;
use type Illuminate\Support\Env;
use type Hacklar\OptionType;

/**
 * Laravel's env:decrypt. Hack differences:
 * - The key prompt goes through the command's OutputStyle (secret()) in
 *   place of Laravel Prompts.
 * - Readable files are read with HackCompat\Foundation\
 *   EnvironmentFileLines, which stands in for phpdotenv's Lines.
 * - Failures are raised with fail(), as in Laravel; the console prints
 *   the message.
 */
final class EnvironmentDecryptCommand extends \Illuminate\Console\Command {
    protected string $description = 'Decrypt an environment file';

    public function __construct(
        protected Filesystem $files,
        protected Application $laravel,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'env:decrypt [--key=KEY] [--cipher=CIPHER] [--env=ENV] [--force] [--path=PATH] [--filename=FILENAME]',
            0,
            0,
            dict[
                'key' => OptionType::VALUE,
                'cipher' => OptionType::VALUE,
                'env' => OptionType::VALUE,
                'force' => OptionType::FLAG,
                'path' => OptionType::VALUE,
                'filename' => OptionType::VALUE,
            ],
            $input ==> $this->handle($input),
        );
        $artisan->describe('env:decrypt', $this->description);
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $key = $this->option('key') ?? '';
        if ($key === '') $key = Env::get('LARAVEL_ENV_ENCRYPTION_KEY', '');

        if ($key === '' && $this->getOutput()->interactive) {
            $key = await $this->secret('What is the decryption key?');
        }

        if ($key === '') {
            $this->fail('A decryption key is required.');
        }

        $cipher = $this->option('cipher') ?? '';
        if ($cipher === '') $cipher = 'AES-256-CBC';

        $key = $this->parseKey($key);

        $env = $this->option('env') ?? '';
        $encryptedFile = (
            $env !== ''
                ? \Illuminate\Support\Str::finish(
                    $this->laravel->environmentPath(),
                    \DIRECTORY_SEPARATOR,
                ).
                '.env.'.
                $env
                : $this->laravel->environmentFilePath()
        ).
            '.encrypted';

        $outputFile = $this->outputFilePath();

        if (Str\ends_with($outputFile, '.encrypted')) {
            $this->fail('Invalid filename.');
        }

        if (!$this->files->exists($encryptedFile)) {
            $this->fail('Encrypted environment file not found.');
        }

        if (
            $this->files->exists($outputFile) && $this->option('force') is null
        ) {
            $this->fail('Environment file already exists.');
        }

        try {
            $encrypter = new Encrypter($key, $cipher);

            $encryptedContents = $this->files->get($encryptedFile);

            $decrypted = $this->isReadableFormat($encryptedContents)
                ? $this->decryptReadableFormat($encryptedContents, $encrypter)
                : (string)$encrypter->decrypt($encryptedContents);

            $this->files->put($outputFile, $decrypted);
        } catch (\Exception $e) {
            $this->fail($e->getMessage());
        }

        await $this->components->info('Environment successfully decrypted.');

        await $this->components->twoColumnDetail('Decrypted file', $outputFile);

        await $this->newLine();
    }

    // Determine if the given contents are in readable format.
    protected function isReadableFormat(string $contents): bool {
        return !Encrypter::appearsEncrypted($contents);
    }

    // Decrypt the environment file from readable format.
    protected function decryptReadableFormat(
        string $contents,
        Encrypter $encrypter,
    ): string {
        $result = '';

        foreach (
            EnvironmentFileLines::process(
                EnvironmentFileLines::split($contents),
            ) as $entry
        ) {
            $pos = Str\search($entry, '=');

            if ($pos is null) {
                continue;
            }

            $name = Str\slice($entry, 0, $pos);
            $encryptedValue = Str\slice($entry, $pos + 1);

            $result .=
                $name.'='.$encrypter->decryptString($encryptedValue)."\n";
        }

        return $result;
    }

    // Parse the encryption key.
    protected function parseKey(string $key): string {
        if (Str\starts_with($key, 'base64:')) {
            $key = (string)\base64_decode(Str\strip_prefix($key, 'base64:'));
        }

        return $key;
    }

    // Get the output file path that should be used for the command.
    protected function outputFilePath(): string {
        $path = $this->option('path') ?? '';
        $path = \Illuminate\Support\Str::finish(
            $path !== '' ? $path : $this->laravel->environmentPath(),
            \DIRECTORY_SEPARATOR,
        );

        $env = $this->option('env') ?? '';
        $outputFile = $this->option('filename') ?? '';
        if ($outputFile === '')
            $outputFile = '.env'.($env !== '' ? '.'.$env : '');
        $outputFile = Str\trim_left($outputFile, \DIRECTORY_SEPARATOR);

        return $path.$outputFile;
    }
}
