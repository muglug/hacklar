namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/QueryingWithEnumsTest.php.
 *
 * The enum_casts table becomes the fixture DbtQeEnumCast over an in-memory
 * SQLite database. Hack enums are subtypes of their string or int base,
 * so the typed where(), whereIn() and insert take the enum cases as
 * values.
 *
 * Left out:
 * - The non_backed_status column and NonBackedStatus: Hack has no
 *   non-backed enums.
 */
final class QueryingWithEnumsTest extends TestCase {
    public async function testCanQueryWithEnums(): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtQeEnumCast::insert(
            shape(
                'string_status' => 'pending',
                'integer_status' => 1,
            ),
            $db,
        );

        $record = await Models\DbtQeEnumCast::query($db)
            ->where(#string_status, QeStringStatus::pending)
            ->first();
        $record2 = await Models\DbtQeEnumCast::query($db)
            ->where(#integer_status, QeIntegerStatus::pending)
            ->first();
        $record3 = await Models\DbtQeEnumCast::query($db)
            ->whereIn(#integer_status, vec[QeIntegerStatus::pending])
            ->first();

        self::assertNotNull($record);
        self::assertNotNull($record2);
        self::assertNotNull($record3);
        self::assertSame('pending', $record?->string_status);
        self::assertSame(1, $record2?->integer_status);
    }

    public async function testCanInsertWithEnums(): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtQeEnumCast::insert(
            shape(
                'string_status' => QeStringStatus::pending,
                'integer_status' => QeIntegerStatus::pending,
            ),
            $db,
        );

        $record = await Models\DbtQeEnumCast::query($db)
            ->where(#string_status, QeStringStatus::pending)
            ->first();
        self::assertNotNull($record);
        self::assertSame('pending', $record?->string_status);
        self::assertSame(1, $record?->integer_status);
    }
}

enum QeStringStatus: string as string {
    pending = 'pending';
    done = 'done';
}

enum QeIntegerStatus: int as int {
    pending = 1;
    done = 2;
}

<<__EntryPoint>>
async function laravel_integration_querying_with_enums_test(): Awaitable<void> {
    await (new QueryingWithEnumsTest())->run();
}
