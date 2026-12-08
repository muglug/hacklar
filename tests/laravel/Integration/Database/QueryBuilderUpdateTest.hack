namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Integration/Database/QueryBuilderUpdateTest.php.
 *
 * The example table becomes the fixture DbtExample over an in-memory SQLite
 * database, and DB::table('example') its query.
 *
 * Hack-forced differences:
 * - testBasicUpdateForJson takes its data provider's rows as calls: the
 *   payload column is a string field, so the array and the collection are
 *   written JSON-encoded, and the enum case by its value.
 * - assertDatabaseHas becomes a count on the fixture's query.
 *
 * Left out:
 * - testUpdateJsonPathWithArray and testUpdateJsonPathWithCollection: an
 *   update takes the model's typed fields, so it has no 'payload->tags'
 *   key.
 * - testSubqueryUpdate: an update value is a typed field value, not a
 *   query builder.
 */
final class QueryBuilderUpdateTest extends TestCase {
    public async function testBasicUpdateForJson(): Awaitable<void> {
        await self::assertBasicUpdate(
            shape('payload' => (string)\json_encode(vec['Laravel', 'Founder'])),
            #payload,
            '["Laravel","Founder"]',
        );
        await self::assertBasicUpdate(
            shape('status' => (string)StringStatus::draft),
            #status,
            'draft',
        );
    }

    public async function testUpdateWithOrderAndLimit(): Awaitable<void> {
        $db = await self::seedCredits();

        await Models\DbtExample::query($db)
            ->orderBy(#credits)
            ->limit(2)
            ->update(shape('title' => 'Low'));

        self::assertSame(
            vec['B', 'D'],
            await Models\DbtExample::query($db)
                ->where(#title, 'Low')
                ->orderBy(#name)
                ->pluck(#name),
        );
    }

    public async function testDeleteWithOrderAndLimit(): Awaitable<void> {
        $db = await self::seedCredits();

        await Models\DbtExample::query($db)
            ->orderBy(#credits)
            ->limit(2)
            ->delete();

        self::assertSame(
            vec['A', 'C'],
            await Models\DbtExample::query($db)
                ->orderBy(#name)
                ->pluck(#name),
        );
    }

    private static async function assertBasicUpdate(
        Models\DbtExampleUpdate $changes,
        \HH\EnumClass\Label<Models\DbtExampleFields, \Hacklar\Column<?string>>
            $column,
        string $expected,
    ): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtExample::query($db)->insert(vec[
            shape('name' => 'Taylor Otwell', 'title' => 'Mr.'),
        ]);

        await Models\DbtExample::query($db)->update($changes);

        self::assertSame(
            1,
            await Models\DbtExample::query($db)
                ->where(#name, 'Taylor Otwell')
                ->where(#title, 'Mr.')
                ->where($column, $expected)
                ->count(),
        );
    }

    private static async function seedCredits(): Awaitable<Connection> {
        $db = await integration_database();
        await Models\DbtExample::query($db)->insert(vec[
            shape('name' => 'A', 'credits' => 30),
            shape('name' => 'B', 'credits' => 10),
            shape('name' => 'C', 'credits' => 40),
            shape('name' => 'D', 'credits' => 20),
        ]);
        return $db;
    }
}

enum StringStatus: string as string {
    draft = 'draft';
    pending = 'pending';
    done = 'done';
}

<<__EntryPoint>>
async function laravel_integration_query_builder_update_test(
): Awaitable<void> {
    await (new QueryBuilderUpdateTest())->run();
}
