namespace Hacklar\Test\Laravel\Integration\Console;

use namespace HH\Lib\Str;
use type Illuminate\Encryption\Encrypter;

/**
 * Port of laravel/framework tests/Integration/Console/EnvironmentEncryptCommandTest.php.
 *
 * Hack differences:
 * - Each test runs over its own temporary base directory with the real
 *   Filesystem (see EnvironmentCommandTestCase), in place of upstream's
 *   ArrayFilesystem swapped in with File::swap(). Upstream's checks of
 *   the fake's writes and deletes check the files on disk: a file that
 *   must not be written keeps its contents and modification time, or is
 *   still missing, and a pruned file is gone.
 * - Options are command-line tokens ('--force', '--key=...').
 * - The blob is decrypted with decrypt(), which unserializes, as
 *   upstream's is.
 */
final class EnvironmentEncryptCommandTest extends EnvironmentCommandTestCase {
    const string KEY = 'ANvVbPbE0tWMHpUySh6liY4WaCmAYKXP';

    <<__Override>>
    protected function setUp(): void {
        $this->putFile('.env', 'APP_NAME=Laravel');
    }

    public async function testItFailsWithInvalidCipherFails(): Awaitable<void> {
        await $this->artisan('env:encrypt', vec['--cipher=invalid'])
            ->expectsQuestion(
                'What encryption key would you like to use?',
                'generate',
            )
            ->expectsOutputToContain('Unsupported cipher')
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env.encrypted');
    }

    public async function testItFailsUsingCipherWithInvalidKey(
    ): Awaitable<void> {
        await $this->artisan(
            'env:encrypt',
            vec['--cipher=aes-128-cbc', '--key=invalid'],
        )
            ->expectsOutputToContain('incorrect key length')
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env.encrypted');
    }

    public async function testItGeneratesTheCorrectFileWhenUsingEnvironment(
    ): Awaitable<void> {
        $this->putFile('.env.production', 'APP_NAME=Laravel');

        await $this->artisan('env:encrypt', vec['--env=production'])
            ->expectsQuestion(
                'What encryption key would you like to use?',
                'generate',
            )
            ->expectsOutputToContain('.env.production.encrypted')
            ->assertExitCode(0)
            ->run();

        self::assertFileExists($this->basePath('.env.production.encrypted'));
        $this->assertNotWritten('.env.encrypted');
    }

    public async function testItGeneratesTheCorrectFileWhenNotUsingEnvironment(
    ): Awaitable<void> {
        await $this->artisan('env:encrypt')
            ->expectsQuestion(
                'What encryption key would you like to use?',
                'generate',
            )
            ->expectsOutputToContain('.env.encrypted')
            ->assertExitCode(0)
            ->run();

        self::assertFileExists($this->basePath('.env.encrypted'));
        self::assertFileExists($this->basePath('.env'));
    }

    public async function testItFailsWhenEnvironmentFileCannotBeFound(
    ): Awaitable<void> {
        $this->files->delete($this->basePath('.env'));

        await $this->artisan('env:encrypt')
            ->expectsOutputToContain('Environment file not found.')
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env.encrypted');
    }

    public async function testItFailsWhenEncryptionFileExists(
    ): Awaitable<void> {
        $this->putFile('.env.encrypted', 'existing');

        await $this->artisan('env:encrypt')
            ->expectsQuestion(
                'What encryption key would you like to use?',
                'generate',
            )
            ->expectsOutputToContain(
                'Encrypted environment file already exists.',
            )
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env.encrypted', 'existing');
    }

    public async function testItGeneratesTheEncryptionFileWhenForcing(
    ): Awaitable<void> {
        $this->putFile('.env.encrypted', 'existing');

        await $this->artisan('env:encrypt', vec['--force'])
            ->expectsQuestion(
                'What encryption key would you like to use?',
                'generate',
            )
            ->expectsOutputToContain('.env.encrypted')
            ->assertExitCode(0)
            ->run();

        self::assertNotSame('existing', $this->contents('.env.encrypted'));
    }

    public async function testItReencryptsReadableValuesWithANewKeyWhenForcing(
    ): Awaitable<void> {
        $oldEncrypter = new Encrypter(Str\repeat('x', 32), 'AES-256-CBC');

        $this->putFile('.env', 'DB_PASSWORD=1');
        $this->putFile(
            '.env.encrypted',
            'DB_PASSWORD='.$oldEncrypter->encryptString('1')."\n",
        );

        await $this->artisan(
            'env:encrypt',
            vec['--readable', '--force', '--key='.self::KEY],
        )
            ->assertExitCode(0)
            ->run();

        $encryptedOutput = $this->contents('.env.encrypted');

        $encrypter = new Encrypter(self::KEY, 'AES-256-CBC');
        self::assertSame(
            '1',
            $encrypter->decryptString(Str\strip_prefix(
                Str\trim_right($encryptedOutput),
                'DB_PASSWORD=',
            )),
        );
    }

    public async function testItEncryptsWithGivenKeyAndDisplaysIt(
    ): Awaitable<void> {
        await $this->artisan('env:encrypt', vec['--key='.self::KEY])
            ->expectsOutputToContain('Environment successfully encrypted')
            ->expectsOutputToContain(self::KEY)
            ->expectsOutputToContain('.env.encrypted')
            ->assertExitCode(0)
            ->run();

        $encrypter = new Encrypter(self::KEY, 'AES-256-CBC');
        self::assertSame(
            'APP_NAME=Laravel',
            $encrypter->decrypt($this->contents('.env.encrypted')),
        );
    }

    public async function testItEncryptsWithGivenGeneratedBase64KeyAndDisplaysIt(
    ): Awaitable<void> {
        $key = Encrypter::generateKey('AES-256-CBC');

        await $this
            ->artisan('env:encrypt', vec['--key=base64:'.\base64_encode($key)])
            ->expectsOutputToContain('Environment successfully encrypted')
            ->expectsOutputToContain('base64:'.\base64_encode($key))
            ->expectsOutputToContain('.env.encrypted')
            ->assertExitCode(0)
            ->run();

        $encrypter = new Encrypter($key, 'AES-256-CBC');
        self::assertSame(
            'APP_NAME=Laravel',
            $encrypter->decrypt($this->contents('.env.encrypted')),
        );
    }

    public async function testItEncryptsInReadableFormat(): Awaitable<void> {
        $this->putFile('.env', "APP_NAME=Laravel\nAPP_ENV=local");

        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->expectsOutputToContain('Environment successfully encrypted')
            ->assertExitCode(0)
            ->run();

        $lines = $this->encryptedLines();

        self::assertCount(2, $lines);
        self::assertTrue(Str\starts_with($lines[0], 'APP_NAME='));
        self::assertTrue(Str\starts_with($lines[1], 'APP_ENV='));
    }

    public async function testItSkipsCommentsAndBlankLinesInReadableFormat(
    ): Awaitable<void> {
        $this->putFile('.env', "# Comment\nAPP_NAME=Laravel\n\nAPP_ENV=local");

        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->expectsOutputToContain('Environment successfully encrypted')
            ->assertExitCode(0)
            ->run();

        $lines = $this->encryptedLines();

        // Comments and blank lines are skipped
        self::assertCount(2, $lines);
        self::assertTrue(Str\starts_with($lines[0], 'APP_NAME='));
        self::assertTrue(Str\starts_with($lines[1], 'APP_ENV='));
    }

    public async function testItEncryptsMultiLineValuesInReadableFormat(
    ): Awaitable<void> {
        $this->putFile(
            '.env',
            "APP_TEST_1=\"line1\nline2\nline3\"\n".
            "APP_TEST_2=\"línea1\nlìnea2\nlïne3\"",
        );

        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->expectsOutputToContain('Environment successfully encrypted')
            ->assertExitCode(0)
            ->run();

        // Verify structure
        $lines = $this->encryptedLines();
        self::assertCount(2, $lines);
        self::assertTrue(Str\starts_with($lines[0], 'APP_TEST_1='));
        self::assertTrue(Str\starts_with($lines[1], 'APP_TEST_2='));

        // Quotes are preserved, accented characters are preserved
        self::assertSame(
            "\"line1\nline2\nline3\"",
            $this->decryptValue($lines[0], 'APP_TEST_1='),
        );
        self::assertSame(
            "\"línea1\nlìnea2\nlïne3\"",
            $this->decryptValue($lines[1], 'APP_TEST_2='),
        );
    }

    public async function testItEncryptsVariableReferencesInReadableFormat(
    ): Awaitable<void> {
        $this->putFile(
            '.env',
            "APP_TEST_1=\${APP_TEST}\nAPP_TEST_2=\"\${APP_TEST}\"",
        );

        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->expectsOutputToContain('Environment successfully encrypted')
            ->assertExitCode(0)
            ->run();

        // Verify structure
        $lines = $this->encryptedLines();
        self::assertCount(2, $lines);
        self::assertTrue(Str\starts_with($lines[0], 'APP_TEST_1='));
        self::assertTrue(Str\starts_with($lines[1], 'APP_TEST_2='));

        // Unquoted value preserved as-is, quoted value includes quotes
        self::assertSame(
            '${APP_TEST}',
            $this->decryptValue($lines[0], 'APP_TEST_1='),
        );
        self::assertSame(
            '"${APP_TEST}"',
            $this->decryptValue($lines[1], 'APP_TEST_2='),
        );
    }

    public async function testItSkipsInvalidEnvLinesInReadableFormat(
    ): Awaitable<void> {
        $this->putFile(
            '.env',
            "APP_TEST_1=valid\nAPP_TEST_2\nAPP_TEST_3=also_valid",
        );

        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->expectsOutputToContain('Environment successfully encrypted')
            ->assertExitCode(0)
            ->run();

        // Verify structure - invalid line (APP_TEST_2 without =) is skipped
        $lines = $this->encryptedLines();
        self::assertCount(2, $lines);
        self::assertTrue(Str\starts_with($lines[0], 'APP_TEST_1='));
        self::assertTrue(Str\starts_with($lines[1], 'APP_TEST_3='));

        self::assertSame(
            'valid',
            $this->decryptValue($lines[0], 'APP_TEST_1='),
        );
        self::assertSame(
            'also_valid',
            $this->decryptValue($lines[1], 'APP_TEST_3='),
        );
    }

    public async function testItEncryptsSpecialCharactersInReadableFormat(
    ): Awaitable<void> {
        $this->putFile(
            '.env',
            "NAME_1=\"Máximus\"\nNAME_2=M'aximus\n".
            "NAME_3=\"M'aximus Decimus Meridius\"",
        );

        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->expectsOutputToContain('Environment successfully encrypted')
            ->assertExitCode(0)
            ->run();

        // Verify structure
        $lines = $this->encryptedLines();
        self::assertCount(3, $lines);
        self::assertTrue(Str\starts_with($lines[0], 'NAME_1='));
        self::assertTrue(Str\starts_with($lines[1], 'NAME_2='));
        self::assertTrue(Str\starts_with($lines[2], 'NAME_3='));

        // Quoted values include the quotes, unquoted values are as-is
        self::assertSame(
            '"Máximus"',
            $this->decryptValue($lines[0], 'NAME_1='),
        );
        self::assertSame("M'aximus", $this->decryptValue($lines[1], 'NAME_2='));
        self::assertSame(
            "\"M'aximus Decimus Meridius\"",
            $this->decryptValue($lines[2], 'NAME_3='),
        );
    }

    public async function testItCanRemoveTheOriginalFile(): Awaitable<void> {
        await $this->artisan('env:encrypt', vec['--prune'])
            ->expectsQuestion(
                'What encryption key would you like to use?',
                'generate',
            )
            ->expectsOutputToContain('.env.encrypted')
            ->assertExitCode(0)
            ->run();

        self::assertFileExists($this->basePath('.env.encrypted'));
        self::assertFileDoesNotExist($this->basePath('.env'));
    }

    public async function testItEncryptsWithInteractivelyGivenKeyAndDisplaysIt(
    ): Awaitable<void> {
        await $this->artisan('env:encrypt')
            ->expectsQuestion(
                'What encryption key would you like to use?',
                'ask',
            )
            ->expectsQuestion('What is the encryption key?', self::KEY)
            ->expectsOutputToContain('Environment successfully encrypted')
            ->expectsOutputToContain(self::KEY)
            ->expectsOutputToContain('.env.encrypted')
            ->assertExitCode(0)
            ->run();

        $encrypter = new Encrypter(self::KEY, 'AES-256-CBC');
        self::assertSame(
            'APP_NAME=Laravel',
            $encrypter->decrypt($this->contents('.env.encrypted')),
        );
    }

    // explode("\n", rtrim(<the encrypted file>)).
    private function encryptedLines(): vec<string> {
        return
            Str\split(Str\trim_right($this->contents('.env.encrypted')), "\n");
    }

    // Decrypt the value after the given NAME= prefix with the test key.
    private function decryptValue(string $line, string $prefix): string {
        return (new Encrypter(self::KEY, 'AES-256-CBC'))
            ->decryptString(Str\slice($line, Str\length($prefix)));
    }
}

<<__EntryPoint>>
async function laravel_integration_console_environment_encrypt_command_test(
): Awaitable<void> {
    await (new EnvironmentEncryptCommandTest())->run();
}
