namespace Hacklar\Test\Laravel\Auth;

use namespace App\Models;
use type Hacklar\{Executor, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\EloquentUserProvider;
use type Illuminate\Contracts\Hashing\Hasher;
use type Illuminate\Hashing\BcryptHasher;

/**
 * Port of laravel/framework tests/Auth/AuthEloquentUserProviderTest.php.
 *
 * Hack differences: the provider is configured with a typed query over the
 * generated App\Models\Users model, whose columns stand in for the stub's:
 * email for username, score for group, bio for name, and name holds the
 * password hash. Lookups use only the configured lookup columns, and a
 * lookup matching more than one row finds nobody, where Laravel takes the
 * first. The "null password" user is an unsaved model, which has no stored
 * password.
 * Left out: testRetrieveByTokenReturnsUser,
 * testRetrieveTokenWithBadIdentifierReturnsNull and
 * testRetrieveByBadTokenReturnsNull (remember tokens belong to the
 * session store); testRetrieveByCredentialsAcceptsCallback and the
 * closure credential of testRegistersQueryHandler (credentials are typed
 * dict<string, string>; the query callback itself is ported).
 */
final class AuthEloquentUserProviderTest extends TestCase {
    public async function testRetrieveByIDReturnsUser(): Awaitable<void> {
        $provider = await self::newProvider();
        $user = await $provider->retrieveById('1');

        self::assertSame(1, $user?->id);
        self::assertSame('other', $user?->bio);
    }

    public async function testRetrievingWithOnlyPasswordCredentialReturnsNull(
    ): Awaitable<void> {
        $provider = await self::newProvider();
        self::assertNull(
            await $provider->retrieveByCredentials(
                dict['api_password' => 'foo'],
            ),
        );
    }

    public async function testRetrieveByCredentialsReturnsUser(
    ): Awaitable<void> {
        $provider = await self::newProvider();
        $user = await $provider->retrieveByCredentials(
            dict['email' => 'dayle', 'score' => '2'],
        );

        self::assertSame('taylor', $user?->bio);
    }

    public async function testRetrieveByCredentialsWithMultiplyPasswordsReturnsNull(
    ): Awaitable<void> {
        $provider = await self::newProvider();
        self::assertNull(
            await $provider->retrieveByCredentials(
                dict['password' => 'dayle', 'password2' => 'night'],
            ),
        );
    }

    public async function testCredentialValidation(): Awaitable<void> {
        $hasher = new BcryptHasher(dict['rounds' => 4]);
        $connection = await self::newConnection();
        await self::setPassword($connection, $hasher->make('plain'));
        $provider = self::provider($connection, $hasher);
        $user = await $provider->retrieveById('3');

        self::assertTrue(
            await $provider->validateCredentials(
                $user as nonnull,
                dict['password' => 'plain'],
            ),
        );
    }

    public async function testCredentialValidationFailed(): Awaitable<void> {
        $hasher = new BcryptHasher(dict['rounds' => 4]);
        $connection = await self::newConnection();
        await self::setPassword($connection, $hasher->make('plain'));
        $provider = self::provider($connection, $hasher);
        $user = await $provider->retrieveById('3');

        self::assertFalse(
            await $provider->validateCredentials(
                $user as nonnull,
                dict['password' => 'wrong'],
            ),
        );
    }

    public async function testCredentialValidationFailsGracefullyWithNullPassword(
    ): Awaitable<void> {
        $hasher = new DatabaseUserProviderTestHasher();
        $connection = await self::newConnection();
        $provider = self::provider($connection, $hasher);

        self::assertFalse(
            await $provider->validateCredentials(
                new Models\Users($connection),
                dict['password' => 'plain'],
            ),
        );
        self::assertSame(0, $hasher->checks);
    }

    public async function testRehashPasswordIfRequired(): Awaitable<void> {
        $connection = await self::newConnection();
        await self::setPassword(
            $connection,
            (new BcryptHasher(dict['rounds' => 4]))->make('plain'),
        );
        $hasher = new BcryptHasher(dict['rounds' => 5]);
        $provider = self::provider($connection, $hasher);
        $user = await $provider->retrieveById('3');

        await $provider->rehashPasswordIfRequired(
            $user as nonnull,
            dict['password' => 'plain'],
        );

        $hash = await self::password($connection);
        self::assertTrue($hasher->check('plain', $hash));
        self::assertFalse($hasher->needsRehash($hash));
        self::assertSame($hash, $user->name);
    }

    public async function testDontRehashPasswordIfNotRequired(
    ): Awaitable<void> {
        $hasher = new BcryptHasher(dict['rounds' => 5]);
        $connection = await self::newConnection();
        $hash = $hasher->make('plain');
        await self::setPassword($connection, $hash);
        $provider = self::provider($connection, $hasher);
        $user = await $provider->retrieveById('3');

        await $provider->rehashPasswordIfRequired(
            $user as nonnull,
            dict['password' => 'plain'],
        );

        self::assertSame($hash, await self::password($connection));
    }

    public async function testModelsCanBeCreated(): Awaitable<void> {
        $provider = await self::newProvider();
        self::assertInstanceOf(Models\Users::class, $provider->createModel());
        self::assertSame(Models\Users::class, $provider->getModel());
    }

    public async function testRegistersQueryHandler(): Awaitable<void> {
        $callback = (
            \Illuminate\Database\Eloquent\Builder<
                Models\UsersFields,
                Models\Users,
                Models\UsersRelations,
            > $builder,
        ): void ==> {
            $builder->whereIn(#score, vec[1, 2]);
        };
        $provider = await self::newProvider();
        $provider->withQuery($callback);
        $user =
            await $provider->retrieveByCredentials(dict['email' => 'dayle']);

        self::assertSame('taylor', $user?->bio);
        self::assertSame($callback, $provider->getQueryCallback());
    }

    private static async function newConnection(): Awaitable<Executor> {
        $connection =
            await \Illuminate\Database\Connectors\SQLiteConnector::open(
                ':memory:',
            );
        await $connection->execute(Sql::raw(
            'CREATE TABLE users (id BIGINT PRIMARY KEY, name TEXT NOT NULL, email TEXT NOT NULL, bio TEXT, score INTEGER NOT NULL)',
        ));
        await $connection->execute(Sql::raw(
            'INSERT INTO users VALUES (1, \'\', \'dayle\', \'other\', 3), (2, \'\', \'sam\', \'third\', 1), (3, \'hash\', \'dayle\', \'taylor\', 2)',
        ));
        return $connection;
    }

    private static function provider(
        Executor $connection,
        Hasher $hasher,
    ): EloquentUserProvider<
        Models\UsersFields,
        Models\Users,
        Models\UsersRelations,
    > {
        return new EloquentUserProvider(
            $connection,
            $hasher,
            shape(
                'query' => (Executor $connection) ==>
                    Models\Users::query($connection),
                'password' => Models\UsersFields::name,
                'lookup' =>
                    vec[Models\UsersFields::email, Models\UsersFields::score],
            ),
        );
    }

    private static async function newProvider(): Awaitable<EloquentUserProvider<
        Models\UsersFields,
        Models\Users,
        Models\UsersRelations,
    >> {
        return self::provider(
            await self::newConnection(),
            new BcryptHasher(dict['rounds' => 4]),
        );
    }

    private static async function setPassword(
        Executor $connection,
        string $hash,
    ): Awaitable<void> {
        await $connection->execute(
            Sql::raw('UPDATE users SET name = ')
                ->then(Sql::value($hash))
                ->then(Sql::raw(' WHERE id = 3')),
        );
    }

    private static async function password(
        Executor $connection,
    ): Awaitable<string> {
        $rows = (
            await $connection->execute(
                Sql::raw('SELECT name FROM users WHERE id = 3'),
            )
        )['rows'];
        return ($rows[0]['name'] ?? null) as string;
    }
}

<<__EntryPoint>>
async function laravel_auth_auth_eloquent_user_provider_test(
): Awaitable<void> {
    await (new AuthEloquentUserProviderTest())->run();
}
