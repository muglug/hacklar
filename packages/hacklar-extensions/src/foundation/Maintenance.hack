namespace Hacklar;
final class Maintenance {
    const string MARKER = 'larahack-down.json';
    private \Hacklar\Filesystem\LocalFilesystemAdapter $disk;
    public function __construct(string $directory) {
        $this->disk =
            new \Hacklar\Filesystem\LocalFilesystemAdapter($directory);
    }
    public function response(): ?\Hacklar\Http\Response {
        $marker = $this->disk->get(self::MARKER);
        if ($marker is null) return null;
        $reply = \Hacklar\Http\Response::json(
            shape('message' => 'Service unavailable'),
            503,
        );
        $reply->headers['Cache-Control'] = 'no-store';
        $retry = \Hacklar\Value::integer($marker);
        if ($retry > 0) $reply->headers['Retry-After'] = (string)$retry;
        return $reply;
    }
    public function commands(\Hacklar\Console\Application $console): void {
        $console->command('down [RETRY_SECONDS]', 0, 1, async $args ==> {
            $retry = \Hacklar\Value::integer($args[0] ?? '0');
            invariant($retry >= 0, 'Expected nonnegative retry interval');
            $this->disk->put(self::MARKER, (string)$retry);
        });
        $console->command('up', 0, 0, $_ ==> $this->disk->delete(self::MARKER));
    }
}
