namespace Illuminate\Http\Exceptions;

// Laravel's extends Symfony's HttpException with status 413; here the
// framework's HttpError carries the status and headers.
final class PostTooLargeException extends \Hacklar\HttpError {
    public function __construct(
        string $message = '',
        ?\Exception $previous = null,
        dict<string, string> $headers = dict[],
        int $code = 0,
    ) {
        parent::__construct(413, $message, $headers, $previous, $code);
    }

    public function getStatusCode(): int {
        return $this->status;
    }
}
