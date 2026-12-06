namespace Lara;

use namespace HH\Lib\Str;

final class Request {
  public function __construct(
    public string $method,
    public string $path,
    public string $body = '',
  ) {}

  public static function capture(): Request {
    $server = \HH\global_get('_SERVER') as dict<_, _>;
    $method = ($server['REQUEST_METHOD'] ?? null) as string;
    $uri = ($server['REQUEST_URI'] ?? null) as string;
    $parts = Str\split($uri, '?', 2);
    $body = \file_get_contents('php://input');
    return new Request($method, $parts[0], $body as string);
  }

  public function jsonObject(): dict<arraykey, mixed> {
    $data = \json_decode($this->body, true);
    if (!($data is dict<_, _>))
      throw new HttpError(400, 'Expected a JSON object');
    return $data;
  }
}
