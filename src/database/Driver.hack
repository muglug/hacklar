namespace Lara;

interface Driver extends Executor {
  public function close(): Awaitable<void>;
}
