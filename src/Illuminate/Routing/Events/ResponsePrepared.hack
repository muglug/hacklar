namespace Illuminate\Routing\Events;

// Dispatched after the router prepared a route's response.
final class ResponsePrepared {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public \Illuminate\Http\Request $request,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public \Illuminate\Http\Response $response,
    ) {}
}
