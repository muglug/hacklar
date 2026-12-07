namespace Hacklar;

use namespace HH\Lib\SecureRandom;
use type Illuminate\Routing\{Redirector, UrlGenerator};
type BrowserSessionIdentity = shape('principal' => string, 'csrf' => string);

final class BrowserAuth {
    public function __construct(private \Hacklar\Executor $db) {}

    // Call after the application verifies credentials. Each login rotates the token.
    public async function login(
        \Illuminate\Http\Request $request,
        string $identity,
        bool $remember = false,
    ): Awaitable<\Illuminate\Http\Response> {
        $db = $this->db;
        if ($db is \Illuminate\Database\Connection)
            return await $db->transaction(
                $tx ==> (new \Hacklar\BrowserAuth($tx))->login(
                    $request,
                    $identity,
                    $remember,
                ),
                1,
                $db->dialect() === \Hacklar\Dialect::SQLITE,
            );
        await $this->revoke($request);
        $token = SecureRandom\string(64, '0123456789abcdef');
        $secret =
            $remember ? SecureRandom\string(64, '0123456789abcdef') : null;
        if ($secret is nonnull) {
            $salt = SecureRandom\string(32, '0123456789abcdef');
            $token = \Hacklar\RememberLogin::token($secret, $salt);
            await \Hacklar\Writes::insert($db, 'lara_remember', vec[dict[
                'id' => \hash('sha256', $secret) as string,
                'session_id' => \hash('sha256', $token) as string,
                'salt' => $salt,
                'identity_hash' => \hash('sha256', $identity) as string,
                'principal' => $identity,
                'expires' => \time() + \Hacklar\RememberLogin::LIFETIME,
            ]]);
        }
        $csrf = await self::issue($db, $identity, $token, 7200);
        $request->session?->regenerate(true);
        \Hacklar\FormToken::clear($request);
        $response = \Illuminate\Http\Response::json(shape('csrf' => $csrf));
        $response->headers['Cache-Control'] = 'no-store';
        \Illuminate\Cookie\CookieJar::set(
            $response,
            '__Host-lara',
            $token,
            shape('max_age' => 7200, 'same_site' => \Hacklar\SameSite::STRICT),
        );
        if ($secret is nonnull)
            \Illuminate\Cookie\CookieJar::set(
                $response,
                \Hacklar\RememberLogin::COOKIE,
                $secret,
                shape(
                    'max_age' => \Hacklar\RememberLogin::LIFETIME,
                    'same_site' => \Hacklar\SameSite::STRICT,
                ),
            );
        else if (isset($request->cookies[\Hacklar\RememberLogin::COOKIE]))
            \Illuminate\Cookie\CookieJar::forget(
                $response,
                \Hacklar\RememberLogin::COOKIE,
            );
        \Illuminate\Foundation\Http\Middleware\PreventRequestForgery::cookie(
            $response,
            $csrf,
        );
        return $response;
    }

    public static async function issue(
        \Hacklar\Executor $db,
        string $identity,
        string $token,
        int $ttl,
    ): Awaitable<string> {
        $csrf = SecureRandom\string(64, '0123456789abcdef');
        await \Hacklar\Writes::insert(
            $db,
            'lara_sessions',
            vec[dict[
                'id' => \hash('sha256', $token) as string,
                'principal' => $identity,
                'identity_hash' => \hash('sha256', $identity) as string,
                'csrf' => $csrf,
                'expires' => \time() + $ttl,
            ]],
        );
        return $csrf;
    }

    public function intended(
        \Illuminate\Http\Request $request,
        string $fallback,
    ): string {
        return (new Redirector($request))->pullIntendedUrl($fallback);
    }
    public async function authenticate(
        \Illuminate\Http\Request $request,
        \Hacklar\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        try {
            $request->principal = await $this->user($request);
        } catch (\Hacklar\HttpError $error) {
            if ($error->status !== 401) throw $error;
            return self::unauthenticated($request, '/login');
        }
        return await $next($request);
    }

    public static function unauthenticated(
        \Illuminate\Http\Request $request,
        ?string $login,
    ): \Illuminate\Http\Response {
        if (
            $login is nonnull &&
            $request->method === 'GET' &&
            $request->prefers(vec['application/json', 'text/html']) ===
                'text/html'
        ) return self::redirect($request, $login, true);
        throw new \Hacklar\HttpError(401, 'Authentication required');
    }

    public async function guest(
        \Illuminate\Http\Request $request,
        \Hacklar\Handler $next,
        string $redirect,
        ?bool $authenticated = null,
    ): Awaitable<\Illuminate\Http\Response> {
        if ($authenticated is null)
            $authenticated = (await $this->session($request)) is nonnull;
        if (!$authenticated) return await $next($request);
        return self::redirect($request, $redirect, false);
    }

    public static function redirect(
        \Illuminate\Http\Request $request,
        string $destination,
        bool $rememberTarget,
    ): \Illuminate\Http\Response {
        invariant(
            UrlGenerator::localTarget($request, $destination) === $destination,
            'Authentication redirect must be local',
        );
        $redirector = new Redirector($request);
        $headers = dict['Cache-Control' => 'no-store'];
        if ($rememberTarget) {
            $target = $request->path.
                ($request->rawQuery === '' ? '' : '?'.$request->rawQuery);
            if (UrlGenerator::localTarget($request, $target) === $target) {
                if (
                    $request->method === 'GET' &&
                    $request->route() is nonnull &&
                    !$request->expectsJson() &&
                    UrlGenerator::localTarget($request, $request->fullUrl()) ===
                        $target
                )
                    return $redirector->guest($destination, 303, $headers);

                $redirector->setIntendedUrl($target);
            }
        }
        return $redirector->to($destination, 303, $headers);
    }

    private async function session(
        \Illuminate\Http\Request $request,
    ): Awaitable<?\Hacklar\RawRow> {
        $token = $request->cookies['__Host-lara'] ?? '';
        if (!\HH\Lib\Regex\matches($token, re'/^[a-f0-9]{64}$/D')) return null;
        $result = await $this->db->execute(
            \Hacklar\Sql::raw(
                'SELECT principal, csrf FROM lara_sessions WHERE id = ',
            )
                ->then(\Hacklar\Sql::value(\hash('sha256', $token) as string))
                ->then(\Hacklar\Sql::raw(' AND expires > '))
                ->then(\Hacklar\Sql::value(\time())),
        );
        return $result['rows'][0] ?? null;
    }

    public async function sessionIdentity(
        \Illuminate\Http\Request $request,
    ): Awaitable<?\Hacklar\BrowserSessionIdentity> {
        $session = await $this->session($request);
        if ($session is null) return null;
        $csrf = ($session['csrf'] ?? null) as string;
        $identity = ($session['principal'] ?? null) as string;
        if (
            !\Illuminate\Foundation\Http\Middleware\PreventRequestForgery::safe(
                $request,
            ) &&
            !\Illuminate\Foundation\Http\Middleware\PreventRequestForgery::matches(
                $request,
                $csrf,
            )
        )
            throw new \Hacklar\HttpError(403, 'Invalid CSRF token');
        return shape('principal' => $identity, 'csrf' => $csrf);
    }

    public async function user(
        \Illuminate\Http\Request $request,
    ): Awaitable<string> {
        $identity = await $this->sessionIdentity($request);
        if ($identity is null)
            throw new \Hacklar\HttpError(401, 'Authentication required');
        $request->csrfToken = $identity['csrf'];
        return $identity['principal'];
    }

    private async function revoke(
        \Illuminate\Http\Request $request,
    ): Awaitable<void> {
        $old = $request->cookies['__Host-lara'] ?? null;
        $remember = $request->cookies[\Hacklar\RememberLogin::COOKIE] ?? null;
        if ($remember is nonnull || $old is nonnull) {
            $where = \Hacklar\Sql::raw(' WHERE id = ')
                ->then(\Hacklar\Sql::value(
                    \hash('sha256', $remember ?? '') as string,
                ))
                ->then(\Hacklar\Sql::raw(' OR session_id = '))
                ->then(
                    \Hacklar\Sql::value(\hash('sha256', $old ?? '') as string),
                );
            await $this->db->execute(
                \Hacklar\Sql::raw(
                    'DELETE FROM lara_sessions WHERE id IN (SELECT session_id FROM lara_remember',
                )->then($where)
                    ->then(\Hacklar\Sql::raw(')')),
            );
            await $this->db
                ->execute(
                    \Hacklar\Sql::raw('DELETE FROM lara_remember')->then(
                        $where,
                    ),
                );
        }
        if ($old is nonnull)
            await $this->db->execute(
                \Hacklar\Sql::raw(
                    'DELETE FROM lara_sessions WHERE id = ',
                )->then(\Hacklar\Sql::value(\hash('sha256', $old) as string)),
            );
        $request->clearSessionUser();
    }

    public async function logout(
        \Illuminate\Http\Request $request,
    ): Awaitable<\Illuminate\Http\Response> {
        $db = $this->db;
        if ($db is \Illuminate\Database\Connection)
            return await $db->transaction(
                $tx ==> (new \Hacklar\BrowserAuth($tx))->logout($request),
                1,
                $db->dialect() === \Hacklar\Dialect::SQLITE,
            );
        await $this->user($request);
        await $this->revoke($request);
        $request->session?->invalidate();
        $response = new \Illuminate\Http\Response(204, '', dict[
            'Set-Cookie' =>
                '__Host-lara=; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=0',
        ]);
        \Illuminate\Cookie\CookieJar::forget(
            $response,
            \Illuminate\Foundation\Http\Middleware\PreventRequestForgery::COOKIE,
            shape('http_only' => false),
        );
        if (isset($request->cookies[\Hacklar\RememberLogin::COOKIE]))
            \Illuminate\Cookie\CookieJar::forget(
                $response,
                \Hacklar\RememberLogin::COOKIE,
            );
        return $response;
    }
}
