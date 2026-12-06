namespace Lara;

final class Response {
  public function __construct(
    public int $status,
    public string $body,
    public dict<string, string> $headers = dict[],
  ) {}

  public static function json(mixed $data, int $status = 200): Response {
    $encoded = \json_encode($data);
    invariant($encoded is string, 'Cannot encode response as JSON');
    return new Response(
      $status,
      $encoded,
      dict['Content-Type' => 'application/json'],
    );
  }

  public function send(): void {
    \http_response_code($this->status);
    foreach ($this->headers as $key => $value)
      \header($key.': '.$value);
    echo $this->body;
  }
}
