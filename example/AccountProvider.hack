namespace App;

use type Illuminate\Auth\{DatabaseUserProvider, GenericUser};
use type Illuminate\Contracts\Hashing\Hasher;

/**
 * The account user provider: Laravel's database provider over
 * lara_accounts, identified and looked up by email, returning Account
 * rather than GenericUser so the password broker and the verification
 * flow get a CanResetPassword and MustVerifyEmail user. Laravel registers
 * such a provider with Auth::provider(); the example builds it directly.
 */
final class AccountProvider
    implements \Illuminate\Contracts\Auth\UserProvider<Account> {
    private DatabaseUserProvider $rows;

    public function __construct(
        private \Hacklar\Executor $db,
        private Hasher $hasher,
    ) {
        $this->rows = new DatabaseUserProvider(
            $db,
            $hasher,
            'lara_accounts',
            'email',
            'password',
            keyset['email'],
        );
    }

    public function getHasher(): Hasher {
        return $this->hasher;
    }

    public async function retrieveById(
        string $identifier,
    ): Awaitable<?Account> {
        return $this->account(await $this->rows->retrieveById($identifier));
    }

    public async function retrieveByCredentials(
        dict<string, string> $credentials,
    ): Awaitable<?Account> {
        return $this->account(
            await $this->rows->retrieveByCredentials($credentials),
        );
    }

    public function validateCredentials(
        Account $user,
        dict<string, string> $credentials,
    ): Awaitable<bool> {
        return $this->rows
            ->validateCredentials(self::generic($user), $credentials);
    }

    public function rehashPasswordIfRequired(
        Account $user,
        dict<string, string> $credentials,
        bool $force = false,
    ): Awaitable<void> {
        return $this->rows->rehashPasswordIfRequired(
            self::generic($user),
            $credentials,
            $force,
        );
    }

    private function account(?GenericUser $user): ?Account {
        if ($user is null) return null;
        $password = $user->getAuthPassword();
        if ($password is null) return null;
        $verified = $user->getAttribute('email_verified_at');
        return new Account(
            $this->db,
            $user->getAuthIdentifier(),
            $password,
            $verified is string ? $verified : null,
        );
    }

    private static function generic(Account $user): GenericUser {
        return new GenericUser(
            dict[
                'email' => $user->email,
                'password' => $user->getAuthPassword(),
            ],
            'email',
            'password',
        );
    }
}
