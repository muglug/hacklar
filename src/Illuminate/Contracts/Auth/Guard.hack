namespace Illuminate\Contracts\Auth;

use type Illuminate\Http\Request;

// Laravel types guards by the Authenticatable contract. The user type here
// is covariant, so a guard of a concrete user class is a guard of
// Authenticatable users, and setUser() takes any Authenticatable as
// Laravel's does; a guard checks it against its user class at runtime.
interface Guard<+TUser as Authenticatable> {
    public function user(Request $request): Awaitable<?TUser>;
    public function id(Request $request): Awaitable<?string>;
    public function check(Request $request): Awaitable<bool>;
    public function guest(Request $request): Awaitable<bool>;
    // Whether the request already carries a user, without looking one up.
    public function hasUser(Request $request): bool;

    public function validate(
        dict<string, string> $credentials = dict[],
    ): Awaitable<bool>;

    public function setUser(
        Request $request,
        Authenticatable $user,
    ): Awaitable<this>;
}
