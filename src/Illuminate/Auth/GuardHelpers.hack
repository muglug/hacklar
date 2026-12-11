namespace Illuminate\Auth;

use type Illuminate\Http\Request;

/**
 * Laravel's GuardHelpers, used by the request and session guards. Guards
 * here hold no user property: the authenticated principal is recorded on
 * the request (and the session's user is kept by Hacklar\BrowserAuth), so
 * each helper takes the request, check() asks the guard's id(), and
 * hasUser() reads the request's recorded principal. authenticate(),
 * setUser(), forgetUser() and the provider accessors stay on each guard,
 * whose shapes differ (see the method omissions).
 */
trait GuardHelpers {
    // Get the ID for the currently authenticated user.
    abstract public function id(Request $request): Awaitable<?string>;

    // Determine if the current user is authenticated.
    public async function check(Request $request): Awaitable<bool> {
        return (await $this->id($request)) is nonnull;
    }

    // Determine if the current user is a guest.
    public async function guest(Request $request): Awaitable<bool> {
        return !(await $this->check($request));
    }

    // Determine if the guard has a user instance: whether any guard has
    // recorded a principal on the request, without resolving one.
    public function hasUser(Request $request): bool {
        return $request->principal is nonnull;
    }
}
