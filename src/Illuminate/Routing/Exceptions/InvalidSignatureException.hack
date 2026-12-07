namespace Illuminate\Routing\Exceptions;

final class InvalidSignatureException extends \Hacklar\HttpError {
    public function __construct(string $message = 'Invalid signature') {
        parent::__construct(403, $message);
    }
}
