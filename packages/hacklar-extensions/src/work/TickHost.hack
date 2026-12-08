namespace Hacklar;

final class TickHost {
    private function __construct(
        public ?string $commandName,
        public ?string $connection,
        public vec<string> $queues,
    ) {}

    public static function command(string $name): this {
        return new \Hacklar\TickHost($name, null, vec[]);
    }

    public static function worker(
        string $connection,
        vec<string> $queues,
    ): this {
        return new \Hacklar\TickHost(null, $connection, $queues);
    }
}
