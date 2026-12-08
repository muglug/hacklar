namespace Hacklar;

// Transport options the HTTP client's PendingRequest passes down, as
// Guzzle's request options reach its curl handler: 'verify' checks TLS
// certificates, 'connect_timeout_ms' bounds connecting, and 'auth' is a
// user, password and scheme ('digest' or 'ntlm') for the transport to
// negotiate.
type HttpTransportOptions = shape(
    ?'verify' => bool,
    ?'connect_timeout_ms' => int,
    ?'auth' => (string, string, string),
);

// A transport that takes HttpTransportOptions. Transports without them
// (fakes, stubs) ignore the options, as Laravel's fakes do.
interface ConfigurableHttpClient extends HttpClient {
    public function withTransportOptions(
        HttpTransportOptions $options,
    ): HttpClient;
}
