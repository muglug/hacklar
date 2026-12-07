namespace Hacklar\Contracts\Auth;

// Remember tokens are managed by the browser session store.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Framework contract for application user stores. */
interface UserProvider<TUser as nonnull> {
    public function retrieveById(string $identifier): Awaitable<?TUser>;

    public function retrieveByCredentials(
        dict<string, string> $credentials,
    ): Awaitable<?TUser>;

    public function validateCredentials(
        TUser $user,
        dict<string, string> $credentials,
    ): Awaitable<bool>;

    public function rehashPasswordIfRequired(
        TUser $user,
        dict<string, string> $credentials,
        bool $force = false,
    ): Awaitable<void>;
}
