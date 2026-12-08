namespace Hacklar\Test\Laravel\Database;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Casts\AsBinary;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentAsBinaryCastTest.php.
 *
 * The caster is exercised directly, where Laravel binds it through a
 * model's $casts. Cast values are nonnull, so a null column reads as ''
 * and '' is stored as null (testGetReturnsNullForNullValue,
 * testSetEncodesNullToNull). uuid(), ulid() and of() return the caster,
 * where Laravel returns the cast string.
 */
final class DatabaseEloquentAsBinaryCastTest extends TestCase {
    const string UUID = '6ba7b810-9dad-11d1-80b4-00c04fd430c8';
    const string ULID = '01ARZ3NDEKTSV4RRFFQ69G5FAV';

    public function testCastThrowsWhenFormatMissing(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> AsBinary::castUsing(vec[]),
            'The binary codec format is required.',
        );
    }

    public function testCastThrowsOnInvalidFormat(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> AsBinary::castUsing(vec['invalid']),
            'Unsupported binary codec format [invalid]. Allowed formats are: uuid, ulid.',
        );
    }

    public function testGetDecodesUuidFromBinary(): void {
        $binary = (string)\hex2bin('6ba7b8109dad11d180b400c04fd430c8');
        self::assertSame(self::UUID, AsBinary::uuid()->get($binary));
    }

    public function testSetEncodesUuidToBinary(): void {
        self::assertSame(
            (string)\hex2bin('6ba7b8109dad11d180b400c04fd430c8'),
            AsBinary::uuid()->set(self::UUID),
        );
    }

    public function testGetDecodesUlidFromBinary(): void {
        $cast = AsBinary::ulid();
        self::assertSame(self::ULID, $cast->get($cast->set(self::ULID)));
        self::assertSame(16, Str\length((string)$cast->set(self::ULID)));
    }

    public function testSetEncodesUlidToBinary(): void {
        self::assertSame(
            (string)\hex2bin('01563e3ab5d3d6764c61efb99302bd5b'),
            AsBinary::ulid()->set(self::ULID),
        );
    }

    public function testGetReturnsNullForNullValue(): void {
        self::assertSame('', AsBinary::uuid()->get(null));
    }

    public function testSetEncodesNullToNull(): void {
        self::assertNull(AsBinary::uuid()->set(''));
    }

    public function testOfHelperMethod(): void {
        self::assertSame(
            AsBinary::uuid()->set(self::UUID),
            AsBinary::of('uuid')->set(self::UUID),
        );
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> AsBinary::of('nope'),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_as_binary_cast_test(
): Awaitable<void> {
    await (new DatabaseEloquentAsBinaryCastTest())->run();
}
