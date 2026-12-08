namespace Illuminate\Routing\Exceptions;

/**
 * Laravel's StreamedResponseException: wraps an error thrown while a
 * response was streaming, when headers were already sent. render()
 * returns the empty response the exception handler sends instead.
 */
final class StreamedResponseException extends \RuntimeException {
    public function __construct(public \Throwable $originalException) {
        parent::__construct($originalException->getMessage());
    }

    // Render the exception.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function render(): \Illuminate\Http\Response {
        return new \Illuminate\Http\Response('');
    }

    // The actual exception thrown during the stream.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getInnerException(): \Throwable {
        return $this->originalException;
    }
}
