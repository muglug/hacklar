namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\Model as Eloquent;
use function Hacklar\Test\Laravel\Integration\Database\integration_database;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentTimestampsTest.php.
 *
 * UserWithCreatedAndUpdated, UserWithCreated and UserWithUpdated become the
 * fixtures DbtTsUser, DbtTsUserCreated and DbtTsUserUpdated over an
 * in-memory SQLite database. The models with one timestamp map only that
 * column in the fixture's "timestamps" option, Laravel's UPDATED_AT or
 * CREATED_AT = null, and keep the 'U' date format.
 *
 * Hack-forced differences:
 * - There is no Carbon::setTestNow(). The creation tests check that the
 *   timestamp falls between the clock readings around create(), and the
 *   withoutTimestamps() tests start from a stored 1995 timestamp.
 */
final class DatabaseEloquentTimestampsTest extends TestCase {
    public async function testUserWithCreatedAtAndUpdatedAt(): Awaitable<void> {
        $db = await integration_database();
        $before = \time();
        $user = await Models\DbtTsUser::create(
            $db,
            shape('email' => 'test@test.com'),
        );
        $after = \time();

        self::assertBetween($before, $after, $user->created_at);
        self::assertBetween($before, $after, $user->updated_at);
    }

    public async function testUserWithCreatedAt(): Awaitable<void> {
        $db = await integration_database();
        $before = \time();
        $user = await Models\DbtTsUserCreated::create(
            $db,
            shape('email' => 'test@test.com'),
        );
        $after = \time();

        $created = (int)$user->created_at;
        self::assertGreaterThanOrEqual($before, $created);
        self::assertLessThanOrEqual($after, $created);
        self::assertNull($user->getUpdatedAtColumn());
    }

    public async function testUserWithUpdatedAt(): Awaitable<void> {
        $db = await integration_database();
        $before = \time();
        $user = await Models\DbtTsUserUpdated::create(
            $db,
            shape('email' => 'test@test.com'),
        );
        $after = \time();

        $updated = (int)$user->updated_at;
        self::assertGreaterThanOrEqual($before, $updated);
        self::assertLessThanOrEqual($after, $updated);
        self::assertNull($user->getCreatedAtColumn());
    }

    public async function testWithoutTimestamp(): Awaitable<void> {
        $db = await integration_database();
        $user = await self::oldUser($db);

        self::assertTrue($user->usesTimestamps());

        await $user::withoutTimestamps(async () ==> {
            self::assertFalse($user->usesTimestamps());

            await $user::withoutTimestamps(async () ==> {
                self::assertFalse($user->usesTimestamps());
            });

            self::assertFalse($user->usesTimestamps());
            await $user->update(shape('email' => 'bar@example.com'));
        });

        self::assertTrue($user->usesTimestamps());
        self::assertSame('1995-01-01 00:00:00', $user->updated_at);
        self::assertSame('bar@example.com', $user->email);
    }

    public async function testWithoutTimestampWhenAlreadyIgnoringTimestamps(
    ): Awaitable<void> {
        $db = await integration_database();
        $user = await self::oldUser($db);

        $user->timestamps = false;

        self::assertFalse($user->usesTimestamps());

        await $user::withoutTimestamps(async () ==> {
            self::assertFalse($user->usesTimestamps());
            await $user->update(shape('email' => 'bar@example.com'));
        });

        self::assertFalse($user->usesTimestamps());
        self::assertSame('1995-01-01 00:00:00', $user->updated_at);
        self::assertSame('bar@example.com', $user->email);
    }

    public async function testWithoutTimestampRestoresWhenClosureThrowsException(
    ): Awaitable<void> {
        $db = await integration_database();
        $user = await Models\DbtTsUser::create(
            $db,
            shape('email' => 'foo@example.com'),
        );

        $user->timestamps = true;

        try {
            await $user::withoutTimestamps(async () ==> {
                self::assertFalse($user->usesTimestamps());
                throw new \RuntimeException();
            });
            self::fail('Expected RuntimeException');
        } catch (\RuntimeException $_) {
            //
        }

        self::assertTrue($user->timestamps);
        self::assertTrue($user->usesTimestamps());
    }

    public async function testWithoutTimestampsRespectsClasses(
    ): Awaitable<void> {
        $db = await integration_database();
        $a = new Models\DbtTsUser($db, shape('email' => 'a@example.com'));
        $b = new Models\DbtTsUser($db, shape('email' => 'b@example.com'));
        $z =
            new Models\DbtTsUserUpdated($db, shape('email' => 'z@example.com'));
        $user = Models\DbtTsUser::class;
        $updated = Models\DbtTsUserUpdated::class;

        $check = (bool $aIgnored, bool $zIgnored) ==> {
            self::assertSame(!$aIgnored, $a->usesTimestamps());
            self::assertSame(!$aIgnored, $b->usesTimestamps());
            self::assertSame(!$zIgnored, $z->usesTimestamps());
            self::assertSame($aIgnored, Eloquent::isIgnoringTimestamps($user));
            self::assertSame(
                $zIgnored,
                Eloquent::isIgnoringTimestamps($updated),
            );
        };

        $check(false, false);
        await Eloquent::withoutTimestamps(async () ==> $check(true, true));
        $check(false, false);
        await Models\DbtTsUser::withoutTimestamps(
            async () ==> $check(true, false),
        );
        $check(false, false);
        await Models\DbtTsUserUpdated::withoutTimestamps(
            async () ==> $check(false, true),
        );
        $check(false, false);
        await Eloquent::withoutTimestampsOn(
            vec[],
            async () ==> $check(false, false),
        );
        $check(false, false);
        await Eloquent::withoutTimestampsOn(
            vec[$user],
            async () ==> $check(true, false),
        );
        $check(false, false);
        await Eloquent::withoutTimestampsOn(
            vec[$updated],
            async () ==> $check(false, true),
        );
        $check(false, false);
        await Eloquent::withoutTimestampsOn(
            vec[$user, $updated],
            async () ==> $check(true, true),
        );
        $check(false, false);
    }

    private static function assertBetween(
        int $before,
        int $after,
        ?string $timestamp,
    ): void {
        self::assertNotNull($timestamp);
        $time = (new \DateTimeImmutable($timestamp ?? ''))->getTimestamp();
        self::assertGreaterThanOrEqual($before, $time);
        self::assertLessThanOrEqual($after, $time);
    }

    private static function oldUser(
        Connection $db,
    ): Awaitable<Models\DbtTsUser> {
        return Models\DbtTsUser::query($db)->forceCreate(shape(
            'email' => 'foo@example.com',
            'created_at' => '1995-01-01 00:00:00',
            'updated_at' => '1995-01-01 00:00:00',
        ));
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_timestamps_test(): Awaitable<void> {
    await (new DatabaseEloquentTimestampsTest())->run();
}
