namespace Lara;

final class RequireVerifiedEmail {
  public function __construct(
    private (function(string): Awaitable<bool>) $verified,
    private string $notice,
  ) {}

  public async function handle(
    Request $request,
    Handler $next,
  ): Awaitable<Response> {
    $principal = $request->principal;
    if ($principal is null) throw new HttpError(401, 'Authentication required');
    if (await ($this->verified)($principal)) return await $next($request);
    if (
      ($request->method === 'GET' || $request->method === 'HEAD') &&
      $request->prefers(vec['application/json', 'text/html']) === 'text/html'
    ) return BrowserAuth::redirect($request, $this->notice, true);
    throw new HttpError(403, 'Verify your email address');
  }
}
