namespace Illuminate\Http\Exceptions;

final class ThrottleRequestsException extends \RuntimeException {
    public function __construct(
        string $message = '',
        ?\Exception $previous = null,
        private dict<string, string> $headers = dict[],
        int $code = 0,
    ) {
        parent::__construct($message, $code, $previous);
    }

    public function getStatusCode(): int {
        return 429;
    }

    public function getHeaders(): dict<string, string> {
        return $this->headers;
    }
}
