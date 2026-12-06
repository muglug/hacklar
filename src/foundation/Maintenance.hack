namespace Lara;

final class Maintenance {
  const string MARKER = 'larahack-down.json';
  private LocalDisk $disk;
  public function __construct(string $directory) {
    $this->disk = new LocalDisk($directory);
  }
  public function response(): ?Response {
    $marker = $this->disk->get(self::MARKER);
    if ($marker is null) return null;
    $reply = Response::json(shape('message' => 'Service unavailable'), 503);
    $reply->headers['Cache-Control'] = 'no-store';
    $retry = Value::integer($marker);
    if ($retry > 0) $reply->headers['Retry-After'] = (string)$retry;
    return $reply;
  }
  public function commands(Console $console): void {
    $console->command('down [RETRY_SECONDS]', 0, 1, async $args ==> {
      $retry = Value::integer($args[0] ?? '0');
      invariant($retry >= 0, 'Expected nonnegative retry interval');
      $this->disk->put(self::MARKER, (string)$retry);
    });
    $console->command('up', 0, 0, $_ ==> $this->disk->delete(self::MARKER));
  }
}
