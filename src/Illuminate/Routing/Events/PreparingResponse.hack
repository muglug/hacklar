namespace Illuminate\Routing\Events;

// Dispatched before the router prepares a route's response.
final class PreparingResponse {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public \Illuminate\Http\Request $request,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public \Illuminate\Http\Response $response,
    ) {}
}
