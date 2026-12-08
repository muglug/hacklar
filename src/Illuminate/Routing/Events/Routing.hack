namespace Illuminate\Routing\Events;

// Dispatched when the router starts matching a request.
final class Routing {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public function __construct(public \Illuminate\Http\Request $request) {}
}
