namespace Illuminate\Http\Exceptions;

final class MalformedUrlException extends \Hacklar\HttpError {
    public function __construct() {
        parent::__construct(400, 'Malformed URL.');
    }
}
