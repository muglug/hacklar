namespace Illuminate\Routing\Exceptions;

/**
 * Laravel's StreamedResponseException: wraps an error thrown while a
 * response was streaming, when headers were already sent. render()
 * returns the empty response the exception handler sends instead.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class StreamedResponseException extends \RuntimeException {
    public function __construct(public \Throwable $originalException) {
        parent::__construct($originalException->getMessage());
    }

    // Render the exception.
    public function render(): \Illuminate\Http\Response {
        return new \Illuminate\Http\Response('');
    }

    // The actual exception thrown during the stream.
    public function getInnerException(): \Throwable {
        return $this->originalException;
    }
}
