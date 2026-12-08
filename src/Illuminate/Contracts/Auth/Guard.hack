namespace Illuminate\Contracts\Auth;

use type Illuminate\Http\Request;

interface Guard<TUser as nonnull> {
    public function user(Request $request): Awaitable<?TUser>;
    public function id(Request $request): Awaitable<?string>;
    public function check(Request $request): Awaitable<bool>;
    public function guest(Request $request): Awaitable<bool>;
    // Whether the request already carries a user, without looking one up.
    public function hasUser(Request $request): bool;

    public function validate(
        dict<string, string> $credentials = dict[],
    ): Awaitable<bool>;

    public function setUser(Request $request, TUser $user): Awaitable<void>;
}
