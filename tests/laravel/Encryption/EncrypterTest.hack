namespace Hacklar\Test\Laravel\Encryption;

use namespace HH\Lib\{Math, Str, Vec};
use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type Illuminate\Contracts\Encryption\DecryptException;
use type Illuminate\Encryption\Encrypter;

/**
 * Port of laravel/framework tests/Encryption/EncrypterTest.php (complete).
 * PHP's anonymous-class payload fields become JSON objects, which decode to
 * the same non-string values.
 */
final class EncrypterTest extends TestCase {
    const string UNSUPPORTED =
        'Unsupported cipher or incorrect key length. Supported ciphers are: aes-128-cbc, aes-256-cbc, aes-128-gcm, aes-256-gcm.';

    <<__Override>>
    public function tests(): TestCaseList {
        $tests = vec[
            tuple('testEncryption', () ==> $this->testEncryption()),
            tuple(
                'testRawStringEncryption',
                () ==> $this->testRawStringEncryption(),
            ),
            tuple(
                'testRawStringEncryptionWithPreviousKeys',
                () ==> $this->testRawStringEncryptionWithPreviousKeys(),
            ),
            tuple(
                'testItValidatesMacOnPerKeyBasis',
                () ==> $this->testItValidatesMacOnPerKeyBasis(),
            ),
            tuple(
                'testItDecryptsUsingTheFirstMacValidatedKey',
                () ==> $this->testItDecryptsUsingTheFirstMacValidatedKey(),
            ),
            tuple(
                'testItDoesNotDecryptWithAKeyWhoseMacDidNotValidate',
                () ==>
                    $this->testItDoesNotDecryptWithAKeyWhoseMacDidNotValidate(),
            ),
            tuple(
                'testEncryptionUsingBase64EncodedKey',
                () ==> $this->testEncryptionUsingBase64EncodedKey(),
            ),
            tuple(
                'testEncryptedLengthIsFixed',
                () ==> $this->testEncryptedLengthIsFixed(),
            ),
            tuple('testWithCustomCipher', () ==> $this->testWithCustomCipher()),
            tuple(
                'testCipherNamesCanBeMixedCase',
                () ==> $this->testCipherNamesCanBeMixedCase(),
            ),
            tuple(
                'testThatAnAeadCipherIncludesTag',
                () ==> $this->testThatAnAeadCipherIncludesTag(),
            ),
            tuple(
                'testThatAnAeadTagMustBeProvidedInFullLength',
                () ==> $this->testThatAnAeadTagMustBeProvidedInFullLength(),
            ),
            tuple(
                'testThatAnAeadTagCantBeModified',
                () ==> $this->testThatAnAeadTagCantBeModified(),
            ),
            tuple(
                'testThatANonAeadCipherIncludesMac',
                () ==> $this->testThatANonAeadCipherIncludesMac(),
            ),
            tuple(
                'testDoNoAllowLongerKey',
                () ==> $this->testDoNoAllowLongerKey(),
            ),
            tuple('testWithBadKeyLength', () ==> $this->testWithBadKeyLength()),
            tuple(
                'testWithBadKeyLengthAlternativeCipher',
                () ==> $this->testWithBadKeyLengthAlternativeCipher(),
            ),
            tuple(
                'testWithUnsupportedCipher',
                () ==> $this->testWithUnsupportedCipher(),
            ),
            tuple(
                'testExceptionThrownWhenPayloadIsInvalid',
                () ==> $this->testExceptionThrownWhenPayloadIsInvalid(),
            ),
            tuple(
                'testDecryptionExceptionIsThrownWhenUnexpectedTagIsAdded',
                () ==> $this
                    ->testDecryptionExceptionIsThrownWhenUnexpectedTagIsAdded(),
            ),
            tuple(
                'testExceptionThrownWithDifferentKey',
                () ==> $this->testExceptionThrownWithDifferentKey(),
            ),
            tuple(
                'testExceptionThrownWhenIvIsTooLong',
                () ==> $this->testExceptionThrownWhenIvIsTooLong(),
            ),
            tuple(
                'testSupportedMethodAcceptsAnyCasing',
                () ==> $this->testSupportedMethodAcceptsAnyCasing(),
            ),
            tuple(
                'testEncryptedReturnsTrueForEncryptedValue',
                () ==> $this->testEncryptedReturnsTrueForEncryptedValue(),
            ),
            tuple(
                'testEncryptedReturnsTrueForEncryptedArray',
                () ==> $this->testEncryptedReturnsTrueForEncryptedArray(),
            ),
            tuple(
                'testEncryptedReturnsFalseForPlainText',
                () ==> $this->testEncryptedReturnsFalseForPlainText(),
            ),
            tuple(
                'testEncryptedReturnsFalseForNonString',
                () ==> $this->testEncryptedReturnsFalseForNonString(),
            ),
        ];
        foreach (self::provideTamperedData() as $i => $payload)
            $tests[] = tuple(
                'testTamperedPayloadWillGetRejected #'.(string)$i,
                () ==> $this->testTamperedPayloadWillGetRejected($payload),
            );
        return Vec\map(
            $tests,
            $test ==> tuple($test[0], async () ==> {
                $test[1]();
            }),
        );
    }

    private static function payload(string $encrypted): dict<arraykey, mixed> {
        return \json_decode(
            \base64_decode($encrypted) as string,
            true,
            512,
            \JSON_FB_HACK_ARRAYS,
        ) as dict<_, _>
            |> dict($$);
    }

    private static function encode(dict<arraykey, mixed> $payload): string {
        return \base64_encode(\json_encode($payload) as string);
    }

    public function testEncryption(): void {
        $e = new Encrypter(Str\repeat('a', 16));
        $encrypted = $e->encrypt('foo');
        self::assertFalse('foo' === $encrypted);
        self::assertSame('foo', $e->decrypt($encrypted));

        $encrypted = $e->encrypt('');
        self::assertSame('', $e->decrypt($encrypted));

        $longString = Str\repeat('a', 1000);
        $encrypted = $e->encrypt($longString);
        self::assertSame($longString, $e->decrypt($encrypted));

        $data = dict['foo' => 'bar', 'baz' => 'qux'];
        $encryptedArray = $e->encrypt($data);
        self::assertSame($data, $e->decrypt($encryptedArray));
    }

    public function testRawStringEncryption(): void {
        $e = new Encrypter(Str\repeat('a', 16));
        $encrypted = $e->encryptString('foo');
        self::assertFalse('foo' === $encrypted);
        self::assertSame('foo', $e->decryptString($encrypted));
    }

    public function testRawStringEncryptionWithPreviousKeys(): void {
        $previous = new Encrypter(Str\repeat('b', 16));
        $previousValue = $previous->encryptString('foo');

        $new = new Encrypter(Str\repeat('a', 16));
        $new->previousKeys(vec[Str\repeat('b', 16)]);

        self::assertSame('foo', $new->decryptString($previousValue));
    }

    public function testItValidatesMacOnPerKeyBasis(): void {
        // Payload created with key 'b'x16; it "decrypts" under 'a'x16 to
        // random bytes, so the MAC must pick the right key.
        $encrypted =
            'eyJpdiI6Ilg0dFM5TVRibEFqZW54c3lQdWJoVVE9PSIsInZhbHVlIjoiRGJpa2p2ZHI3eUs0dUtRakJneUhUUT09IiwibWFjIjoiMjBjZWYxODdhNThhOTk4MTk1NTc0YTE1MDgzODU1OWE0ZmQ4MDc5ZjMxYThkOGM1ZmM1MzlmYzBkYTBjMWI1ZiIsInRhZyI6IiJ9';

        $new = new Encrypter(Str\repeat('a', 16));
        $new->previousKeys(vec[Str\repeat('b', 16)]);
        self::assertSame('foo', $new->decryptString($encrypted));
    }

    public function testItDecryptsUsingTheFirstMacValidatedKey(): void {
        $previous = new Encrypter(Str\repeat('b', 16));
        $encrypted = $previous->encryptString('foo');

        $new = new Encrypter(Str\repeat('a', 16));
        $new->previousKeys(vec[Str\repeat('b', 16), Str\repeat('c', 16)]);

        self::assertSame('foo', $new->decryptString($encrypted));
    }

    public function testItDoesNotDecryptWithAKeyWhoseMacDidNotValidate(): void {
        $iv = \base64_encode('0123456789abcdef');
        $value = \openssl_encrypt(
            'foo',
            'aes-128-cbc',
            Str\repeat('b', 16),
            0,
            '0123456789abcdef',
        ) as string;

        // Re-MAC the payload under a key that cannot decrypt it.
        $mac = \hash_hmac('sha256', $iv.$value, Str\repeat('c', 16)) as string;

        $new = new Encrypter(Str\repeat('a', 16));
        $new->previousKeys(vec[Str\repeat('c', 16), Str\repeat('b', 16)]);

        self::assertThrows(
            DecryptException::class,
            () ==> $new->decryptString(
                self::encode(
                    dict['iv' => $iv, 'value' => $value, 'mac' => $mac],
                ),
            ),
        );
    }

    public function testEncryptionUsingBase64EncodedKey(): void {
        $e = new Encrypter(\random_bytes(16));
        $encrypted = $e->encrypt('foo');
        self::assertFalse('foo' === $encrypted);
        self::assertSame('foo', $e->decrypt($encrypted));
    }

    public function testEncryptedLengthIsFixed(): void {
        $e = new Encrypter(Str\repeat('a', 16));
        $lengths = vec[];
        for ($i = 0; $i < 100; $i++) {
            $lengths[] = Str\length($e->encrypt('foo'));
        }
        self::assertSame(Math\min($lengths), Math\max($lengths));
    }

    public function testWithCustomCipher(): void {
        $e = new Encrypter(Str\repeat('b', 32), 'AES-256-GCM');
        $encrypted = $e->encrypt('bar');
        self::assertFalse('bar' === $encrypted);
        self::assertSame('bar', $e->decrypt($encrypted));

        $e = new Encrypter(\random_bytes(32), 'AES-256-GCM');
        $encrypted = $e->encrypt('foo');
        self::assertFalse('foo' === $encrypted);
        self::assertSame('foo', $e->decrypt($encrypted));
    }

    public function testCipherNamesCanBeMixedCase(): void {
        $upper = new Encrypter(Str\repeat('b', 16), 'AES-128-GCM');
        $encrypted = $upper->encrypt('bar');
        self::assertFalse('bar' === $encrypted);

        $lower = new Encrypter(Str\repeat('b', 16), 'aes-128-gcm');
        self::assertSame('bar', $lower->decrypt($encrypted));

        $mixed = new Encrypter(Str\repeat('b', 16), 'aEs-128-GcM');
        self::assertSame('bar', $mixed->decrypt($encrypted));
    }

    public function testThatAnAeadCipherIncludesTag(): void {
        $e = new Encrypter(Str\repeat('b', 32), 'AES-256-GCM');
        $data = self::payload($e->encrypt('foo'));

        self::assertSame('', $data['mac'] ?? null);
        self::assertFalse(($data['tag'] ?? '') === '');
    }

    public function testThatAnAeadTagMustBeProvidedInFullLength(): void {
        $e = new Encrypter(Str\repeat('b', 32), 'AES-256-GCM');
        $data = self::payload($e->encrypt('foo'));
        $data['tag'] = Str\slice(($data['tag'] ?? null) as string, 0, 4);

        self::assertThrows(
            DecryptException::class,
            () ==> $e->decrypt(self::encode($data)),
            'Could not decrypt the data.',
        );
    }

    public function testThatAnAeadTagCantBeModified(): void {
        $e = new Encrypter(Str\repeat('b', 32), 'AES-256-GCM');
        $data = self::payload($e->encrypt('foo'));
        $tag = ($data['tag'] ?? null) as string;
        $data['tag'] = ($tag[0] === 'A' ? 'B' : 'A').Str\slice($tag, 1);

        self::assertThrows(
            DecryptException::class,
            () ==> $e->decrypt(self::encode($data)),
            'Could not decrypt the data.',
        );
    }

    public function testThatANonAeadCipherIncludesMac(): void {
        $e = new Encrypter(Str\repeat('b', 32), 'AES-256-CBC');
        $data = self::payload($e->encrypt('foo'));

        self::assertSame('', $data['tag'] ?? '');
        self::assertFalse(($data['mac'] ?? '') === '');
    }

    public function testDoNoAllowLongerKey(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> new Encrypter(Str\repeat('z', 32)),
            self::UNSUPPORTED,
        );
    }

    public function testWithBadKeyLength(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> new Encrypter(Str\repeat('a', 5)),
            self::UNSUPPORTED,
        );
    }

    public function testWithBadKeyLengthAlternativeCipher(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> new Encrypter(Str\repeat('a', 16), 'AES-256-GCM'),
            self::UNSUPPORTED,
        );
    }

    public function testWithUnsupportedCipher(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> new Encrypter(Str\repeat('c', 16), 'AES-256-CFB8'),
            self::UNSUPPORTED,
        );
    }

    public function testExceptionThrownWhenPayloadIsInvalid(): void {
        $e = new Encrypter(Str\repeat('a', 16));
        $payload = \str_shuffle($e->encrypt('foo')) as string;
        self::assertThrows(
            DecryptException::class,
            () ==> $e->decrypt($payload),
            'The payload is invalid.',
        );
    }

    public function testDecryptionExceptionIsThrownWhenUnexpectedTagIsAdded(
    ): void {
        $e = new Encrypter(Str\repeat('a', 16));
        $data = self::payload($e->encrypt('foo'));
        $data['tag'] = 'set-manually';
        self::assertThrows(
            DecryptException::class,
            () ==> $e->decrypt(self::encode($data)),
            'Unable to use tag because the cipher algorithm does not support AEAD.',
        );
    }

    public function testExceptionThrownWithDifferentKey(): void {
        $a = new Encrypter(Str\repeat('a', 16));
        $b = new Encrypter(Str\repeat('b', 16));
        self::assertThrows(
            DecryptException::class,
            () ==> $b->decrypt($a->encrypt('baz')),
            'The MAC is invalid.',
        );
    }

    public function testExceptionThrownWhenIvIsTooLong(): void {
        $e = new Encrypter(Str\repeat('a', 16));
        $data = self::payload($e->encrypt('foo'));
        $value = ($data['value'] ?? null) as string;
        $data['iv'] = (($data['iv'] ?? null) as string).$value[0];
        $data['value'] = Str\slice($value, 1);
        self::assertThrows(
            DecryptException::class,
            () ==> $e->decrypt(self::encode($data)),
            'The payload is invalid.',
        );
    }

    public function testSupportedMethodAcceptsAnyCasing(): void {
        $key = Str\repeat('a', 16);

        self::assertTrue(Encrypter::supported($key, 'AES-128-GCM'));
        self::assertTrue(Encrypter::supported($key, 'aes-128-CBC'));
        self::assertTrue(Encrypter::supported($key, 'aes-128-cbc'));
    }

    public static function provideTamperedData(): vec<dict<string, mixed>> {
        $validIv = \base64_encode(Str\repeat('.', 16));
        $object = dict['property' => true];

        return vec[
            dict['iv' => vec['value_in_array'], 'value' => '', 'mac' => ''],
            dict['iv' => $object, 'value' => '', 'mac' => ''],
            dict[
                'iv' => $validIv,
                'value' => vec['value_in_array'],
                'mac' => '',
            ],
            dict['iv' => $validIv, 'value' => $object, 'mac' => ''],
            dict[
                'iv' => $validIv,
                'value' => '',
                'mac' => vec['value_in_array'],
            ],
            dict['iv' => $validIv, 'value' => '', 'mac' => null],
            dict[
                'iv' => $validIv,
                'value' => '',
                'mac' => '',
                'tag' => vec['value_in_array'],
            ],
            dict['iv' => $validIv, 'value' => '', 'mac' => '', 'tag' => -1],
        ];
    }

    public function testTamperedPayloadWillGetRejected(
        dict<string, mixed> $payload,
    ): void {
        $enc = new Encrypter(Str\repeat('x', 16));
        self::assertThrows(
            DecryptException::class,
            () ==> $enc->decrypt(self::encode($payload)),
            'The payload is invalid.',
        );
    }

    public function testEncryptedReturnsTrueForEncryptedValue(): void {
        $e = new Encrypter(Str\repeat('a', 16));
        self::assertTrue(Encrypter::appearsEncrypted($e->encrypt('foo')));
    }

    public function testEncryptedReturnsTrueForEncryptedArray(): void {
        $e = new Encrypter(Str\repeat('a', 16));
        self::assertTrue(
            Encrypter::appearsEncrypted($e->encrypt(dict['foo' => 'bar'])),
        );
    }

    public function testEncryptedReturnsFalseForPlainText(): void {
        self::assertFalse(Encrypter::appearsEncrypted('foo'));
        self::assertFalse(Encrypter::appearsEncrypted('APP_NAME=Laravel'));
        self::assertFalse(
            Encrypter::appearsEncrypted("APP_NAME=Laravel\nAPP_ENV=local"),
        );
    }

    public function testEncryptedReturnsFalseForNonString(): void {
        self::assertFalse(Encrypter::appearsEncrypted(123));
        self::assertFalse(Encrypter::appearsEncrypted(dict['foo' => 'bar']));
        self::assertFalse(Encrypter::appearsEncrypted(null));
    }
}

<<__EntryPoint>>
async function laravel_encryption_encrypter_test(): Awaitable<void> {
    await (new EncrypterTest())->run();
}
