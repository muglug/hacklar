namespace Lara;

case type RequestIdentity = string
  | shape('principal' => string, 'user' => nonnull);

final class RequestGuard {
  public function __construct(
    private (function(Request): Awaitable<?RequestIdentity>) $identify,
    private ?string $challenge = null,
  ) {}

  public static function forUser<TUser as nonnull>(
    (function(Request): Awaitable<?TUser>) $findUser,
    (function(TUser): string) $principal,
    ?string $challenge = null,
  ): RequestGuard {
    return new RequestGuard(
      async $request ==> {
        $user = await $findUser($request);
        return $user is null
          ? null
          : shape('principal' => $principal($user), 'user' => $user);
      },
      $challenge,
    );
  }

  public async function handle(
    Request $request,
    Handler $next,
  ): Awaitable<Response> {
    $identity = await ($this->identify)($request);
    $principal =
      $identity is string ? $identity : ($identity['principal'] ?? '');
    if ($principal === '') {
      $response =
        Response::json(shape('message' => 'Authentication required'), 401);
      if ($this->challenge is nonnull)
        $response->headers['WWW-Authenticate'] = $this->challenge;
      return $response;
    }
    if ($identity is string) $request->principal = $principal;
    else $request->setRequestUser($principal, $identity['user'] ?? null);
    return await $next($request);
  }
}
