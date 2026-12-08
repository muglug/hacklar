namespace Illuminate\Http\Client\Events;

// Dispatched when the HTTP client cannot connect.
final class ConnectionFailed {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public \Illuminate\Http\Client\Request $request,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public \Illuminate\Http\Client\ConnectionException $exception,
    ) {}
}
