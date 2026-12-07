namespace Illuminate\Routing\Middleware;

use namespace HH\Lib\Vec;
use type HackCompat\{Handler, Middleware};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\UrlGenerator;

final class ValidateSignature {
    private keyset<string> $ignored = keyset[];

    public function __construct(private UrlGenerator $urls) {}

    public function absolute(keyset<string> $ignore = keyset[]): Middleware {
        return (Request $request, Handler $next) ==>
            $this->handle($request, $next, true, $ignore);
    }

    public function relative(keyset<string> $ignore = keyset[]): Middleware {
        return (Request $request, Handler $next) ==>
            $this->handle($request, $next, false, $ignore);
    }

    public function except(keyset<string> $parameters): void {
        $this->ignored = keyset(Vec\concat($this->ignored, $parameters));
    }

    public function handle(
        Request $request,
        Handler $next,
        bool $absolute = true,
        keyset<string> $ignore = keyset[],
    ): Awaitable<Response> {
        $this->urls->verify(
            $request,
            keyset(Vec\concat($this->ignored, $ignore)),
            $absolute,
        );
        return $next($request);
    }
}
