namespace Hacklar;

use namespace HH\Lib\SecureRandom;
use type Illuminate\Routing\{Redirector, UrlGenerator};
type BrowserSessionIdentity = shape('principal' => string, 'csrf' => string);
type IssuedBrowserSession =
    shape('token' => string, 'secret' => ?string, 'csrf' => string);
type BrowserSessionCookies = shape('token' => ?string, 'secret' => ?string);
type BrowserSessionChange = shape(
    'cookies' => BrowserSessionCookies,
    'previous' => ?BrowserSessionIdentity,
    'invalidate' => bool,
);

final class BrowserAuth {
    public function __construct(private \Hacklar\Executor $db) {}

    // Call after the application verifies credentials. Each login rotates the token.
    public function login(
        \Illuminate\Http\Request $request,
        string $identity,
        bool $remember = false,
    ): Awaitable<\Illuminate\Http\Response> {
        return $this->createSession(
            $request,
            $identity,
            $remember,
            null,
            \Hacklar\RememberLogin::LIFETIME,
        );
    }

    // The remember cookie lasts $rememberSeconds, RememberLogin::LIFETIME
    // when null.
    public function loginWithIdentity(
        \Illuminate\Http\Request $request,
        string $identity,
        bool $remember,
        (function(BrowserSessionIdentity): Awaitable<void>) $bindUser,
        ?int $rememberSeconds = null,
    ): Awaitable<\Illuminate\Http\Response> {
        return $this->createSession(
            $request,
            $identity,
            $remember,
            $bindUser,
            $rememberSeconds ?? \Hacklar\RememberLogin::LIFETIME,
        );
    }

    // Ends the principal's other browser sessions and remembered logins,
    // keeping the request's own session.
    public function logoutOtherSessions(
        \Illuminate\Http\Request $request,
        string $principal,
    ): Awaitable<void> {
        return $this->mutateSession($request, async $browser ==> {
            $current = \hash('sha256', $request->cookies['__Host-lara'] ?? '')
                as string;
            await $browser->db->execute(
                \Hacklar\Sql::raw(
                    'DELETE FROM lara_remember WHERE principal = ',
                )
                    ->then(\Hacklar\Sql::value($principal))
                    ->then(\Hacklar\Sql::raw(' AND session_id <> '))
                    ->then(\Hacklar\Sql::value($current)),
            );
            await $browser->db->execute(
                \Hacklar\Sql::raw(
                    'DELETE FROM lara_sessions WHERE principal = ',
                )
                    ->then(\Hacklar\Sql::value($principal))
                    ->then(\Hacklar\Sql::raw(' AND id <> '))
                    ->then(\Hacklar\Sql::value($current)),
            );
        });
    }

    private async function mutateSession<T>(
        \Illuminate\Http\Request $request,
        (function(BrowserAuth): Awaitable<T>) $change,
    ): Awaitable<T> {
        $transaction = $this->transaction();
        // An ambient transaction already holds the connection. Its savepoint
        // queue serializes changes without waiting on another request operation.
        if ($transaction is nonnull)
            return await $transaction->savepoint(
                $tx ==> $change(new BrowserAuth($tx)),
            );

        $operations = await $request->context->once<\Hacklar\SerialQueue>(
            'auth.browser.operations',
            async () ==> new \Hacklar\SerialQueue(),
        );
        return await $operations->run(async () ==> {
            $db = $this->db;
            if ($db is \Illuminate\Database\Connection)
                return await $db->transaction(
                    $tx ==> $change(new BrowserAuth($tx)),
                    1,
                    $db->dialect() === \Hacklar\Dialect::SQLITE,
                );
            return await $change($this);
        });
    }

    private function transaction(): ?Transaction {
        $db = $this->db;
        return $db is \Hacklar\TransactionAwareExecutor
            ? $db->currentTransaction()
            : null;
    }

    public async function afterCommit(
        (function(): Awaitable<void>) $work,
    ): Awaitable<void> {
        $transaction = $this->transaction();
        if ($transaction is nonnull) $transaction->afterCommit($work);
        else await $work();
    }

    private static function stateKey(
        \Illuminate\Http\Request $request,
    ): string {
        return 'auth.browser:'.\spl_object_hash($request);
    }

    private function pendingChange(
        \Illuminate\Http\Request $request,
    ): ?BrowserSessionChange {
        return $this->transaction()
            ?->stagedValue<BrowserSessionChange>(self::stateKey($request));
    }

    private async function incoming(
        \Illuminate\Http\Request $request,
    ): Awaitable<BrowserSessionChange> {
        $token = $request->cookies['__Host-lara'] ?? null;
        return shape(
            'cookies' => shape(
                'token' => $token,
                'secret' => $request->cookies[RememberLogin::COOKIE] ?? null,
            ),
            'previous' => await $this->sessionByToken($token),
            'invalidate' => false,
        );
    }

    private async function publishChange(
        \Illuminate\Http\Request $request,
        BrowserSessionChange $change,
        ?(function(): Awaitable<void>) $bind = null,
    ): Awaitable<void> {
        $publish = async () ==> {
            $request->clearSessionUser();
            $token = $change['cookies']['token'];
            if ($token is nonnull) $request->cookies['__Host-lara'] = $token;
            else unset($request->cookies['__Host-lara']);
            $secret = $change['cookies']['secret'];
            if ($secret is nonnull)
                $request->cookies[RememberLogin::COOKIE] = $secret;
            else unset($request->cookies[RememberLogin::COOKIE]);

            $session = $request->session;
            if ($change['invalidate'] && $session is nonnull)
                await $session->invalidate();
            if ($bind is nonnull) await $bind();
        };
        $transaction = $this->transaction();
        if ($transaction is nonnull)
            $transaction->stageValue(
                self::stateKey($request),
                $change,
                $publish,
            );
        else await $publish();
    }

    private function createSession(
        \Illuminate\Http\Request $request,
        string $identity,
        bool $remember,
        ?(function(BrowserSessionIdentity): Awaitable<void>) $bindUser,
        int $rememberSeconds,
    ): Awaitable<\Illuminate\Http\Response> {
        return $this->mutateSession($request, async $browser ==> {
            $state = $browser->pendingChange($request);
            if ($state is null) $state = await $browser->incoming($request);
            await $browser->revoke($state['cookies']);
            $session = await $browser->issueSession(
                $identity,
                $remember,
                $rememberSeconds,
            );
            $response = self::loginResponse(
                $state['cookies'],
                $session,
                $rememberSeconds,
            );
            await $browser->publishChange(
                $request,
                shape(
                    'cookies' => shape(
                        'token' => $session['token'],
                        'secret' => $session['secret'],
                    ),
                    'previous' => $state['previous'],
                    'invalidate' => $state['invalidate'],
                ),
                async () ==> {
                    $store = $request->session;
                    if ($store is nonnull) await $store->regenerate(true);
                    \Hacklar\FormToken::clear($request);
                    if ($bindUser is nonnull)
                        await $bindUser(shape(
                            'principal' => $identity,
                            'csrf' => $session['csrf'],
                        ));
                },
            );
            return $response;
        });
    }

    private async function issueSession(
        string $identity,
        bool $remember,
        int $rememberSeconds,
    ): Awaitable<IssuedBrowserSession> {
        $db = $this->db;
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
                'expires' => \time() + $rememberSeconds,
            ]]);
        }
        $csrf = await self::issue($db, $identity, $token, 7200);
        return shape('token' => $token, 'secret' => $secret, 'csrf' => $csrf);
    }

    private static function loginResponse(
        BrowserSessionCookies $prior,
        IssuedBrowserSession $session,
        int $rememberSeconds,
    ): \Illuminate\Http\Response {
        $csrf = $session['csrf'];
        $token = $session['token'];
        $secret = $session['secret'];
        $response = \Illuminate\Http\Response::json(shape('csrf' => $csrf));
        $response->headers['Cache-Control'] = 'no-store';
        $response->cookie(self::strictCookie('__Host-lara', $token, 7200));
        if ($secret is nonnull)
            $response->cookie(self::strictCookie(
                \Hacklar\RememberLogin::COOKIE,
                $secret,
                $rememberSeconds,
            ));
        else if ($prior['secret'] is nonnull)
            $response->withoutCookie(\Hacklar\RememberLogin::COOKIE);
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
        \HackCompat\Handler $next,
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
        \HackCompat\Handler $next,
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
    ): Awaitable<?BrowserSessionIdentity> {
        $pending = $this->pendingChange($request);
        if ($pending is nonnull) return $pending['previous'];
        return await $this->sessionByToken(
            $request->cookies['__Host-lara'] ?? null,
        );
    }

    private async function sessionByToken(
        ?string $token,
    ): Awaitable<?BrowserSessionIdentity> {
        if (
            $token is null ||
            !\HH\Lib\Regex\matches($token, re'/^[a-f0-9]{64}$/D')
        ) return null;
        $result = await $this->db->execute(
            \Hacklar\Sql::raw(
                'SELECT principal, csrf FROM lara_sessions WHERE id = ',
            )
                ->then(\Hacklar\Sql::value(\hash('sha256', $token) as string))
                ->then(\Hacklar\Sql::raw(' AND expires > '))
                ->then(\Hacklar\Sql::value(\time())),
        );
        $row = $result['rows'][0] ?? null;
        if ($row is null) return null;
        return shape(
            'principal' => ($row['principal'] ?? null) as string,
            'csrf' => ($row['csrf'] ?? null) as string,
        );
    }

    public async function sessionIdentity(
        \Illuminate\Http\Request $request,
    ): Awaitable<?\Hacklar\BrowserSessionIdentity> {
        return self::checkSessionIdentity(
            $request,
            await $this->session($request),
        );
    }

    private static function checkSessionIdentity(
        \Illuminate\Http\Request $request,
        ?BrowserSessionIdentity $session,
    ): ?BrowserSessionIdentity {
        if ($session is null) return null;
        $csrf = $session['csrf'];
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
        return $session;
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
        BrowserSessionCookies $cookies,
    ): Awaitable<void> {
        $old = $cookies['token'];
        $remember = $cookies['secret'];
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
    }

    public function logout(
        \Illuminate\Http\Request $request,
        bool $requireSession = true,
        ?(function(): Awaitable<void>) $onPublished = null,
    ): Awaitable<\Illuminate\Http\Response> {
        return $this->mutateSession($request, async $browser ==> {
            $state = $browser->pendingChange($request);
            if ($state is null) {
                $state = await $browser->incoming($request);
                $session = $state['previous'];
            } else {
                $session =
                    await $browser->sessionByToken($state['cookies']['token']);
            }
            $cookies = $state['cookies'];
            $identity = self::checkSessionIdentity($request, $session);
            if ($identity is nonnull) await $browser->revoke($cookies);
            else if ($requireSession || $cookies['secret'] is nonnull)
                throw new \Hacklar\HttpError(401, 'Authentication required');

            $response = self::logoutResponse($cookies);
            await $browser->publishChange(
                $request,
                shape(
                    'cookies' => shape('token' => null, 'secret' => null),
                    'previous' => $state['previous'],
                    'invalidate' => true,
                ),
                $onPublished,
            );
            return $response;
        });
    }

    private static function logoutResponse(
        BrowserSessionCookies $prior,
    ): \Illuminate\Http\Response {
        $response = new \Illuminate\Http\Response('', 204, dict[
            'Set-Cookie' =>
                '__Host-lara=; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=0',
        ]);
        $response->cookie(new \HackCompat\Http\Cookie(
            \Illuminate\Foundation\Http\Middleware\PreventRequestForgery::COOKIE,
            null,
            \time() - 2628000 * 60,
            '/',
            null,
            null,
            false,
        ));
        if ($prior['secret'] is nonnull)
            $response->withoutCookie(\Hacklar\RememberLogin::COOKIE);
        return $response;
    }

    // A Strict, HttpOnly cookie that lasts the given seconds.
    private static function strictCookie(
        string $name,
        string $value,
        int $seconds,
    ): \HackCompat\Http\Cookie {
        return new \HackCompat\Http\Cookie(
            $name,
            $value,
            \time() + $seconds,
            '/',
            null,
            null,
            true,
            false,
            \HackCompat\Http\Cookie::SAMESITE_STRICT,
        );
    }
}
