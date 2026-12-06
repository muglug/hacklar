namespace Illuminate\Http\Client;

use namespace HH\Lib\{File, IO, Math, Regex, Str};
final class RequestException extends \RuntimeException {
  public function __construct(public \Lara\ClientResponse $response) {
    parent::__construct('Unexpected HTTP status '.(string)$response['status']);
  }

  public static function isSuccessful(int $status): bool {
    return $status >= 200 && $status < 300;
  }
}
