namespace Illuminate\Http\Client;

use namespace HH\Lib\{File, IO, Math, Regex, Str};
final class ConnectionException extends HttpClientException {
    public function timedOut(): bool {
        return $this->getCode() === \CURLE_OPERATION_TIMEDOUT;
    }
}
