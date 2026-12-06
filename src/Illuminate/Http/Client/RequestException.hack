namespace Illuminate\Http\Client;

use namespace HH\Lib\Str;

case type ExceptionTruncation = int | bool;

final class RequestException extends HttpClientException {
    public static ExceptionTruncation $truncateAt = 120;
    public bool $hasBeenSummarized = false;

    public function __construct(
        public Response $response,
        public ?ExceptionTruncation $truncateExceptionsAt = null,
    ) {
        parent::__construct('', $response->status());
        $this->message = $this->prepareMessage($response);
    }

    public static function truncate(): void {
        self::$truncateAt = 120;
    }

    public static function truncateAt(int $length): void {
        self::$truncateAt = $length;
    }

    public static function dontTruncate(): void {
        self::$truncateAt = false;
    }

    public function report(): bool {
        if (!$this->hasBeenSummarized) {
            $this->message = $this->prepareMessage($this->response);
            $this->hasBeenSummarized = true;
        }
        return false;
    }

    protected function prepareMessage(Response $response): string {
        $message =
            'HTTP request returned status code '.(string)$response->status();
        $limit = $this->truncateExceptionsAt ?? self::$truncateAt;
        $summary = $limit is int
            ? self::bodySummary($response->body(), $limit)
            : self::formatResponse($response);
        return $summary is null ? $message : $message.":\n".$summary."\n";
    }

    private static function bodySummary(string $body, int $limit): ?string {
        if ($body === '') return null;
        invariant(
            $limit >= 0,
            'Exception truncation length must be non-negative',
        );
        $summary = Str\length($body) > $limit
            ? Str\slice($body, 0, $limit).' (truncated...)'
            : $body;
        $error = null;
        $printable = \preg_match_with_error(
            '/^[\pL\pM\pN\pP\pS\pZ\n\r\t]*$/uD',
            $summary,
            inout $error,
        );
        return $error is null && $printable === 1 ? $summary : null;
    }

    private static function formatResponse(Response $response): string {
        $lines = vec[
            'HTTP/'.
            $response->getProtocolVersion().
            ' '.
            (string)$response->status().
            ' '.
            $response->reason(),
        ];
        foreach ($response->headers() as $name => $values) {
            if (Str\lowercase($name) === 'set-cookie') {
                foreach ($values as $value)
                    $lines[] = $name.': '.$value;
            } else {
                $lines[] = $name.': '.Str\join($values, ', ');
            }
        }
        return Str\join($lines, "\r\n")."\r\n\r\n".$response->body();
    }
}
