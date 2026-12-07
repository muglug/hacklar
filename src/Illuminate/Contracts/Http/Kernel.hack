namespace Illuminate\Contracts\Http;

use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};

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
