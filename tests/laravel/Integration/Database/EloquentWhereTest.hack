namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\{Comparison, Sql};
use type HackCompat\Database\ReportQuery;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\ModelNotFoundException;
use type Illuminate\Database\MultipleRecordsFoundException;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentWhereTest.php.
 *
 * The users table becomes the fixture DbtUser over an in-memory SQLite
 * database, with column labels in place of names.
 *
 * Hack-forced differences:
 * - where(['name' => ..., 'email' => ...]) becomes chained where() calls,
 *   its "or" form orWhere(), and orWhere() of a second map, whose
 *   pairs Laravel joins with "or", an anyOf() group; a column map has no
 *   typed meaning.
 * - whereIn() with a query becomes whereInQuery() with a typed report
 *   query; the closure form builds the same query.
 * - whereIntegerInRaw() takes ints, so the string-key case casts.
 *
 * Left out:
 * - testWhereInCanAcceptQueryable's whereNotIn() with a DB::table() query:
 *   whereNotIn() takes values only.
 */
final class EloquentWhereTest extends TestCase {
    public async function testWhereAndWhereOrBehavior(): Awaitable<void> {
        $db = await integration_database();
        $firstUser =
            await self::user($db, 'test-name', 'test-email', 'test-address');
        $secondUser =
            await self::user($db, 'test-name1', 'test-email1', 'test-address1');
        $q = () ==> Models\DbtUser::query($db);

        self::assertTrue(
            $firstUser->is(
                await $q()->where(#name, $firstUser->name, Comparison::EQ)
                    ->first(),
            ),
        );
        self::assertTrue(
            $firstUser->is(await $q()->where(#name, $firstUser->name)->first()),
        );
        self::assertTrue(
            $firstUser->is(
                await $q()
                    ->where(#name, $firstUser->name)
                    ->where(#email, $firstUser->email)
                    ->first(),
            ),
        );
        self::assertNull(
            await $q()
                ->where(#name, $firstUser->name)
                ->where(#email, $secondUser->email)
                ->first(),
        );
        self::assertTrue(
            $secondUser->is(
                await $q()
                    ->where(#name, 'wrong-name')
                    ->orWhere(#email, $secondUser->email)
                    ->first(),
            ),
        );
        self::assertTrue(
            $firstUser->is(
                await $q()
                    ->where(#name, 'test-name')
                    ->where(#email, 'test-email')
                    ->first(),
            ),
        );
        self::assertNull(
            await $q()
                ->where(#name, 'test-name')
                ->where(#email, 'test-email1')
                ->first(),
        );
        self::assertTrue(
            $secondUser->is(
                await $q()
                    ->where(#name, 'wrong-name')
                    ->orWhere(#email, 'test-email1')
                    ->first(),
            ),
        );

        $either = () ==> $q()->anyOf(
            $w ==> $w
                ->whereNested(
                    $a ==> $a->where(#name, 'test-name')
                        ->where(#email, 'test-email1'),
                )
                ->anyOf(
                    $b ==> $b->where(#name, 'test-name1')
                        ->where(#address, 'wrong-address'),
                ),
        );
        self::assertSame(1, await $either()->count());
        self::assertTrue($secondUser->is(await $either()->first()));
    }

    public async function testWhereNot(): Awaitable<void> {
        $db = await integration_database();
        $firstUser =
            await self::user($db, 'test-name', 'test-email', 'test-address');
        $secondUser =
            await self::user($db, 'test-name1', 'test-email1', 'test-address1');
        $q = () ==> Models\DbtUser::query($db);

        self::assertTrue(
            $secondUser->is(
                await $q()
                    ->whereNot(
                        $query ==> $query->where(#name, $firstUser->name),
                    )
                    ->first(),
            ),
        );
        self::assertTrue(
            $firstUser->is(
                await $q()
                    ->where(#name, $firstUser->name)
                    ->whereNot(
                        $query ==> $query->where(#email, $secondUser->email),
                    )
                    ->first(),
            ),
        );
        self::assertTrue(
            $secondUser->is(
                await $q()
                    ->where(#name, 'wrong-name')
                    ->orWhereNot(
                        $query ==> $query->where(#email, $firstUser->email),
                    )
                    ->first(),
            ),
        );
    }

    public async function testWhereIn(): Awaitable<void> {
        $db = await integration_database();
        $user1 =
            await self::user($db, 'test-name1', 'test-email1', 'test-address1');
        $user2 =
            await self::user($db, 'test-name2', 'test-email2', 'test-address2');
        await self::user($db, 'test-name2', 'test-email3', 'test-address3');
        $q = () ==> Models\DbtUser::query($db);

        self::assertTrue($user2->is(await $q()->whereIn(#id, vec[2])->first()));

        $users = await $q()->whereIn(#id, vec[1, 2, 22])->get();
        self::assertTrue($user1->is($users[0]));
        self::assertTrue($user2->is($users[1]));
        self::assertCount(2, $users);

        $users = await $q()
            ->whereIn(#email, vec['test-email1', 'test-email2'])
            ->get();
        self::assertTrue($user1->is($users[0]));
        self::assertTrue($user2->is($users[1]));
        self::assertCount(2, $users);

        $users = await $q()
            ->whereIn(#id, vec[1])
            ->orWhereIn(#email, vec['test-email1', 'test-email2'])
            ->get();
        self::assertTrue($user1->is($users[0]));
        self::assertTrue($user2->is($users[1]));
        self::assertCount(2, $users);
    }

    public async function testWhereInCanAcceptQueryable(): Awaitable<void> {
        $db = await integration_database();
        await self::user($db, 'test-name1', 'test-email1', 'test-address1');
        $user2 =
            await self::user($db, 'test-name2', 'test-email2', 'test-address2');
        $user3 =
            await self::user($db, 'test-name2', 'test-email3', 'test-address3');

        $query = (new ReportQuery('dbt_users', vec[Sql::identifier('name')]))
            ->where(Sql::compare('id', Comparison::GT, 1));
        $users = await Models\DbtUser::query($db)
            ->whereInQuery(#name, $query)
            ->get();

        self::assertTrue($user2->is($users[0]));
        self::assertTrue($user3->is($users[1]));
        self::assertCount(2, $users);
    }

    public async function testWhereIntegerInRaw(): Awaitable<void> {
        $db = await integration_database();
        $user1 =
            await self::user($db, 'test-name1', 'test-email1', 'test-address1');
        $user2 =
            await self::user($db, 'test-name2', 'test-email2', 'test-address2');
        $user3 =
            await self::user($db, 'test-name2', 'test-email3', 'test-address3');
        $q = () ==> Models\DbtUser::query($db);

        $users = await $q()->whereIntegerInRaw(#id, vec[1, 2, 5])->get();
        self::assertTrue($user1->is($users[0]));
        self::assertTrue($user2->is($users[1]));
        self::assertCount(2, $users);

        $users = await $q()->whereIntegerNotInRaw(#id, vec[2])->get();
        self::assertTrue($user1->is($users[0]));
        self::assertTrue($user3->is($users[1]));
        self::assertCount(2, $users);

        $users = await $q()
            ->whereIntegerInRaw(#id, vec[(int)'1', (int)'2'])
            ->get();
        self::assertTrue($user1->is($users[0]));
        self::assertTrue($user2->is($users[1]));
        self::assertCount(2, $users);
    }

    public async function testFirstWhere(): Awaitable<void> {
        $db = await integration_database();
        $firstUser =
            await self::user($db, 'test-name', 'test-email', 'test-address');
        $secondUser =
            await self::user($db, 'test-name1', 'test-email1', 'test-address1');
        $q = () ==> Models\DbtUser::query($db);

        self::assertTrue(
            $firstUser->is(
                await $q()->firstWhere(#name, $firstUser->name, Comparison::EQ),
            ),
        );
        self::assertTrue(
            $firstUser->is(await $q()->firstWhere(#name, $firstUser->name)),
        );
        self::assertTrue(
            $firstUser->is(
                await $q()
                    ->where(#name, $firstUser->name)
                    ->firstWhere(#email, $firstUser->email),
            ),
        );
        self::assertNull(
            await $q()
                ->where(#name, $firstUser->name)
                ->firstWhere(#email, $secondUser->email),
        );
        self::assertTrue(
            $secondUser->is(
                await $q()
                    ->where(#name, 'wrong-name')
                    ->orWhere(#email, 'test-email1')
                    ->first(),
            ),
        );
    }

    public async function testSole(): Awaitable<void> {
        $db = await integration_database();
        $expected =
            await self::user($db, 'test-name', 'test-email', 'test-address');

        self::assertTrue(
            $expected->is(
                await Models\DbtUser::query($db)->where(#name, 'test-name')
                    ->sole(),
            ),
        );
    }

    public async function testSoleFailsForMultipleRecords(): Awaitable<void> {
        $db = await integration_database();
        await self::user($db, 'test-name', 'test-email', 'test-address');
        await self::user($db, 'test-name', 'other-email', 'other-address');

        try {
            await Models\DbtUser::query($db)->where(#name, 'test-name')->sole();
            self::fail('Expected MultipleRecordsFoundException');
        } catch (MultipleRecordsFoundException $e) {
            self::assertSame(2, $e->getCount());
        }
    }

    public async function testSoleFailsIfNoRecords(): Awaitable<void> {
        $db = await integration_database();
        try {
            await Models\DbtUser::query($db)->where(#name, 'test-name')->sole();
            self::fail('Expected ModelNotFoundException');
        } catch (ModelNotFoundException $e) {
            self::assertSame(Models\DbtUser::class, $e->getModel());
        }
    }

    public async function testSoleValue(): Awaitable<void> {
        $db = await integration_database();
        await self::user($db, 'test-name', 'test-email', 'test-address');

        self::assertSame(
            'test-name',
            await Models\DbtUser::query($db)
                ->where(#name, 'test-name')
                ->soleValue(#name),
        );
    }

    public async function testChunkMap(): Awaitable<void> {
        $db = await integration_database();
        await self::user($db, 'first-name', 'first-email', 'first-address');
        await self::user($db, 'second-name', 'second-email', 'second-address');

        $db->enableQueryLog();
        $results = await Models\DbtUser::query($db)
            ->orderBy(#id)
            ->chunkMap(async $user ==> $user->name, 1);

        self::assertCount(2, $results);
        self::assertSame('first-name', $results[0]);
        self::assertSame('second-name', $results[1]);
        self::assertCount(3, $db->getQueryLog());
    }

    private static function user(
        Connection $db,
        string $name,
        string $email,
        string $address,
    ): Awaitable<Models\DbtUser> {
        return Models\DbtUser::create(
            $db,
            shape('name' => $name, 'email' => $email, 'address' => $address),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_where_test(): Awaitable<void> {
    await (new EloquentWhereTest())->run();
}
