namespace HackCompat\Session;

use type Illuminate\Http\Request;

/**
 * A handler that needs the current request, as Laravel's cookie handler
 * (setRequest) and database handler (the container's request) do. The
 * session manager caches one handler for every concurrent request in the
 * long-lived HHVM process, so forRequest returns a copy bound to the
 * request instead of changing the shared handler.
 */
interface RequestAwareSessionHandler extends SessionHandlerInterface {
    public function forRequest(Request $request): this;
}
