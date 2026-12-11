namespace Hacklar\Test\Laravel\Auth;

use type Hacklar\{Executor, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\{DatabaseUserProvider, GenericUser};
use type Illuminate\Contracts\Hashing\Hasher;
use type Illuminate\Hashing\BcryptHasher;

/**
 * Port of laravel/framework tests/Auth/AuthDatabaseUserProviderTest.php.
 *
 * Hack differences: identifiers are strings; the provider looks users up
 * only by its lookup columns (here id, username and group), and a lookup
 * that matches more than one row finds nobody, where Laravel takes the
 * first. Rows are read and written through Hacklar\Sql.
 * Left out: testRetrieveByTokenReturnsUser,
 * testRetrieveTokenWithBadIdentifierReturnsNull and
 * testRetrieveByBadTokenReturnsNull (remember tokens belong to the
 * session store, not the provider); testRetrieveByCredentialsAcceptsCallback
 * and the array-valued group credential (credentials are typed
 * dict<string, string>, so neither closures nor whereIn lists).
 */
final class AuthDatabaseUserProviderTest extends TestCase {
    public async function testRetrieveByIDReturnsUserWhenUserIsFound(
    ): Awaitable<void> {
        $provider = await self::newProvider();
        $user = await $provider->retrieveById('3');

        self::assertInstanceOf(GenericUser::class, $user);
        self::assertSame('3', $user?->getAuthIdentifier());
        self::assertSame('taylor', $user?->getAttribute('name'));
    }

    public async function testRetrieveByIDReturnsNullWhenUserIsNotFound(
    ): Awaitable<void> {
        $provider = await self::newProvider();
        self::assertNull(await $provider->retrieveById('99'));
    }

    public async function testRetrieveByCredentialsReturnsUserWhenUserIsFound(
    ): Awaitable<void> {
        $provider = await self::newProvider();
        $user = await $provider->retrieveByCredentials(
            dict['username' => 'dayle', 'password' => 'foo', 'group' => 'one'],
        );

        self::assertInstanceOf(GenericUser::class, $user);
        self::assertSame('3', $user?->getAuthIdentifier());
        self::assertSame('taylor', $user?->getAttribute('name'));
    }

    public async function testRetrieveByCredentialsReturnsNullWhenUserIsFound(
    ): Awaitable<void> {
        $provider = await self::newProvider();
        self::assertNull(
            await $provider->retrieveByCredentials(
                dict['username' => 'nobody'],
            ),
        );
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
        $provider = await self::newProvider($hasher);
        $user = new GenericUser(dict['password' => $hasher->make('plain')]);

        self::assertTrue(
            await $provider->validateCredentials(
                $user,
                dict['password' => 'plain'],
            ),
        );
    }

    public async function testCredentialValidationFails(): Awaitable<void> {
        $hasher = new BcryptHasher(dict['rounds' => 4]);
        $provider = await self::newProvider($hasher);
        $user = new GenericUser(dict['password' => $hasher->make('plain')]);

        self::assertFalse(
            await $provider->validateCredentials(
                $user,
                dict['password' => 'wrong'],
            ),
        );
    }

    public async function testCredentialValidationFailsGracefullyWithNullPassword(
    ): Awaitable<void> {
        $hasher = new DatabaseUserProviderTestHasher();
        $provider = await self::newProvider($hasher);
        $user = new GenericUser(dict['password' => null]);

        self::assertFalse(
            await $provider->validateCredentials(
                $user,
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

    private static async function newConnection(): Awaitable<Executor> {
        $connection =
            await \Illuminate\Database\Connectors\SQLiteConnector::open(
                ':memory:',
            );
        await $connection->execute(Sql::raw(
            'create table "foo" ("id" integer primary key, "username" text, "group" text, "name" text, "password" text, "remember_token" text)',
        ));
        await $connection->execute(Sql::raw(
            'insert into "foo" values (1, \'dayle\', \'three\', \'other\', null, null), (2, \'sam\', \'one\', \'third\', null, null), (3, \'dayle\', \'one\', \'taylor\', null, \'a\')',
        ));
        return $connection;
    }

    private static function provider(
        Executor $connection,
        Hasher $hasher,
    ): DatabaseUserProvider {
        return new DatabaseUserProvider(
            $connection,
            $hasher,
            'foo',
            'id',
            'password',
            keyset['id', 'username', 'group'],
        );
    }

    private static async function newProvider(
        ?Hasher $hasher = null,
    ): Awaitable<DatabaseUserProvider> {
        return self::provider(
            await self::newConnection(),
            $hasher ?? new BcryptHasher(dict['rounds' => 4]),
        );
    }

    private static async function setPassword(
        Executor $connection,
        string $hash,
    ): Awaitable<void> {
        await $connection->execute(
            Sql::raw('update "foo" set "password" = ')
                ->then(Sql::value($hash))
                ->then(Sql::raw(' where "id" = 3')),
        );
    }

    private static async function password(
        Executor $connection,
    ): Awaitable<string> {
        $rows = (
            await $connection->execute(
                Sql::raw('select "password" from "foo" where "id" = 3'),
            )
        )['rows'];
        return ($rows[0]['password'] ?? null) as string;
    }
}

// Laravel's Double::for(Hasher::class) expecting check() never to run.
final class DatabaseUserProviderTestHasher implements Hasher {
    public int $checks = 0;

    public function info(string $_hashedValue): dict<arraykey, mixed> {
        return dict[];
    }

    public function make(
        string $value,
        dict<string, mixed> $_options = dict[],
    ): string {
        return $value;
    }

    public function check(
        string $value,
        ?string $hashedValue,
        dict<string, mixed> $_options = dict[],
    ): bool {
        $this->checks++;
        return $value === $hashedValue;
    }

    public function needsRehash(
        string $_hashedValue,
        dict<string, mixed> $_options = dict[],
    ): bool {
        return false;
    }
}

<<__EntryPoint>>
async function laravel_auth_auth_database_user_provider_test(
): Awaitable<void> {
    await (new AuthDatabaseUserProviderTest())->run();
}
