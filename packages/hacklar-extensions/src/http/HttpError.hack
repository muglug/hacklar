namespace Hacklar;

/* HAKANA_IGNORE[MissingFinalOrAbstract] Framework HTTP exceptions can specialize status and messages. */
class HttpError extends \RuntimeException {
    public function __construct(
        public int $status,
        string $message,
        public dict<string, string> $headers = dict[],
        ?\Exception $previous = null,
        int $code = 0,
    ) {
        invariant(
            $status >= 400 && $status <= 599,
            'Invalid HTTP error status',
        );
        parent::__construct($message, $code, $previous);
    }
}
