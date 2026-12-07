namespace Hacklar\Test\Laravel\Pagination;

use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type Illuminate\Pagination\Cursor;

/**
 * Port of laravel/framework tests/Pagination/CursorTest.php.
 *
 * Carbon::now()->toDateTimeString() becomes gmdate('Y-m-d H:i:s').
 *
 * Left out: Cursor::fromEncoded(123) in
 * testFromEncodedReturnsNullForNonStringInput — fromEncoded takes ?string,
 * so the type checker rejects an int.
 */
final class CursorTest extends TestCase {
    <<__Override>>
    public function tests(): TestCaseList {
        return vec[
            tuple(
                'testCanEncodeAndDecodeSuccessfully',
                async () ==> $this->testCanEncodeAndDecodeSuccessfully(),
            ),
            tuple(
                'testFromEncodedReturnsNullForNonStringInput',
                async () ==>
                    $this->testFromEncodedReturnsNullForNonStringInput(),
            ),
            tuple(
                'testFromEncodedReturnsNullForInvalidJson',
                async () ==> $this->testFromEncodedReturnsNullForInvalidJson(),
            ),
            tuple(
                'testFromEncodedReturnsNullWhenDecodedPayloadIsNotAnArray',
                async () ==> $this
                    ->testFromEncodedReturnsNullWhenDecodedPayloadIsNotAnArray(),
            ),
            tuple(
                'testFromEncodedReturnsNullWhenPointsToNextItemsKeyIsMissing',
                async () ==> $this
                    ->testFromEncodedReturnsNullWhenPointsToNextItemsKeyIsMissing(),
            ),
            tuple('testCanGetParams', async () ==> $this->testCanGetParams()),
            tuple('testCanGetParam', async () ==> $this->testCanGetParam()),
        ];
    }

    public function testCanEncodeAndDecodeSuccessfully(): void {
        $cursor = new Cursor(
            dict[
                'id' => 422,
                'created_at' => self::now(),
            ],
            true,
        );

        self::assertEquals($cursor, Cursor::fromEncoded($cursor->encode()));
    }

    public function testFromEncodedReturnsNullForNonStringInput(): void {
        self::assertNull(Cursor::fromEncoded(null));
    }

    public function testFromEncodedReturnsNullForInvalidJson(): void {
        self::assertNull(Cursor::fromEncoded(\base64_encode('not-json')));
    }

    public function testFromEncodedReturnsNullWhenDecodedPayloadIsNotAnArray(
    ): void {
        self::assertNull(
            Cursor::fromEncoded(
                \base64_encode((\json_encode('scalar') as string)),
            ),
        );
        self::assertNull(
            Cursor::fromEncoded(\base64_encode((\json_encode(null) as string))),
        );
    }

    public function testFromEncodedReturnsNullWhenPointsToNextItemsKeyIsMissing(
    ): void {
        $payload = \base64_encode((\json_encode(dict['id' => 422]) as string));

        self::assertNull(Cursor::fromEncoded($payload));
    }

    public function testCanGetParams(): void {
        $now = self::now();
        $cursor = new Cursor(
            dict[
                'id' => 422,
                'created_at' => $now,
            ],
            true,
        );

        self::assertEquals(
            vec[$now, 422],
            $cursor->parameters(vec['created_at', 'id']),
        );
    }

    public function testCanGetParam(): void {
        $now = self::now();
        $cursor = new Cursor(
            dict[
                'id' => 422,
                'created_at' => $now,
            ],
            true,
        );

        self::assertEquals($now, $cursor->parameter('created_at'));
    }

    // Carbon::now()->toDateTimeString().
    private static function now(): string {
        return \gmdate('Y-m-d H:i:s') as string;
    }
}

<<__EntryPoint>>
async function laravel_pagination_cursor_test(): Awaitable<void> {
    await (new CursorTest())->run();
}
