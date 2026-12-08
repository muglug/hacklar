namespace Illuminate\Http\Client\Events;

// Dispatched before the HTTP client sends a request.
final class RequestSending {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public \Illuminate\Http\Client\Request $request,
    ) {}
}
