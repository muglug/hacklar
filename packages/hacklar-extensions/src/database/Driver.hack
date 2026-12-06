namespace Lara;
interface Driver extends \Lara\Executor {
    public function close(): Awaitable<void>;
}
