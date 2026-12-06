namespace Hacklar;
interface Driver extends \Hacklar\Executor {
    public function close(): Awaitable<void>;
}
