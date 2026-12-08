namespace Illuminate\Queue;

/**
 * Laravel's invalid queue payload exception. Payloads here are JSON or
 * opaque strings decoded by each job's JobPayload, so the message is
 * required where Laravel falls back to json_last_error(), and the
 * exception that caused the failure may be chained.
 */
final class InvalidPayloadException extends \InvalidArgumentException {
    // The value that failed to decode.
    public mixed $value;

    public function __construct(
        string $message = '',
        mixed $value = null,
        ?\Exception $previous = null,
    ) {
        parent::__construct($message, 0, $previous);
        $this->value = $value;
    }
}
