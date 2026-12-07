namespace Hacklar\Contracts\Auth;

use type Hacklar\Http\Request;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Framework contract for application guards. */
interface Guard<TUser as nonnull> {
    public function user(Request $request): Awaitable<?TUser>;
    public function id(Request $request): Awaitable<?string>;
    public function check(Request $request): Awaitable<bool>;
    public function isGuest(Request $request): Awaitable<bool>;

    public function validate(
        dict<string, string> $credentials,
    ): Awaitable<bool>;

    public function setUser(Request $request, TUser $user): Awaitable<void>;
}
