namespace Hacklar;

final class TickContext {
    public \Illuminate\Log\Context\Repository $work;

    public function __construct(
        public ?\Hacklar\TickHost $host,
        public \Illuminate\Container\Container $services,
        public bool $shuttingDown,
    ) {
        $this->work = new \Illuminate\Log\Context\Repository();
    }
}
