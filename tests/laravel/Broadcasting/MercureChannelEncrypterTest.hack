namespace Hacklar\Test\Laravel\Broadcasting;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Broadcasting\Mercure\ChannelEncrypter;

/**
 * Port of laravel/framework tests/Broadcasting/MercureChannelEncrypterTest.php.
 *
 * Hack differences:
 * - HHVM has no hash_hkdf, so the expected channel key is the value
 *   OpenSSL's HKDF (openssl kdf ... HKDF) derives for the same input.
 * - There is no JWE library: the round trip splits the compact JWE and
 *   decrypts it with OpenSSL's AES-256-GCM, using the channel's JWK.
 *
 * Nothing is left out.
 */
final class MercureChannelEncrypterTest extends TestCase {
    private static function key(): string {
        return \hash('sha256', 'mercure-encrypter-test-key', true) as string;
    }

    public function testConstructorRejectsKeysThatAreNot32Bytes(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> new ChannelEncrypter('too-short'),
        );
    }

    public function testChannelKeyIsHkdfDerivedAndChannelSpecific(): void {
        $encrypter = new ChannelEncrypter(self::key());

        self::assertSame(
            '2b186ac16768d644013a3472ee594c7968c7731cb06be2dd136c2029c530dedb',
            \bin2hex($encrypter->channelKey('private-encrypted-a')),
        );
        self::assertNotSame(
            $encrypter->channelKey('private-encrypted-a'),
            $encrypter->channelKey('private-encrypted-b'),
        );
    }

    public function testChannelJwkExposesTheChannelKeyAsUnpaddedUrlSafeBase64(
    ): void {
        $encrypter = new ChannelEncrypter(self::key());

        $jwk = $encrypter->channelJwk('private-encrypted-a');

        self::assertSame('oct', $jwk['kty']);
        self::assertSame('A256GCM', $jwk['alg']);
        self::assertSame('enc', $jwk['use']);
        self::assertMatchesRegularExpression(
            '/\A[A-Za-z0-9_-]{43}\z/',
            $jwk['k'],
        );
        self::assertSame(
            $encrypter->channelKey('private-encrypted-a'),
            self::decode($jwk['k']),
        );
    }

    public function testEncryptRoundTripsThroughAStandardJweDecrypter(): void {
        $encrypter = new ChannelEncrypter(self::key());

        $jwe = $encrypter->encrypt('{"event":"Tick"}', 'private-encrypted-a');
        $key = self::decode($encrypter->channelJwk('private-encrypted-a')['k']);

        self::assertSame('{"event":"Tick"}', self::decrypt($jwe, $key));
        self::assertSame(
            dict['alg' => 'dir', 'enc' => 'A256GCM'],
            \json_decode(
                self::decode(\explode('.', $jwe)[0]),
                true,
                512,
                \JSON_FB_HACK_ARRAYS,
            ),
        );
    }

    // Base64url decoding, with the padding restored.
    public static function decode(string $data): string {
        $padded = \str_pad(
            (string)\strtr($data, '-_', '+/'),
            \HH\Lib\Str\length($data) + (4 - \HH\Lib\Str\length($data) % 4) % 4,
            '=',
        );
        return (string)\base64_decode((string)$padded);
    }

    // Decrypt a compact "dir"/A256GCM JWE; null when the key is wrong.
    public static function decrypt(string $jwe, string $key): ?string {
        $parts = \explode('.', $jwe);
        self::assertCount(5, $parts);
        self::assertSame('', $parts[1]);
        $plaintext = \openssl_decrypt(
            self::decode($parts[3]),
            'aes-256-gcm',
            $key,
            \OPENSSL_RAW_DATA,
            self::decode($parts[2]),
            self::decode($parts[4]),
            $parts[0],
        );
        return $plaintext is string ? $plaintext : null;
    }
}

<<__EntryPoint>>
async function laravel_broadcasting_mercure_channel_encrypter_test(
): Awaitable<void> {
    await (new MercureChannelEncrypterTest())->run();
}
