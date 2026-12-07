namespace Hacklar\Foundation\Http\Events;

use type Hacklar\Http\{Request, Response};

final class RequestHandled {
    public function __construct(
        public Request $request,
        public Response $response,
    ) {}
}
