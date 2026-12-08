namespace Illuminate\Http\Client\Events;

// Dispatched after the HTTP client receives a response.
final class ResponseReceived {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public \Illuminate\Http\Client\Request $request,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public \Illuminate\Http\Client\Response $response,
    ) {}
}
