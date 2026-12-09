namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Config\Repository as Config;
use type Illuminate\Container\Container;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Hashing\HashManager;
use type Illuminate\Support\Facades\Hash;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelHashedCastingTest.php.
 *
 * The hashed_casts table becomes the fixture DbtHashedCast over in-memory
 * SQLite; HashedCast extends it with the "hashed" cast. Each test swaps
 * the Hash facade for a manager over a config with the test's hashing.*
 * values, where Laravel sets them with Config::set().
 *
 * Hack-forced differences:
 * - Public properties cannot intercept writes, so the cast hashes new and
 *   changed values when the model is saved instead of in setAttribute().
 * - HHVM's password_get_info() reports the algorithm constant, so the
 *   bcrypt algo check compares with PASSWORD_BCRYPT.
 * - HHVM's password_hash() has no Argon2, so testHashedWithArgon checks
 *   that hashing a plain value throws "Argon2 hashing not supported.".
 *
 * Left out:
 * - The cases that keep or reject an existing Argon2 hash
 *   (testNotHashedIfAlreadyHashedWithArgon, the Higher/Lower Memory, Time
 *   and Threads cases, testPassingDifferentHashAlgorithmThrowsExceptionWithBcrypt
 *   and ...WithArgon2idAndBcrypt): HHVM's password_get_info() does not
 *   recognise Argon2 hashes, so isHashed() is false for them and the cast
 *   hashes them again instead.
 * - assertDatabaseHas becomes a read of the stored column.
 */
final class EloquentModelHashedCastingTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Hash::clearResolvedInstance();
    }

    private static function configure(dict<string, mixed> $hashing): void {
        $container = new Container();
        $container->instance<Config>(new Config(dict['hashing' => $hashing]));
        Hash::swap(new HashManager($container));
    }

    private static async function database(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_hashed_casts (id INTEGER PRIMARY KEY AUTOINCREMENT, password VARCHAR(255) NULL)',
        ));
        return $db;
    }

    private static async function stored(
        Connection $db,
        int $id,
    ): Awaitable<?string> {
        return await Models\DbtHashedCast::query($db)
            ->whereKey($id)
            ->value(#password);
    }

    private static async function assertKept(string $hash): Awaitable<void> {
        $db = await self::database();
        $subject = await HashedCast::create(shape('password' => $hash), $db);
        self::assertSame($hash, $subject->password);
        self::assertSame($hash, await self::stored($db, $subject->id));
    }

    private static async function assertRejected(
        string $hash,
    ): Awaitable<void> {
        $db = await self::database();
        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> HashedCast::create(shape('password' => $hash), $db),
            "Could not verify the hashed value's configuration.",
        );
    }

    public async function testHashedWithBcrypt(): Awaitable<void> {
        self::configure(
            dict['driver' => 'bcrypt', 'bcrypt' => dict['rounds' => 5]],
        );
        $db = await self::database();
        $subject =
            await HashedCast::create(shape('password' => 'password'), $db);
        $hash = (string)$subject->password;

        self::assertTrue(\password_verify('password', $hash));
        $info = \password_get_info($hash);
        self::assertSame(\PASSWORD_BCRYPT, $info['algo'] ?? null);
        self::assertSame(
            5,
            ($info['options'] as KeyedContainer<_, _>)['cost'] ?? null,
        );
        self::assertSame($hash, await self::stored($db, $subject->id));
    }

    public async function testNotHashedIfAlreadyHashedWithBcrypt(
    ): Awaitable<void> {
        self::configure(
            dict['driver' => 'bcrypt', 'bcrypt' => dict['rounds' => 13]],
        );
        await self::assertKept(
            '$2y$13$Hdxlvi7OZqK3/fKVNypJs.vJqQcmOo3HnnT6w7fec9FRTRYxAhuCO',
        );
    }

    public async function testNotHashedIfNullWithBrcypt(): Awaitable<void> {
        self::configure(
            dict['driver' => 'bcrypt', 'bcrypt' => dict['rounds' => 13]],
        );
        $db = await self::database();
        $subject = await HashedCast::create(shape('password' => null), $db);
        self::assertNull($subject->password);
        self::assertSame(null, await self::stored($db, $subject->id));
    }

    public async function testPassingHashWithHigherCostThrowsExceptionWithBcrypt(
    ): Awaitable<void> {
        self::configure(
            dict['driver' => 'bcrypt', 'bcrypt' => dict['rounds' => 10]],
        );
        await self::assertRejected(
            '$2y$13$Hdxlvi7OZqK3/fKVNypJs.vJqQcmOo3HnnT6w7fec9FRTRYxAhuCO',
        );
    }

    public async function testPassingHashWithLowerCostDoesNotThrowExceptionWithBcrypt(
    ): Awaitable<void> {
        self::configure(
            dict['driver' => 'bcrypt', 'bcrypt' => dict['rounds' => 13]],
        );
        await self::assertKept(
            '$2y$07$Ivc2VnUOUFtfdbXFc/Ysu.PgiwAHkDmbZQNR1OpIjKCxTxEfWLP5y',
        );
    }

    public async function testHashedWithArgon(): Awaitable<void> {
        self::configure(
            dict[
                'driver' => 'argon',
                'argon' => dict['memory' => 1234, 'threads' => 2, 'time' => 7],
            ],
        );
        $db = await self::database();
        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> HashedCast::create(shape('password' => 'password'), $db),
            'Argon2 hashing not supported.',
        );
    }

    public async function testNotHashedIfNullWithArgon(): Awaitable<void> {
        self::configure(dict[
            'driver' => 'argon',
            'argon' => dict['memory' => 1234, 'threads' => 2, 'time' => 7],
        ]);
        $db = await self::database();
        $subject = await HashedCast::create(shape('password' => null), $db);
        self::assertNull($subject->password);
        self::assertSame(null, await self::stored($db, $subject->id));
    }

    public async function testPassingDifferentHashAlgorithmThrowsExceptionWithArgonAndBcrypt(
    ): Awaitable<void> {
        self::configure(
            dict['driver' => 'argon', 'bcrypt' => dict['rounds' => 13]],
        );
        await self::assertRejected(
            '$2y$13$Hdxlvi7OZqK3/fKVNypJs.vJqQcmOo3HnnT6w7fec9FRTRYxAhuCO',
        );
    }

}

final class HashedCast extends Models\DbtHashedCast {
    <<__Override>>
    protected function casts(): dict<string, string> {
        return dict['password' => 'hashed'];
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_model_hashed_casting_test(
): Awaitable<void> {
    await (new EloquentModelHashedCastingTest())->run();
}
