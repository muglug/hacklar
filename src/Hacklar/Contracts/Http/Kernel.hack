namespace Hacklar\Contracts\Http;

use type Hacklar\Foundation\Application;
use type Hacklar\Http\{Request, Response};

/* HAKANA_IGNORE[InterfaceSingleImplementor] Preserve the Laravel HTTP kernel contract. */
interface Kernel {
    public function bootstrap(): void;

    public function handle(Request $request): Awaitable<Response>;

    public function terminate(
        Request $request,
        Response $response,
    ): Awaitable<void>;

    public function getApplication(): Application;
}
