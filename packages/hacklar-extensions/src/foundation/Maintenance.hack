namespace Hacklar;
final class Maintenance {
    const string MARKER = 'larahack-down.json';
    private \Illuminate\Filesystem\LocalFilesystemAdapter $disk;
    public function __construct(string $directory) {
        $this->disk =
            new \Illuminate\Filesystem\LocalFilesystemAdapter($directory);
    }
    public function response(): ?\Illuminate\Http\Response {
        $marker = $this->disk->readNow(self::MARKER);
        if ($marker is null) return null;
        $reply = \Illuminate\Http\Response::json(
            shape('message' => 'Service unavailable'),
            503,
        );
        $reply->headers['Cache-Control'] = 'no-store';
        $retry = \Hacklar\Value::integer($marker);
        if ($retry > 0) $reply->headers['Retry-After'] = (string)$retry;
        return $reply;
    }
    public function commands(\Illuminate\Console\Application $console): void {
        $console->command('down [RETRY_SECONDS]', 0, 1, async $args ==> {
            $retry = \Hacklar\Value::integer($args[0] ?? '0');
            invariant($retry >= 0, 'Expected nonnegative retry interval');
            $this->disk->writeNow(self::MARKER, (string)$retry);
        });
        $console->command('up', 0, 0, async $_ ==> {
            await $this->disk->delete(self::MARKER);
        });
    }
}
