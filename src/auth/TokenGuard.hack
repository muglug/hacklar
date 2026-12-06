namespace Lara;

use namespace HH\Lib\{Regex, SecureRandom, Str};

// A guard resolves a principal for one request. The resolver can use a custom
// credential store, including a service external to this application.
final class TokenGuard {
  private RequestGuard $guard;

  public function __construct((function(string): Awaitable<?string>) $resolve) {
    $this->guard = new RequestGuard(
      async $request ==> {
        $token = self::credential($request);
        if ($token is null) return null;
        return await $resolve($token);
      },
      'Bearer',
    );
  }

  public static function forUser<TUser as nonnull>(
    (function(string): Awaitable<?TUser>) $resolve,
    (function(TUser): string) $principal,
  ): RequestGuard {
    return RequestGuard::forUser(
      async $request ==> {
        $token = self::credential($request);
        if ($token is null) return null;
        return await $resolve($token);
      },
      $principal,
      'Bearer',
    );
  }

  private static function credential(Request $request): ?string {
    $header = $request->headers['authorization'] ?? '';
    return Regex\matches($header, re'/^Bearer [a-zA-Z0-9._~+\/-]+=*$/iD')
      ? Str\slice($header, 7)
      : null;
  }

  public function handle(Request $request, Handler $next): Awaitable<Response> {
    return $this->guard->handle($request, $next);
  }
}

final class ApiTokens {
  public function __construct(private Executor $db) {}
  public async function issue(
    string $principal,
    int $ttl,
  ): Awaitable<shape('id' => string, 'token' => string)> {
    invariant(
      $principal !== '' && $ttl > 0 && $ttl <= \PHP_INT_MAX - \time(),
      'Expected a principal and a positive token lifetime',
    );
    $id = \bin2hex(SecureRandom\string(16)) as string;
    $token = \bin2hex(SecureRandom\string(32)) as string;
    await Writes::insert(
      $this->db,
      'lara_api_tokens',
      vec[dict[
        'id' => $id,
        'digest' => \hash('sha256', $token) as string,
        'principal' => $principal,
        'expires' => \time() + $ttl,
      ]],
    );
    return shape('id' => $id, 'token' => $token);
  }
  public async function resolve(string $token): Awaitable<?string> {
    $result = await $this->db->execute(
      Sql::raw('SELECT principal FROM lara_api_tokens WHERE digest = ')
        ->then(Sql::value(\hash('sha256', $token) as string))
        ->then(Sql::raw(' AND expires > '))
        ->then(Sql::value(\time())),
    );
    return ($result['rows'][0]['principal'] ?? null) as ?string;
  }
  public async function revoke(string $id): Awaitable<bool> {
    $result = await $this->db->execute(
      Sql::raw('DELETE FROM lara_api_tokens WHERE id = ')->then(
        Sql::value($id),
      ),
    );
    return $result['affected'] === 1;
  }
}
