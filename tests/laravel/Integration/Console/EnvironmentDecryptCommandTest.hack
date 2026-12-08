namespace Hacklar\Test\Laravel\Integration\Console;

use namespace HH\Lib\Str;
use type Illuminate\Encryption\Encrypter;

/**
 * Port of laravel/framework tests/Integration/Console/EnvironmentDecryptCommandTest.php.
 *
 * Hack differences:
 * - Each test runs over its own temporary base directory with the real
 *   Filesystem (see EnvironmentCommandTestCase), in place of upstream's
 *   ArrayFilesystem swapped in with File::swap(). Upstream's checks of
 *   the fake's writes check the files on disk: a file that must not be
 *   written keeps its contents and modification time, or is still
 *   missing.
 * - The --path tests write to a directory inside the base directory where
 *   upstream's fake takes /tmp, so nothing is written outside it.
 * - The key from the environment is set with putenv(), as Env::get()
 *   reads getenv(), where upstream sets $_SERVER.
 * - Options are command-line tokens ('--force', '--key=...').
 */
final class EnvironmentDecryptCommandTest extends EnvironmentCommandTestCase {
    public async function testItFailsWithInvalidCipherFails(): Awaitable<void> {
        $this->putFile('.env.encrypted', 'encrypted');

        await $this->artisan(
            'env:decrypt',
            vec['--cipher=invalid', '--key=abcdefghijklmnop'],
        )
            ->expectsOutputToContain('Unsupported cipher')
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env');
    }

    public async function testItFailsUsingCipherWithInvalidKey(
    ): Awaitable<void> {
        $this->putFile('.env.encrypted', 'encrypted');

        await $this->artisan(
            'env:decrypt',
            vec['--cipher=aes-128-cbc', '--key=invalid'],
        )
            ->expectsOutputToContain('incorrect key length')
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env');
    }

    public async function testItFailsWhenEncryptionFileCannotBeFound(
    ): Awaitable<void> {
        $this->putFile('.env.encrypted', 'encrypted');
        $this->putFile('.env', 'existing');

        await $this->artisan('env:decrypt', vec['--key=secret-key'])
            ->expectsOutputToContain('Environment file already exists.')
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env', 'existing');
    }

    public async function testItFailsWhenEnvironmentFileExists(
    ): Awaitable<void> {
        await $this->artisan('env:decrypt', vec['--key=secret-key'])
            ->expectsOutputToContain('Encrypted environment file not found.')
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env');
    }

    public async function testItGeneratesTheEnvironmentFileWithGeneratedKey(
    ): Awaitable<void> {
        $key = Encrypter::generateKey('AES-256-CBC');
        $this->putFile(
            '.env.encrypted',
            (new Encrypter($key, 'AES-256-CBC'))->encrypt('APP_NAME=Laravel'),
        );
        $this->putFile('.env', 'existing');

        await $this->artisan(
            'env:decrypt',
            vec['--force', '--key=base64:'.\base64_encode($key)],
        )
            ->expectsOutputToContain('Environment successfully decrypted.')
            ->assertExitCode(0)
            ->run();

        self::assertSame('APP_NAME=Laravel', $this->contents('.env'));
    }

    public async function testItGeneratesTheEnvironmentFileWithUserProvidedKey(
    ): Awaitable<void> {
        $this->putFile(
            '.env.encrypted',
            (new Encrypter('abcdefghijklmnop', 'aes-128-gcm'))
                ->encrypt('APP_NAME="Laravel Two"'),
        );

        await $this->artisan(
            'env:decrypt',
            vec['--cipher=aes-128-gcm', '--key=abcdefghijklmnop'],
        )
            ->expectsOutputToContain('Environment successfully decrypted.')
            ->assertExitCode(0)
            ->run();

        self::assertSame('APP_NAME="Laravel Two"', $this->contents('.env'));
    }

    public async function testItGeneratesTheEnvironmentFileWithKeyFromEnvironment(
    ): Awaitable<void> {
        \putenv('LARAVEL_ENV_ENCRYPTION_KEY=ponmlkjihgfedcbaponmlkjihgfedcba');

        try {
            $this->putFile(
                '.env.encrypted',
                (
                    new Encrypter(
                        'ponmlkjihgfedcbaponmlkjihgfedcba',
                        'AES-256-CBC',
                    )
                )
                    ->encrypt('APP_NAME="Laravel Three"'),
            );

            await $this->artisan('env:decrypt')
                ->expectsOutputToContain('Environment successfully decrypted.')
                ->assertExitCode(0)
                ->run();

            self::assertSame(
                'APP_NAME="Laravel Three"',
                $this->contents('.env'),
            );
        } finally {
            \putenv('LARAVEL_ENV_ENCRYPTION_KEY');
        }
    }

    public async function testItGeneratesTheEnvironmentFileWhenForcing(
    ): Awaitable<void> {
        $this->putFile(
            '.env.encrypted',
            (new Encrypter('abcdefghijklmnop', 'aes-128-gcm'))
                ->encrypt('APP_NAME="Laravel Two"'),
        );
        $this->putFile('.env', 'existing');

        await $this->artisan(
            'env:decrypt',
            vec['--force', '--key=abcdefghijklmnop', '--cipher=aes-128-gcm'],
        )
            ->expectsOutputToContain('Environment successfully decrypted.')
            ->assertExitCode(0)
            ->run();

        self::assertSame('APP_NAME="Laravel Two"', $this->contents('.env'));
    }

    public async function testItDecryptsMultiLineEnvironmentCorrectly(
    ): Awaitable<void> {
        $contents = <<<'Text'
APP_NAME=Laravel
APP_ENV=local
APP_DEBUG=true
APP_URL=http://localhost

LOG_CHANNEL=stack
LOG_DEPRECATIONS_CHANNEL=null
LOG_LEVEL=debug

DB_CONNECTION=mysql
DB_HOST=127.0.0.1
DB_PORT=3306
DB_DATABASE=laravel
DB_USERNAME=root
DB_PASSWORD=
Text;

        $this->putFile(
            '.env.encrypted',
            (new Encrypter('abcdefghijklmnop', 'aes-128-gcm'))->encrypt(
                $contents,
            ),
        );
        $this->putFile('.env', 'existing');

        await $this->artisan(
            'env:decrypt',
            vec['--force', '--key=abcdefghijklmnop', '--cipher=aes-128-gcm'],
        )
            ->expectsOutputToContain('Environment successfully decrypted.')
            ->assertExitCode(0)
            ->run();

        self::assertSame($contents, $this->contents('.env'));
    }

    public async function testItWritesTheEnvironmentFileCustomFilename(
    ): Awaitable<void> {
        $this->putFile(
            '.env.production.encrypted',
            (new Encrypter('abcdefghijklmnopabcdefghijklmnop', 'AES-256-CBC'))
                ->encrypt('APP_NAME="Laravel Two"'),
        );

        await $this->artisan(
            'env:decrypt',
            vec[
                '--env=production',
                '--key=abcdefghijklmnopabcdefghijklmnop',
                '--filename=.env',
            ],
        )
            ->expectsOutputToContain('Environment successfully decrypted.')
            ->assertExitCode(0)
            ->run();

        self::assertSame('APP_NAME="Laravel Two"', $this->contents('.env'));
    }

    public async function testItWritesTheEnvironmentFileCustomPath(
    ): Awaitable<void> {
        $this->putFile(
            '.env.production.encrypted',
            (new Encrypter('abcdefghijklmnopabcdefghijklmnop', 'AES-256-CBC'))
                ->encrypt('APP_NAME="Laravel Two"'),
        );
        $path = $this->customPath();

        await $this->artisan(
            'env:decrypt',
            vec[
                '--env=production',
                '--key=abcdefghijklmnopabcdefghijklmnop',
                '--path='.$path,
            ],
        )
            ->expectsOutputToContain('Environment successfully decrypted.')
            ->assertExitCode(0)
            ->run();

        self::assertSame(
            'APP_NAME="Laravel Two"',
            $this->files->get($path.\DIRECTORY_SEPARATOR.'.env.production'),
        );
    }

    public async function testItWritesTheEnvironmentFileCustomPathAndFilename(
    ): Awaitable<void> {
        $this->putFile(
            '.env.production.encrypted',
            (new Encrypter('abcdefghijklmnopabcdefghijklmnop', 'AES-256-CBC'))
                ->encrypt('APP_NAME="Laravel Two"'),
        );
        $path = $this->customPath();

        await $this->artisan(
            'env:decrypt',
            vec[
                '--env=production',
                '--key=abcdefghijklmnopabcdefghijklmnop',
                '--filename=.env',
                '--path='.$path,
            ],
        )
            ->expectsOutputToContain('Environment successfully decrypted.')
            ->assertExitCode(0)
            ->run();

        self::assertSame(
            'APP_NAME="Laravel Two"',
            $this->files->get($path.\DIRECTORY_SEPARATOR.'.env'),
        );
    }

    public async function testItCannotOverwriteEncryptedFiles(
    ): Awaitable<void> {
        await $this->artisan(
            'env:decrypt',
            vec[
                '--env=production',
                '--key=abcdefghijklmnop',
                '--filename=.env.production.encrypted',
            ],
        )
            ->expectsOutputToContain('Invalid filename.')
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env.production.encrypted');

        await $this->artisan(
            'env:decrypt',
            vec[
                '--env=production',
                '--key=abcdefghijklmnop',
                '--filename=.env.staging.encrypted',
            ],
        )
            ->expectsOutputToContain('Invalid filename.')
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env.staging.encrypted');
    }

    public async function testItGeneratesTheEnvironmentFileWithInteractivelyUserProvidedKey(
    ): Awaitable<void> {
        $key = 'abcdefghijklmnop';
        $this->putFile(
            '.env.encrypted',
            (new Encrypter($key, 'aes-128-gcm'))->encrypt(
                'APP_NAME="Laravel Two"',
            ),
        );

        await $this->artisan('env:decrypt', vec['--cipher=aes-128-gcm'])
            ->expectsQuestion('What is the decryption key?', $key)
            ->expectsOutputToContain('Environment successfully decrypted.')
            ->assertExitCode(0)
            ->run();

        self::assertSame('APP_NAME="Laravel Two"', $this->contents('.env'));
    }

    public async function testItAutoDetectsAndDecryptsReadableFormat(
    ): Awaitable<void> {
        $key = 'abcdefghijklmnopabcdefghijklmnop';
        $encrypter = new Encrypter($key, 'AES-256-CBC');

        // Create readable format encrypted content
        $this->putFile(
            '.env.encrypted',
            'APP_NAME='.
            $encrypter->encryptString('Laravel').
            "\n".
            'APP_ENV='.
            $encrypter->encryptString('local'),
        );

        await $this->artisan('env:decrypt', vec['--key='.$key])
            ->expectsOutputToContain('Environment successfully decrypted.')
            ->assertExitCode(0)
            ->run();

        self::assertSame(
            "APP_NAME=Laravel\nAPP_ENV=local\n",
            $this->contents('.env'),
        );
    }

    public async function testItStillDecryptsBlobFormat(): Awaitable<void> {
        $key = 'abcdefghijklmnopabcdefghijklmnop';
        $encrypter = new Encrypter($key, 'AES-256-CBC');

        // Create blob format (entire file encrypted as one)
        $originalContent = "APP_NAME=Laravel\nAPP_ENV=local";
        $this->putFile('.env.encrypted', $encrypter->encrypt($originalContent));

        await $this->artisan('env:decrypt', vec['--key='.$key])
            ->expectsOutputToContain('Environment successfully decrypted.')
            ->assertExitCode(0)
            ->run();

        self::assertSame($originalContent, $this->contents('.env'));
    }

    public async function testItDecryptsBlobFormatWithNewlineInContent(
    ): Awaitable<void> {
        $key = 'abcdefghijklmnopabcdefghijklmnop';
        $encrypter = new Encrypter($key, 'AES-256-CBC');

        // Create blob format and inject a newline (simulating wrapped
        // base64)
        $originalContent = "APP_NAME=Laravel\nAPP_ENV=local";
        $encryptedContent = $encrypter->encrypt($originalContent);

        // Insert a newline in the middle of the base64 string
        $midpoint = (int)(Str\length($encryptedContent) / 2);
        $this->putFile(
            '.env.encrypted',
            Str\slice($encryptedContent, 0, $midpoint).
            "\n".
            Str\slice($encryptedContent, $midpoint),
        );

        await $this->artisan('env:decrypt', vec['--key='.$key])
            ->expectsOutputToContain('Environment successfully decrypted.')
            ->assertExitCode(0)
            ->run();

        self::assertSame($originalContent, $this->contents('.env'));
    }

    public async function testItDecryptsReadableFormatWithBase64Values(
    ): Awaitable<void> {
        $key = 'abcdefghijklmnopabcdefghijklmnop';
        $encrypter = new Encrypter($key, 'AES-256-CBC');

        // Create readable format with base64 value containing = signs
        $this->putFile(
            '.env.encrypted',
            'APP_KEY='.
            $encrypter->encryptString(
                'base64:Ge+W23u+VZI2tbrp5QCGWrsUuxgcD65i7jtTRR2ZqfY=',
            ).
            "\n".
            'APP_ENV='.
            $encrypter->encryptString('local'),
        );

        await $this->artisan('env:decrypt', vec['--key='.$key])
            ->expectsOutputToContain('Environment successfully decrypted.')
            ->assertExitCode(0)
            ->run();

        self::assertSame(
            "APP_KEY=base64:Ge+W23u+VZI2tbrp5QCGWrsUuxgcD65i7jtTRR2ZqfY=\nAPP_ENV=local\n",
            $this->contents('.env'),
        );
    }

    // The directory the --path tests write to, upstream's /tmp.
    private function customPath(): string {
        $path = $this->basePath('custom');
        $this->files->ensureDirectoryExists($path);
        return $path;
    }
}

<<__EntryPoint>>
async function laravel_integration_console_environment_decrypt_command_test(
): Awaitable<void> {
    await (new EnvironmentDecryptCommandTest())->run();
}
