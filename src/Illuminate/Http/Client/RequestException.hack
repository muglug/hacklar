namespace Illuminate\Http\Client;

final class RequestException extends HttpClientException {
  public function __construct(public Response $response) {
    parent::__construct(
      'HTTP request returned status code '.(string)$response->status(),
      $response->status(),
    );
  }
}
