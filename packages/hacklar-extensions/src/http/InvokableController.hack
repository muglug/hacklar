namespace Hacklar;

use type Illuminate\Http\{Request, Response};

interface InvokableController {
    public function invoke(Request $request): Awaitable<Response>;
}
