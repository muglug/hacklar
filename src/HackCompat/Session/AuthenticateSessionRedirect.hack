namespace HackCompat\Session;

// Holds AuthenticateSession's redirectUsing() callback: HHVM forbids static
// properties on a class with reified type parameters, which the middleware
// has for its typed guard.
abstract final class AuthenticateSessionRedirect {
    public static ?(function(\Illuminate\Http\Request): ?string) $callback =
        null;
}
