namespace Illuminate\Broadcasting;

use type Illuminate\Http\{Request, Response};

/**
 * Laravel's broadcast controller. It authorizes through the given manager
 * (Laravel's Broadcast facade) and turns the broadcaster's answer into a
 * response: a string body as is, anything else as JSON. It extends the
 * base Controller, as Laravel's does, for its middleware.
 */
final class BroadcastController extends \Illuminate\Routing\Controller {
    public function __construct(private BroadcastManager $broadcast) {}

    // Authenticate the request for channel access.
    public async function authenticate(Request $request): Awaitable<Response> {
        if ($request->hasSession()) $request->session()->reflash();
        return self::respond(await $this->broadcast->auth($request));
    }

    // Authenticate the current user.
    public async function authenticateUser(
        Request $request,
    ): Awaitable<Response> {
        if ($request->hasSession()) $request->session()->reflash();
        $user = await $this->broadcast->resolveAuthenticatedUser($request);
        if ($user is null) throw new \Hacklar\HttpError(403, 'Forbidden');
        return self::respond($user);
    }

    private static function respond(mixed $result): Response {
        $response = $result is Response
            ? $result
            : (
                $result is string
                    ? new Response($result)
                    : Response::json($result)
            );
        $response->headers['Cache-Control'] = 'no-store';
        return $response;
    }
}
