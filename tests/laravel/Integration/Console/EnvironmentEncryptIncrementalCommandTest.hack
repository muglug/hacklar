namespace Hacklar\Test\Laravel\Integration\Console;

use namespace HH\Lib\Str;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Encryption\Encrypter;

/**
 * Port of laravel/framework tests/Integration/Console/EnvironmentEncryptIncrementalCommandTest.php.
 *
 * Hack differences:
 * - Each test runs over its own temporary base directory with the real
 *   Filesystem (see EnvironmentCommandTestCase), in place of upstream's
 *   ArrayFilesystem swapped in with File::swap(). Upstream's checks of
 *   the fake's writes and deletes check the files on disk: a file that
 *   must not be written keeps its contents and modification time, or is
 *   still missing, and a file that must not be pruned still exists.
 * - testItDoesNotPruneAfterAFailedWrite makes the write fail with a
 *   dangling .env.encrypted symlink into a missing directory (which
 *   exists() reports as missing), where upstream's fake refuses writes.
 * - testItRebuildsWithoutReadingTheBaselineWhenForced does not check that
 *   the baseline was never read, as the real Filesystem records no reads;
 *   the rest of the test is kept.
 * - Options are command-line tokens ('--readable', '--key=...'), and a
 *   false flag is left out.
 */
final class EnvironmentEncryptIncrementalCommandTest
    extends EnvironmentCommandTestCase {
    const string KEY = 'ANvVbPbE0tWMHpUySh6liY4WaCmAYKXP';

    private function seedFiles(
        ?string $originalContent,
        ?string $encryptedContent,
        string $env = '.env',
    ): void {
        if ($originalContent is nonnull) {
            $this->putFile($env, $originalContent);
        }

        if ($encryptedContent is nonnull) {
            $this->putFile($env.'.encrypted', $encryptedContent);
        }
    }

    private static function encrypter(): Encrypter {
        return new Encrypter(self::KEY, 'AES-256-CBC');
    }

    public async function testItChangesOnlyTheEditedValue(): Awaitable<void> {
        $encrypter = self::encrypter();
        $host = $encrypter->encryptString('localhost');
        $password = $encrypter->encryptString('1');
        $app = $encrypter->encryptString('production');
        $originalContent =
            "DB_HOST=localhost\nDB_PASSWORD=2\nAPP_ENV=production\n";

        $encryptedContent =
            "DB_HOST=$host\nDB_PASSWORD=$password\nAPP_ENV=$app\n";

        $this->seedFiles($originalContent, $encryptedContent);

        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->assertExitCode(0)
            ->run();

        $lines = Str\split($this->contents('.env.encrypted'), "\n");
        self::assertSame("DB_HOST=$host", $lines[0]);
        self::assertSame("APP_ENV=$app", $lines[2]);
        self::assertSame('', $lines[3]);
        $payload = Str\strip_prefix($lines[1], 'DB_PASSWORD=');
        self::assertNotSame($password, $payload);
        self::assertSame('2', $encrypter->decryptString($payload));
        self::assertFileExists($this->basePath('.env'));
    }

    public async function testItDoesNotWriteWhenRawValuesAreUnchanged(
    ): Awaitable<void> {
        $encrypter = self::encrypter();
        $originalContent = <<<'ENV'
DUP=1
DUP=2
MULTILINE="first
second"
REF="${DUP}"
EMPTY=

ENV;

        $multilineValue = "\"first\nsecond\"";

        $first = $encrypter->encryptString('1');
        $second = $encrypter->encryptString('2');
        $multiline = $encrypter->encryptString($multilineValue);
        $reference = $encrypter->encryptString('"${DUP}"');
        $empty = $encrypter->encryptString('');

        $encryptedContent = "DUP=$first\nDUP=$second\nMULTILINE=$multiline\n".
            "REF=$reference\nEMPTY=$empty\n";

        $this->seedFiles($originalContent, $encryptedContent);

        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->assertExitCode(0)
            ->run();

        $this->assertNotWritten('.env.encrypted', $encryptedContent);
    }

    public async function testItPreservesOccurrencesWhileAddingDeletingAndReordering(
    ): Awaitable<void> {
        $encrypter = self::encrypter();
        $first = $encrypter->encryptString('1');
        $second = $encrypter->encryptString('2');
        $removed = $encrypter->encryptString('secret');
        $originalContent = "NEW=3\nDUP=1\nDUP=changed\n";

        $encryptedContent = "DUP=$first\nREMOVED=$removed\nDUP=$second\n";

        $this->seedFiles($originalContent, $encryptedContent);
        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->assertExitCode(0)
            ->run();

        $encryptedOutput = $this->contents('.env.encrypted');

        $lines = Str\split($encryptedOutput, "\n");
        self::assertCount(4, $lines);
        self::assertSame(
            '3',
            $encrypter->decryptString(Str\strip_prefix($lines[0], 'NEW=')),
        );
        self::assertSame("DUP=$first", $lines[1]);
        self::assertSame(
            'changed',
            $encrypter->decryptString(Str\strip_prefix($lines[2], 'DUP=')),
        );
        self::assertStringNotContainsString('REMOVED=', $encryptedOutput);
    }

    public async function testItPreservesALaterDuplicateWhenAnEarlierDuplicateIsRemoved(
    ): Awaitable<void> {
        $encrypter = self::encrypter();
        $first = $encrypter->encryptString('1');
        $second = $encrypter->encryptString('2');

        $this->seedFiles("DUP=2\n", "DUP=$first\nDUP=$second\n");

        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->assertExitCode(0)
            ->run();

        self::assertSame("DUP=$second\n", $this->contents('.env.encrypted'));
    }

    public async function testItCreatesAMissingTargetForTheSelectedEnvironment(
    ): Awaitable<void> {
        $this->seedFiles("DB_PASSWORD=1\n", null, '.env.production');
        await $this->artisan(
            'env:encrypt',
            vec[
                '--readable',
                '--env=production',
                '--key=base64:'.\base64_encode(self::KEY),
            ],
        )
            ->assertExitCode(0)
            ->run();

        $encryptedOutput = $this->contents('.env.production.encrypted');

        self::assertSame(
            '1',
            self::encrypter()->decryptString(Str\strip_prefix(
                Str\trim_right($encryptedOutput),
                'DB_PASSWORD=',
            )),
        );
    }

    public async function testItTreatsQuoteChangesAsRawValueChanges(
    ): Awaitable<void> {
        $encrypter = self::encrypter();
        $old = $encrypter->encryptString('1');
        $this->seedFiles('DB_PASSWORD="1"', 'DB_PASSWORD='.$old."\n");
        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->assertExitCode(0)
            ->run();

        $encryptedOutput = $this->contents('.env.encrypted');

        self::assertSame(
            '"1"',
            $encrypter->decryptString(Str\strip_prefix(
                Str\trim_right($encryptedOutput),
                'DB_PASSWORD=',
            )),
        );
    }

    public async function testItCanDeleteAllEntries(): Awaitable<void> {
        $encrypter = self::encrypter();
        $this->seedFiles(
            '',
            'DB_PASSWORD='.$encrypter->encryptString('1')."\n",
        );
        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->assertExitCode(0)
            ->run();

        self::assertSame('', $this->contents('.env.encrypted'));
    }

    // Upstream's match over the invalid baseline kinds.
    private static function invalidBaseline(string $kind): string {
        $encrypter = self::encrypter();
        switch ($kind) {
            case 'blob':
                return $encrypter->encrypt("DB_PASSWORD=1\n");
            case 'wrong-key':
                return 'DB_PASSWORD='.
                    (new Encrypter(Str\repeat('x', 32), 'AES-256-CBC'))
                        ->encryptString('1');
            case 'wrong-cipher':
                return 'DB_PASSWORD='.
                    (new Encrypter(self::KEY, 'AES-256-GCM'))->encryptString(
                        '1',
                    );
            case 'malformed':
                return '<<<<<<< HEAD';
            case 'corrupt-deleted-entry':
                return 'REMOVED=invalid';
            default:
                invariant_violation('Unknown baseline %s', $kind);
        }
    }

    <<DataProvider('invalidBaselines')>>
    public async function testItRejectsInvalidBaselinesWithoutWritingOrPruning(
        string $kind,
    ): Awaitable<void> {
        $encryptedContent = self::invalidBaseline($kind);
        $this->seedFiles("DB_PASSWORD=1\n", $encryptedContent);

        await $this->artisan(
            'env:encrypt',
            vec['--readable', '--key='.self::KEY, '--prune'],
        )
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env.encrypted', $encryptedContent);
        self::assertFileExists($this->basePath('.env'));
    }

    public function invalidBaselines(): dict<string, vec<string>> {
        return dict[
            'blob' => vec['blob'],
            'wrong-key' => vec['wrong-key'],
            'wrong-cipher' => vec['wrong-cipher'],
            'malformed' => vec['malformed'],
            'corrupt-deleted-entry' => vec['corrupt-deleted-entry'],
        ];
    }

    <<DataProvider('forcedBaselines')>>
    public async function testItRebuildsWithoutReadingTheBaselineWhenForced(
        string $cipher,
        string $key,
    ): Awaitable<void> {
        $encrypter = self::encrypter();
        $first = $encrypter->encryptString('1');
        $second = $encrypter->encryptString('2');
        $originalContent = "FIRST=1\nSECOND=2\n";

        $encryptedContent = "FIRST=$first\nSECOND=$second\n";

        $this->seedFiles($originalContent, $encryptedContent);

        await $this->artisan(
            'env:encrypt',
            vec['--readable', '--force', '--cipher='.$cipher, '--key='.$key],
        )
            ->assertExitCode(0)
            ->run();

        $lines = Str\split($this->contents('.env.encrypted'), "\n");
        $encrypter = new Encrypter($key, $cipher);
        self::assertNotSame("FIRST=$first", $lines[0]);
        self::assertNotSame("SECOND=$second", $lines[1]);
        self::assertSame(
            '1',
            $encrypter->decryptString(Str\strip_prefix($lines[0], 'FIRST=')),
        );
        self::assertSame(
            '2',
            $encrypter->decryptString(Str\strip_prefix($lines[1], 'SECOND=')),
        );
    }

    public function forcedBaselines(): dict<string, vec<string>> {
        return dict[
            'same key and cipher' => vec['AES-256-CBC', self::KEY],
            'new key' => vec['AES-256-CBC', Str\repeat('x', 32)],
            'new cipher' => vec['AES-256-GCM', self::KEY],
        ];
    }

    <<DataProvider('invalidBaselines')>>
    public async function testItOverwritesInvalidBaselinesWhenForced(
        string $kind,
    ): Awaitable<void> {
        $this->seedFiles('DB_PASSWORD=1', self::invalidBaseline($kind));
        await $this->artisan(
            'env:encrypt',
            vec['--readable', '--force', '--key='.self::KEY],
        )
            ->assertExitCode(0)
            ->run();

        $encryptedOutput = $this->contents('.env.encrypted');

        self::assertSame(
            '1',
            self::encrypter()->decryptString(Str\strip_prefix(
                Str\trim_right($encryptedOutput),
                'DB_PASSWORD=',
            )),
        );
    }

    public async function testItRejectsAMissingSource(): Awaitable<void> {
        $this->seedFiles(null, 'existing');

        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->expectsOutputToContain('Environment file not found.')
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env.encrypted', 'existing');
    }

    public async function testItRequiresTheExistingKeyInsteadOfGeneratingOne(
    ): Awaitable<void> {
        $this->seedFiles('DB_PASSWORD=1', 'existing');

        await $this
            ->artisan('env:encrypt', vec['--readable', '--no-interaction'])
            ->expectsOutputToContain('The existing encryption key is required')
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env.encrypted', 'existing');
    }

    public async function testItAsksForTheExistingKeyWhenUpdatingInteractively(
    ): Awaitable<void> {
        $encrypted = 'DB_PASSWORD='.self::encrypter()->encryptString('1')."\n";
        $this->seedFiles('DB_PASSWORD=1', $encrypted);

        await $this->artisan('env:encrypt', vec['--readable'])
            ->expectsQuestion('What is the encryption key?', self::KEY)
            ->assertExitCode(0)
            ->run();

        $this->assertNotWritten('.env.encrypted', $encrypted);
    }

    <<DataProvider('writeModes')>>
    public async function testItDoesNotPruneAfterAFailedWrite(
        bool $readable,
        bool $force,
    ): Awaitable<void> {
        $this->seedFiles('DB_PASSWORD=1', null);
        // A write through a symlink into a missing directory fails.
        \symlink(
            $this->basePath('missing/.env.encrypted'),
            $this->basePath('.env.encrypted'),
        );

        $parameters = vec['--key='.self::KEY, '--prune'];
        if ($readable) $parameters[] = '--readable';
        if ($force) $parameters[] = '--force';

        await $this->artisan('env:encrypt', $parameters)
            ->expectsOutputToContain(
                'Unable to write the encrypted environment file.',
            )
            ->assertExitCode(1)
            ->run();

        self::assertFileExists($this->basePath('.env'));
    }

    public function writeModes(): dict<string, vec<bool>> {
        return dict[
            'readable' => vec[true, false],
            'forced readable' => vec[true, true],
            'blob' => vec[false, false],
            'forced blob' => vec[false, true],
        ];
    }

    <<DataProvider('baselineFormatting')>>
    public async function testItPreservesBaselineBytesWhenEntriesAreUnchanged(
        string $separator,
        string $prefix,
        string $suffix,
    ): Awaitable<void> {
        $encrypter = self::encrypter();
        $first = $encrypter->encryptString('1');
        $second = $encrypter->encryptString('2');
        $encryptedContent =
            $prefix."FIRST=$first".$separator."SECOND=$second".$suffix;

        $this->seedFiles("FIRST=1\nSECOND=2\n", $encryptedContent);

        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->assertExitCode(0)
            ->run();

        $this->assertNotWritten('.env.encrypted', $encryptedContent);
    }

    public function baselineFormatting(): dict<string, vec<string>> {
        return dict[
            'CRLF' => vec["\r\n", '', "\r\n"],
            'CR' => vec["\r", '', "\r"],
            'no final newline' => vec["\n", '', ''],
            'comments and whitespace' => vec[
                "\r\n  # between\r\n \t\r\n",
                "  # before\r\n\t\r\n",
                "\r\n# after\r\n",
            ],
        ];
    }

    public async function testItUpdatesEntriesInABaselineContainingComments(
    ): Awaitable<void> {
        $encrypter = self::encrypter();
        $first = $encrypter->encryptString('1');
        $second = $encrypter->encryptString('2');
        $originalContent = "FIRST=1\nSECOND=3\n";

        $encryptedContent = " # comment\nFIRST=$first\n\t\nSECOND=$second\n";

        $this->seedFiles(
            $originalContent,
            Str\replace($encryptedContent, "\n", "\r\n"),
        );
        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->assertExitCode(0)
            ->run();

        $lines = Str\split($this->contents('.env.encrypted'), "\n");
        self::assertCount(3, $lines);
        self::assertSame("FIRST=$first", $lines[0]);
        self::assertSame(
            '3',
            $encrypter->decryptString(Str\strip_prefix($lines[1], 'SECOND=')),
        );
    }

    public async function testItRejectsCorruptionAfterIgnorableBaselineLines(
    ): Awaitable<void> {
        $encryptedContent =
            Str\replace("  # comment\n\t\nREMOVED=invalid\n", "\n", "\r\n");

        $this->seedFiles('FIRST=1', $encryptedContent);

        await $this->artisan(
            'env:encrypt',
            vec['--readable', '--key='.self::KEY, '--prune'],
        )
            ->expectsOutputToContain(
                'Unable to decrypt the encrypted environment entry on line 3.',
            )
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env.encrypted', $encryptedContent);
        self::assertFileExists($this->basePath('.env'));
    }

    public async function testItWritesAReorderedBaselineEvenWhenEveryValueIsUnchanged(
    ): Awaitable<void> {
        $encrypter = self::encrypter();
        $first = $encrypter->encryptString('1');
        $second = $encrypter->encryptString('2');

        $this->seedFiles(
            "SECOND=2\nFIRST=1\n",
            Str\replace("FIRST=$first\nSECOND=$second\n", "\n", "\r\n"),
        );
        await $this
            ->artisan('env:encrypt', vec['--readable', '--key='.self::KEY])
            ->assertExitCode(0)
            ->run();

        self::assertSame(
            "SECOND=$second\nFIRST=$first\n",
            $this->contents('.env.encrypted'),
        );
    }

    public async function testItRejectsAnEmptyInteractiveKeyWithoutOfferingGeneration(
    ): Awaitable<void> {
        $this->seedFiles('FIRST=1', 'existing');

        await $this->artisan('env:encrypt', vec['--readable'])
            ->expectsQuestion('What is the encryption key?', '')
            ->expectsOutputToContain(
                'The existing encryption key is required to update the encrypted environment file.',
            )
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env.encrypted', 'existing');
    }

    public async function testItRejectsAnExplicitEmptyKeyNoninteractively(
    ): Awaitable<void> {
        $this->seedFiles('FIRST=1', 'existing');

        await $this->artisan(
            'env:encrypt',
            vec['--readable', '--key=', '--no-interaction'],
        )
            ->expectsOutputToContain(
                'The existing encryption key is required to update the encrypted environment file.',
            )
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env.encrypted', 'existing');
    }

    public async function testItRejectsAMissingSourceBeforeAskingForAKey(
    ): Awaitable<void> {
        $this->seedFiles(null, 'existing');

        await $this->artisan('env:encrypt', vec['--readable'])
            ->expectsOutputToContain('Environment file not found.')
            ->assertExitCode(1)
            ->run();

        $this->assertNotWritten('.env.encrypted', 'existing');
    }
}

<<__EntryPoint>>
async function laravel_integration_console_environment_encrypt_incremental_command_test(
): Awaitable<void> {
    await (new EnvironmentEncryptIncrementalCommandTest())->run();
}
