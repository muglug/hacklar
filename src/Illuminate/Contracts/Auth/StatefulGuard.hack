namespace Illuminate\Contracts\Auth;

use type Illuminate\Http\{Request, Response};

/* HAKANA_IGNORE[InterfaceSingleImplementor] Framework contract for application session guards. */
interface StatefulGuard<+TUser as Authenticatable> extends Guard<TUser> {
    public function attempt(
        Request $request,
        dict<string, string> $credentials,
        bool $remember = false,
    ): Awaitable<?Response>;

    public function once(
        Request $request,
        dict<string, string> $credentials,
    ): Awaitable<bool>;

    public function login(
        Request $request,
        Authenticatable $user,
        bool $remember = false,
    ): Awaitable<Response>;

    public function loginUsingId(
        Request $request,
        string $id,
        bool $remember = false,
    ): Awaitable<?(TUser, Response)>;

    public function onceUsingId(
        Request $request,
        string $id,
    ): Awaitable<?TUser>;
    public function viaRemember(Request $request): Awaitable<bool>;
    public function logout(Request $request): Awaitable<Response>;
}
