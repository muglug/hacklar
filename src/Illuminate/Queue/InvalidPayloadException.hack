namespace Illuminate\Queue;

/**
 * Laravel's invalid queue payload exception. Laravel falls back to
 * json_last_error() without a message; HHVM's typechecker has no such
 * function, so the message is empty. The exception that caused the
 * failure may also be chained.
 */
final class InvalidPayloadException extends \InvalidArgumentException {
    // The value that failed to decode.
    public mixed $value;

    public function __construct(
        ?string $message = null,
        mixed $value = null,
        ?\Exception $previous = null,
    ) {
        parent::__construct($message ?? '', 0, $previous);
        $this->value = $value;
    }
}
