namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{C, Str};
use type HackCompat\Foundation\EnvironmentFileLines;
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Encryption\Encrypter;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application;
use type Hacklar\OptionType;

// An entry of a readable encrypted environment file.
type EncryptedEnvironmentEntry = shape(
    'name' => string,
    'value' => string,
    'encrypted' => string,
);

/**
 * Laravel's env:encrypt. Hack differences:
 * - The key and key-source prompts go through the command's OutputStyle
 *   (secret() and select()) in place of Laravel Prompts.
 * - Environment entries are read with HackCompat\Foundation\
 *   EnvironmentFileLines, which stands in for phpdotenv's Lines.
 * - Failures are raised with fail(), as in Laravel; the console prints
 *   the message.
 */
final class EnvironmentEncryptCommand extends \Illuminate\Console\Command {
    protected string $description = 'Encrypt an environment file';

    public function __construct(
        protected Filesystem $files,
        protected Application $laravel,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'env:encrypt [--key=KEY] [--cipher=CIPHER] [--env=ENV] [--readable] [--prune] [--force]',
            0,
            0,
            dict[
                'key' => OptionType::VALUE,
                'cipher' => OptionType::VALUE,
                'env' => OptionType::VALUE,
                'readable' => OptionType::FLAG,
                'prune' => OptionType::FLAG,
                'force' => OptionType::FLAG,
            ],
            $input ==> $this->handle($input),
        );
        $artisan->describe('env:encrypt', $this->description);
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $cipher = $this->option('cipher') ?? '';
        if ($cipher === '') $cipher = 'AES-256-CBC';

        $env = $this->option('env') ?? '';
        $environmentFile = $env !== ''
            ? \Illuminate\Support\Str::finish(
                $this->laravel->environmentPath(),
                \DIRECTORY_SEPARATOR,
            ).
            '.env.'.
            $env
            : $this->laravel->environmentFilePath();

        $encryptedFile = $environmentFile.'.encrypted';

        if (!$this->files->exists($environmentFile)) {
            $this->fail('Environment file not found.');
        }

        $encryptedFileExists = $this->files->exists($encryptedFile);

        $readable = $this->option('readable') is nonnull;
        $force = $this->option('force') is nonnull;
        $preserve = $readable && $encryptedFileExists && !$force;

        $key = $this->option('key');
        if ($key === '') $key = null;
        $interactive = $this->getOutput()->interactive;

        if ($key is null && $interactive && $preserve) {
            $key = await $this->secret('What is the encryption key?');
        } else if ($key is null && $interactive) {
            $ask = await $this->getOutput()->select(
                'What encryption key would you like to use?',
                vec[
                    shape(
                        'value' => 'generate',
                        'label' => 'Generate a random encryption key',
                    ),
                    shape(
                        'value' => 'ask',
                        'label' => 'Provide an encryption key',
                    ),
                ],
                'generate',
            );

            if ($ask === 'ask') {
                $key = await $this->secret('What is the encryption key?');
            }
        }

        if ($preserve && ($key is null || $key === '')) {
            $this->fail(
                'The existing encryption key is required to update the encrypted environment file.',
            );
        }

        $keyPassed = $key is nonnull;

        if ($key is null) {
            $key = Encrypter::generateKey($cipher);
        }

        if ($encryptedFileExists && !$force && !$preserve) {
            $this->fail('Encrypted environment file already exists.');
        }

        try {
            $encrypter = new Encrypter($this->parseKey($key), $cipher);

            $contents = $this->files->get($environmentFile);

            $previous = $preserve ? $this->files->get($encryptedFile) : null;

            $encrypted = $readable
                ? $this->encryptWhileMaintainingReadability(
                    $contents,
                    $encrypter,
                    $previous,
                )
                : $encrypter->encrypt($contents);

            if ($encrypted !== $previous) {
                $written = $this->files->put($encryptedFile, $encrypted);

                if ($written is null) {
                    $this->fail(
                        'Unable to write the encrypted environment file.',
                    );
                }
            }
        } catch (\Hacklar\CommandFailed $e) {
            throw $e;
        } catch (\Exception $e) {
            $this->fail($e->getMessage());
        }

        if ($this->option('prune') is nonnull) {
            $this->files->delete($environmentFile);
        }

        await $this->components->info('Environment successfully encrypted.');

        await $this->components->twoColumnDetail(
            'Key',
            $keyPassed ? $key : 'base64:'.\base64_encode($key),
        );
        await $this->components->twoColumnDetail('Cipher', $cipher);
        await $this->components
            ->twoColumnDetail('Encrypted file', $encryptedFile);

        await $this->newLine();
    }

    // Encrypt the environment file in readable format.
    protected function encryptWhileMaintainingReadability(
        string $contents,
        Encrypter $encrypter,
        ?string $previous = null,
    ): string {
        $result = '';
        $existing = dict[];
        $previousOutput = '';

        foreach (
            $previous is null
                ? vec[]
                : $this->readEncryptedEntries($previous, $encrypter) as $entry
        ) {
            $existing[$entry['name']] ??= dict[];
            $existing[$entry['name']][C\count($existing[$entry['name']])] =
                $entry;
            $previousOutput .= $entry['name'].'='.$entry['encrypted']."\n";
        }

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
            $value = Str\slice($entry, $pos + 1);

            $existingEntry = null;

            foreach ($existing[$name] ?? dict[] as $index => $candidate) {
                if ($candidate['value'] === $value) {
                    $existingEntry = $candidate;
                    unset($existing[$name][$index]);

                    break;
                }
            }

            $result .= $name.
                '='.
                (
                    $existingEntry is nonnull
                        ? $existingEntry['encrypted']
                        : $encrypter->encryptString($value)
                ).
                "\n";
        }

        return $previous is nonnull && $result === $previousOutput
            ? $previous
            : $result;
    }

    // Authenticate the existing readable entries, preserving order and
    // duplicate names.
    protected function readEncryptedEntries(
        string $contents,
        Encrypter $encrypter,
    ): vec<EncryptedEnvironmentEntry> {
        if (Encrypter::appearsEncrypted($contents)) {
            $this->fail(
                'The existing encrypted environment file is not in readable format. Use --force to overwrite it.',
            );
        }

        $entries = vec[];

        foreach (EnvironmentFileLines::split($contents) as $index => $line) {
            if (
                Str\trim($line) === '' ||
                Str\starts_with(Str\trim_left($line), '#')
            ) {
                continue;
            }

            $pos = Str\search($line, '=');

            if ($pos is null || $pos === 0) {
                $this->fail(
                    'Invalid encrypted environment entry on line '.
                    ($index + 1).
                    '.',
                );
            }

            $encrypted = Str\slice($line, $pos + 1);

            try {
                $value = $encrypter->decryptString($encrypted);
            } catch (\Exception $_) {
                $this->fail(
                    'Unable to decrypt the encrypted environment entry on line '.
                    ($index + 1).
                    '.',
                );
            }

            $entries[] = shape(
                'name' => Str\slice($line, 0, $pos),
                'value' => $value,
                'encrypted' => $encrypted,
            );
        }

        return $entries;
    }

    // Parse the encryption key.
    protected function parseKey(string $key): string {
        if (Str\starts_with($key, 'base64:')) {
            $key = (string)\base64_decode(Str\strip_prefix($key, 'base64:'));
        }

        return $key;
    }
}
