namespace Hacklar;
type RateQuota = shape('maximum' => int, 'seconds' => int);

// Increment under a unique key before reading the counter on the same transaction.
final class RateLimitResult {
    public function __construct(
        public int $maximum,
        public int $hits,
        public int $retryAfter,
    ) {}
    public function allowed(): bool {
        return $this->hits <= $this->maximum;
    }
    public function headers(): dict<string, string> {
        $headers = dict[
            'X-RateLimit-Limit' => (string)$this->maximum,
            'X-RateLimit-Remaining' =>
                (string)\HH\Lib\Math\maxva(0, $this->maximum - $this->hits),
        ];
        if (!$this->allowed())
            $headers['Retry-After'] = (string)$this->retryAfter;
        return $headers;
    }
    public function enforce(string $message): void {
        if (!$this->allowed())
            throw new \Hacklar\HttpError(429, $message, $this->headers());
    }
}
