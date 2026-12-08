namespace Illuminate\Contracts\Auth;

use type Illuminate\Http\{Request, Response};

/**
 * Laravel's SupportsBasicAuth. Guards here take the request explicitly;
 * basic() returns the login response that carries the session cookie, or
 * null when the request was already authenticated.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Framework contract for application guards. */
interface SupportsBasicAuth {
    // Attempt to authenticate using HTTP Basic Auth.
    public function basic(
        Request $request,
        string $field = 'email',
        dict<string, string> $extraConditions = dict[],
    ): Awaitable<?Response>;

    // Perform a stateless HTTP Basic login attempt.
    public function onceBasic(
        Request $request,
        string $field = 'email',
        dict<string, string> $extraConditions = dict[],
    ): Awaitable<void>;
}
