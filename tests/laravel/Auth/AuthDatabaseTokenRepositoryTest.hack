namespace Hacklar\Test\Laravel\Auth;

use type Hacklar\{Clock, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\Passwords\DatabaseTokenRepository;
use type Illuminate\Contracts\Auth\CanResetPassword;
use type Illuminate\Database\Connection;
use type Illuminate\Hashing\BcryptHasher;

/**
 * Port of laravel/framework tests/Auth/AuthDatabaseTokenRepositoryTest.php.
 *
 * The table is created with raw SQL rather than the schema builder, rows
 * are inserted and read through Hacklar\Sql rather than the string-column
 * query builder, and Carbon's test clock becomes a frozen Hacklar\Clock
 * shared by the test and the repository. Repository calls are async, so
 * each is awaited.
 */
final class AuthDatabaseTokenRepositoryTest extends TestCase {
    public async function testCreateInsertsNewRecordIntoTable(
    ): Awaitable<void> {
        $repo = await self::getRepo();
        $user = new DatabaseTokenRepositoryTestUser('email');

        $token = await $repo->create($user);

        self::assertGreaterThan(1, \HH\Lib\Str\length($token));
        self::assertTrue(await $repo->exists($user, $token));
    }

    public async function testExistReturnsFalseIfNoRowFoundForUser(
    ): Awaitable<void> {
        $repo = await self::getRepo();
        self::assertFalse(
            await $repo->exists(
                new DatabaseTokenRepositoryTestUser('email'),
                'token',
            ),
        );
    }

    public async function testExistReturnsFalseIfRecordIsExpired(
    ): Awaitable<void> {
        $clock = new Clock('UTC', 1700000000);
        $repo = await self::getRepo($clock);
        $user = new DatabaseTokenRepositoryTestUser('email');
        await self::insertToken(
            $repo,
            'email',
            'token',
            $clock->timestamp() - 300000,
        );

        self::assertFalse(await $repo->exists($user, 'token'));
    }

    public async function testExistReturnsTrueIfValidRecordExists(
    ): Awaitable<void> {
        $clock = new Clock('UTC', 1700000000);
        $repo = await self::getRepo($clock);
        $user = new DatabaseTokenRepositoryTestUser('email');
        await self::insertToken(
            $repo,
            'email',
            'token',
            $clock->timestamp() - 600,
        );

        self::assertTrue(await $repo->exists($user, 'token'));
    }

    public async function testExistReturnsFalseIfInvalidToken(
    ): Awaitable<void> {
        $clock = new Clock('UTC', 1700000000);
        $repo = await self::getRepo($clock);
        $user = new DatabaseTokenRepositoryTestUser('email');
        await self::insertToken(
            $repo,
            'email',
            'token',
            $clock->timestamp() - 600,
        );

        self::assertFalse(await $repo->exists($user, 'wrong-token'));
    }

    public async function testRecentlyCreatedReturnsFalseIfNoRowFoundForUser(
    ): Awaitable<void> {
        $repo = await self::getRepo();
        self::assertFalse(
            await $repo->recentlyCreatedToken(
                new DatabaseTokenRepositoryTestUser('email'),
            ),
        );
    }

    public async function testRecentlyCreatedReturnsTrueIfRecordIsRecentlyCreated(
    ): Awaitable<void> {
        $clock = new Clock('UTC', 1700000000);
        $repo = await self::getRepo($clock);
        $user = new DatabaseTokenRepositoryTestUser('email');
        await self::insertToken(
            $repo,
            'email',
            'token',
            $clock->timestamp() - 59,
        );

        self::assertTrue(await $repo->recentlyCreatedToken($user));
    }

    public async function testRecentlyCreatedReturnsFalseIfValidRecordExists(
    ): Awaitable<void> {
        $clock = new Clock('UTC', 1700000000);
        $repo = await self::getRepo($clock);
        $user = new DatabaseTokenRepositoryTestUser('email');
        await self::insertToken(
            $repo,
            'email',
            'token',
            $clock->timestamp() - 61,
        );

        self::assertFalse(await $repo->recentlyCreatedToken($user));
    }

    public async function testDeleteMethodDeletesByToken(): Awaitable<void> {
        $clock = new Clock('UTC', 1700000000);
        $repo = await self::getRepo($clock);
        $user = new DatabaseTokenRepositoryTestUser('email');
        await self::insertToken($repo, 'email', 'token', $clock->timestamp());

        await $repo->delete($user);

        self::assertFalse(await $repo->exists($user, 'token'));
    }

    public async function testDeleteExpiredMethodDeletesExpiredTokens(
    ): Awaitable<void> {
        $clock = new Clock('UTC', 1700000000);
        $repo = await self::getRepo($clock);
        await self::insertToken(
            $repo,
            'expired@example.com',
            'expired-token',
            $clock->timestamp() - 3700,
        );
        await self::insertToken(
            $repo,
            'recent@example.com',
            'recent-token',
            $clock->timestamp() - 10,
        );

        await $repo->deleteExpired();

        $rows = (
            await $repo->getConnection()->execute(
                Sql::raw('SELECT email FROM ')->then(Sql::identifier('table')),
            )
        )['rows'];
        self::assertSame(
            vec['recent@example.com'],
            \HH\Lib\Vec\map($rows, $row ==> ($row['email'] ?? null) as string),
        );
    }

    private static async function getRepo(
        ?Clock $clock = null,
    ): Awaitable<DatabaseTokenRepository> {
        $connection =
            await \Illuminate\Database\Connectors\SQLiteConnector::connect(
                ':memory:',
            );
        await $connection->execute(
            Sql::raw('CREATE TABLE ')->then(Sql::identifier('table'))
                ->then(Sql::raw(
                    ' (email VARCHAR(255) NOT NULL, token VARCHAR(255) NOT NULL, created_at DATETIME NULL)',
                )),
        );
        return new DatabaseTokenRepository(
            $connection,
            new BcryptHasher(dict['rounds' => 4]),
            'table',
            'key',
            3600,
            60,
            $clock,
        );
    }

    private static async function insertToken(
        DatabaseTokenRepository $repo,
        string $email,
        string $token,
        int $createdAt,
    ): Awaitable<void> {
        await \Hacklar\Writes::insert(
            $repo->getConnection(),
            'table',
            vec[dict[
                'email' => $email,
                'token' => $repo->getHasher()->make($token),
                'created_at' => (string)\gmdate('Y-m-d H:i:s', $createdAt),
            ]],
        );
    }
}

final class DatabaseTokenRepositoryTestUser implements CanResetPassword {
    public function __construct(private string $email) {}

    public function getEmailForPasswordReset(): string {
        return $this->email;
    }

    public async function sendPasswordResetNotification(
        string $_token,
    ): Awaitable<void> {}
}

<<__EntryPoint>>
async function laravel_auth_database_token_repository_test(): Awaitable<void> {
    await (new AuthDatabaseTokenRepositoryTest())->run();
}
