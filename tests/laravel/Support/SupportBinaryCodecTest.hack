namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Support\BinaryCodec;

/**
 * Port of laravel/framework tests/Support/SupportBinaryCodecTest.php.
 * ramsey/uuid and Symfony's Ulid are not ported, so
 * testUuidEncodeFromInstance and testUlidEncodeFromInstance, which pass
 * Uuid and Ulid instances, are left out, and the bytes the other tests
 * get from Uuid::fromString(...)->getBytes() and
 * Ulid::fromString(...)->toBinary() are written out with hex2bin.
 * expectExceptionObject is assertThrows with the message, and the
 * provider is an instance method. Upstream's tearDown clears the
 * registered codecs by reflection, which HHVM refuses for static
 * properties in RepoAuthoritative mode, so it is left out and
 * testRegisterOverridesDefaultFormat, whose uuid codec would replace the
 * built-in one, runs last.
 */
final class SupportBinaryCodecTest extends TestCase {
    const string UUID_BYTES_HEX = '550e8400e29b41d4a716446655440000';
    const string ULID_BYTES_HEX = '01563e3ab5d3d6764c61efb99302bd5b';

    public function testFormatsReturnsDefaultFormats(): void {
        $formats = BinaryCodec::formats();

        self::assertContains('uuid', $formats);
        self::assertContains('ulid', $formats);
    }

    public function testRegisterAddsCustomFormat(): void {
        BinaryCodec::register(
            'hex',
            $v ==> \bin2hex($v ?? '') as string,
            $v ==> \hex2bin($v ?? '') as string,
        );

        self::assertContains('hex', BinaryCodec::formats());
    }

    <<DataProvider('nullAndEmptyProvider')>>
    public function testEncodeReturnsNullForNullAndEmpty(?string $value): void {
        self::assertNull(BinaryCodec::encode($value, 'uuid'));
        self::assertNull(BinaryCodec::encode($value, 'ulid'));
    }

    <<DataProvider('nullAndEmptyProvider')>>
    public function testDecodeReturnsNullForNullAndEmpty(?string $value): void {
        self::assertNull(BinaryCodec::decode($value, 'uuid'));
        self::assertNull(BinaryCodec::decode($value, 'ulid'));
    }

    public function nullAndEmptyProvider(): dict<string, vec<mixed>> {
        return dict[
            'null' => vec[null],
            'empty string' => vec[''],
        ];
    }

    public function testEncodeThrowsOnInvalidFormat(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> BinaryCodec::encode('value', 'invalid'),
            'Format [invalid] is invalid.',
        );
    }

    public function testDecodeThrowsOnInvalidFormat(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> BinaryCodec::decode('value', 'invalid'),
            'Format [invalid] is invalid.',
        );
    }

    public function testUuidEncodeFromString(): void {
        $uuid = '550e8400-e29b-41d4-a716-446655440000';

        self::assertSame(
            \hex2bin(self::UUID_BYTES_HEX),
            BinaryCodec::encode($uuid, 'uuid'),
        );
    }

    public function testUuidEncodeFromBinary(): void {
        $bytes = \hex2bin(self::UUID_BYTES_HEX) as string;

        self::assertSame($bytes, BinaryCodec::encode($bytes, 'uuid'));
    }

    public function testUuidDecodeFromBinary(): void {
        $uuid = '550e8400-e29b-41d4-a716-446655440000';
        $bytes = \hex2bin(self::UUID_BYTES_HEX) as string;

        self::assertSame($uuid, BinaryCodec::decode($bytes, 'uuid'));
    }

    public function testUuidDecodeFromString(): void {
        $uuid = '550e8400-e29b-41d4-a716-446655440000';

        self::assertSame($uuid, BinaryCodec::decode($uuid, 'uuid'));
    }

    public function testUlidEncodeFromString(): void {
        $ulid = '01ARZ3NDEKTSV4RRFFQ69G5FAV';

        self::assertSame(
            \hex2bin(self::ULID_BYTES_HEX),
            BinaryCodec::encode($ulid, 'ulid'),
        );
    }

    public function testUlidEncodeFromBinary(): void {
        $bytes = \hex2bin(self::ULID_BYTES_HEX) as string;

        self::assertSame($bytes, BinaryCodec::encode($bytes, 'ulid'));
    }

    public function testUlidDecodeFromBinary(): void {
        $ulid = '01ARZ3NDEKTSV4RRFFQ69G5FAV';
        $bytes = \hex2bin(self::ULID_BYTES_HEX) as string;

        self::assertSame($ulid, BinaryCodec::decode($bytes, 'ulid'));
    }

    public function testUlidDecodeFromString(): void {
        $ulid = '01ARZ3NDEKTSV4RRFFQ69G5FAV';

        self::assertSame($ulid, BinaryCodec::decode($ulid, 'ulid'));
    }

    public function testIsBinary(): void {
        // Non-string values
        self::assertFalse(BinaryCodec::isBinary(null));
        self::assertFalse(BinaryCodec::isBinary(123));
        self::assertFalse(BinaryCodec::isBinary(vec[]));

        // Empty string
        self::assertFalse(BinaryCodec::isBinary(''));

        // Valid UTF-8 strings
        self::assertFalse(BinaryCodec::isBinary('hello'));
        self::assertFalse(BinaryCodec::isBinary('héllo'));
        self::assertFalse(BinaryCodec::isBinary('日本語'));

        // Binary data with null byte
        self::assertTrue(BinaryCodec::isBinary("hello\0world"));
        self::assertTrue(BinaryCodec::isBinary("\0"));

        // Invalid UTF-8 sequences
        self::assertTrue(BinaryCodec::isBinary("\xFF\xFE"));
        self::assertTrue(BinaryCodec::isBinary("\xE3\x81"));
    }

    public function testRegisterOverridesDefaultFormat(): void {
        BinaryCodec::register(
            'uuid',
            $_v ==> 'custom-encode',
            $_v ==> 'custom-decode',
        );

        self::assertSame('custom-encode', BinaryCodec::encode('test', 'uuid'));
        self::assertSame('custom-decode', BinaryCodec::decode('test', 'uuid'));
    }
}

<<__EntryPoint>>
async function laravel_support_binary_codec_test(): Awaitable<void> {
    await (new SupportBinaryCodecTest())->run();
}
