namespace Hacklar;

use type Hacklar\Http\{Request, Response};

interface InvokableController {
    public function invoke(Request $request): Awaitable<Response>;
}
