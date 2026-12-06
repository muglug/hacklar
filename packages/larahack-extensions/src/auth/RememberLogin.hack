namespace Lara;

use namespace HH\Lib\{Regex, SecureRandom};
type RestoredLogin = shape('token' => string, 'csrf' => string, 'ttl' => int);

final class RememberLogin {
    const string COOKIE = '__Host-lara-remember';
    const int LIFETIME = 34560000;
    public function __construct(private \Illuminate\Database\Connection $db) {}

    public static function token(string $secret, string $salt): string {
        return \hash_hmac('sha256', 'session:'.$salt, $secret) as string;
    }

    public async function handle(
        \Illuminate\Http\Request $request,
        \Lara\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        $secret = $request->cookies[self::COOKIE] ?? '';
        if (
            \HH\Lib\Str\starts_with($request->path, '/api/') ||
            ($request->method !== 'GET' && $request->method !== 'HEAD') ||
            !Regex\matches($secret, re'/^[a-f0-9]{64}$/D')
        ) return await $next($request);
        $current = $request->cookies['__Host-lara'] ?? '';
        if ($current !== '') {
            $found = await $this->db->execute(
                \Lara\Sql::raw('SELECT id FROM lara_sessions WHERE id = ')
                    ->then(
                        \Lara\Sql::value(\hash('sha256', $current) as string),
                    )
                    ->then(\Lara\Sql::raw(' AND expires > '))
                    ->then(\Lara\Sql::value(\time())),
            );
            if (isset($found['rows'][0])) return await $next($request);
        }
        $restored = await $this->db->transaction(
            $tx ==> $this->restore($tx, $secret),
            1,
            $this->db->dialect() === \Lara\Dialect::SQLITE,
        );
        if ($restored is null) return await $next($request);
        $request->cookies['__Host-lara'] = $restored['token'];
        $response = await $next($request);
        \Illuminate\Cookie\CookieJar::set(
            $response,
            '__Host-lara',
            $restored['token'],
            shape(
                'max_age' => $restored['ttl'],
                'same_site' => \Lara\SameSite::STRICT,
            ),
        );
        \Illuminate\Foundation\Http\Middleware\PreventRequestForgery::cookie(
            $response,
            $restored['csrf'],
        );
        $response->headers['X-CSRF-Token'] = $restored['csrf'];
        $response->headers['Cache-Control'] = 'private, no-store';
        return $response;
    }

    private async function restore(
        \Lara\Transaction $tx,
        string $secret,
    ): Awaitable<?\Lara\RestoredLogin> {
        $now = \time();
        $id = \hash('sha256', $secret) as string;
        $where = \Lara\Sql::raw(' WHERE id = ')->then(\Lara\Sql::value($id));
        $lookup = \Lara\Sql::raw(
            'SELECT session_id, salt, principal, expires FROM lara_remember',
        )->then($where)
            ->then(\Lara\Sql::raw(' AND expires > '))
            ->then(\Lara\Sql::value($now));
        if ($tx->dialect() === \Lara\Dialect::MYSQL)
            $lookup = $lookup->then(\Lara\Sql::raw(' FOR UPDATE'));
        $row = (await $tx->execute($lookup))['rows'][0] ?? null;
        if ($row is null) return null;
        $sessionId = ($row['session_id'] ?? null) as string;
        $match =
            \Lara\Sql::raw(' WHERE id = ')->then(\Lara\Sql::value($sessionId));
        $existing = (
            await $tx->execute(
                \Lara\Sql::raw('SELECT csrf,expires FROM lara_sessions')->then(
                    $match,
                ),
            )
        )['rows'][0] ??
            null;
        if (
            $existing is nonnull &&
            \Lara\Value::integer($existing['expires'] ?? null) > $now
        ) {
            return shape(
                'token' =>
                    self::token($secret, ($row['salt'] ?? null) as string),
                'csrf' => ($existing['csrf'] ?? null) as string,
                'ttl' =>
                    \Lara\Value::integer($existing['expires'] ?? null) - $now,
            );
        }
        await $tx->execute(
            \Lara\Sql::raw('DELETE FROM lara_sessions')->then($match),
        );
        $salt = SecureRandom\string(32, '0123456789abcdef');
        $token = self::token($secret, $salt);
        $ttl = \HH\Lib\Math\minva(
            7200,
            \Lara\Value::integer($row['expires'] ?? null) - $now,
        );
        $csrf = await \Lara\BrowserAuth::issue(
            $tx,
            ($row['principal'] ?? null) as string,
            $token,
            $ttl,
        );
        await $tx->execute(
            \Lara\Sql::raw('UPDATE lara_remember SET session_id = ')
                ->then(\Lara\Sql::value(\hash('sha256', $token) as string))
                ->then(\Lara\Sql::raw(', salt = '))
                ->then(\Lara\Sql::value($salt))
                ->then($where),
        );
        return shape('token' => $token, 'csrf' => $csrf, 'ttl' => $ttl);
    }
}
