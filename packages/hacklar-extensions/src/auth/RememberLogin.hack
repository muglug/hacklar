namespace Hacklar;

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
        \HackCompat\Handler $next,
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
                \Hacklar\Sql::raw('SELECT id FROM lara_sessions WHERE id = ')
                    ->then(
                        \Hacklar\Sql::value(
                            \hash('sha256', $current) as string,
                        ),
                    )
                    ->then(\Hacklar\Sql::raw(' AND expires > '))
                    ->then(\Hacklar\Sql::value(\time())),
            );
            if (isset($found['rows'][0])) return await $next($request);
        }
        $restored = await $this->db->transaction(
            $tx ==> $this->restore($tx, $secret),
            1,
            $this->db->dialect() === \Hacklar\Dialect::SQLITE,
        );
        if ($restored is null) return await $next($request);
        $request->cookies['__Host-lara'] = $restored['token'];
        $request->markSessionRecalled();
        $response = await $next($request);
        if (($request->cookies['__Host-lara'] ?? null) !== $restored['token'])
            return $response;
        $response->cookie(new \HackCompat\Http\Cookie(
            '__Host-lara',
            $restored['token'],
            \time() + $restored['ttl'],
            '/',
            null,
            null,
            true,
            false,
            \HackCompat\Http\Cookie::SAMESITE_STRICT,
        ));
        \Illuminate\Foundation\Http\Middleware\PreventRequestForgery::cookie(
            $response,
            $restored['csrf'],
        );
        $response->headers['X-CSRF-Token'] = $restored['csrf'];
        $response->headers['Cache-Control'] = 'private, no-store';
        return $response;
    }

    private async function restore(
        \Hacklar\Transaction $tx,
        string $secret,
    ): Awaitable<?\Hacklar\RestoredLogin> {
        $now = \time();
        $id = \hash('sha256', $secret) as string;
        $where =
            \Hacklar\Sql::raw(' WHERE id = ')->then(\Hacklar\Sql::value($id));
        $lookup = \Hacklar\Sql::raw(
            'SELECT session_id, salt, principal, expires FROM lara_remember',
        )->then($where)
            ->then(\Hacklar\Sql::raw(' AND expires > '))
            ->then(\Hacklar\Sql::value($now));
        if ($tx->dialect() === \Hacklar\Dialect::MYSQL)
            $lookup = $lookup->then(\Hacklar\Sql::raw(' FOR UPDATE'));
        $row = (await $tx->execute($lookup))['rows'][0] ?? null;
        if ($row is null) return null;
        $sessionId = ($row['session_id'] ?? null) as string;
        $match = \Hacklar\Sql::raw(' WHERE id = ')->then(
            \Hacklar\Sql::value($sessionId),
        );
        $existing = (
            await $tx->execute(
                \Hacklar\Sql::raw('SELECT csrf,expires FROM lara_sessions')
                    ->then($match),
            )
        )['rows'][0] ??
            null;
        if (
            $existing is nonnull &&
            \Hacklar\Value::integer($existing['expires'] ?? null) > $now
        ) {
            return shape(
                'token' =>
                    self::token($secret, ($row['salt'] ?? null) as string),
                'csrf' => ($existing['csrf'] ?? null) as string,
                'ttl' => \Hacklar\Value::integer($existing['expires'] ?? null) -
                    $now,
            );
        }
        await $tx->execute(
            \Hacklar\Sql::raw('DELETE FROM lara_sessions')->then($match),
        );
        $salt = SecureRandom\string(32, '0123456789abcdef');
        $token = self::token($secret, $salt);
        $ttl = \HH\Lib\Math\minva(
            7200,
            \Hacklar\Value::integer($row['expires'] ?? null) - $now,
        );
        $csrf = await \Hacklar\BrowserAuth::issue(
            $tx,
            ($row['principal'] ?? null) as string,
            $token,
            $ttl,
        );
        await $tx->execute(
            \Hacklar\Sql::raw('UPDATE lara_remember SET session_id = ')
                ->then(\Hacklar\Sql::value(\hash('sha256', $token) as string))
                ->then(\Hacklar\Sql::raw(', salt = '))
                ->then(\Hacklar\Sql::value($salt))
                ->then($where),
        );
        return shape('token' => $token, 'csrf' => $csrf, 'ttl' => $ttl);
    }
}
