namespace Illuminate\Foundation\Http\Events;

use type Illuminate\Http\{Request, Response};

final class RequestHandled {
    public function __construct(
        public Request $request,
        public Response $response,
    ) {}
}
