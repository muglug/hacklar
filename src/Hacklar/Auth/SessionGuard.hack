namespace Hacklar\Auth;

use type Hacklar\{
    BrowserAuth,
    BrowserSessionIdentity,
    Handler,
    HttpError,
    Identifiers,
};
use type Hacklar\Contracts\Auth\{StatefulGuard, UserProvider};
use type Hacklar\Http\{Request, Response};

type SessionGuardIdentity =
    shape('principal' => string, 'user' => nonnull, 'csrf' => ?string);

final class SessionGuard<<<__Enforceable>> reify TUser as nonnull>
    implements StatefulGuard<TUser> {
    private string $memo;
    private ?UserProvider<TUser> $provider = null;
    private ?(function(TUser): string) $principal = null;

    public function __construct(
        private BrowserAuth $auth,
        private (function(string): Awaitable<?TUser>) $findUser,
        private ?string $login = '/login',
    ) {
        $this->memo = 'auth.session.'.Identifiers::uuid4();
    }

    public static function withProvider<
        <<__Enforceable>> reify TModel as nonnull,
    >(
        BrowserAuth $auth,
        UserProvider<TModel> $provider,
        (function(TModel): string) $principal,
        ?string $login = '/login',
    ): SessionGuard<TModel> {
        $guard = new SessionGuard<TModel>(
            $auth,
            $id ==> $provider->retrieveById($id),
            $login,
        );
        $guard->provider = $provider;
        $guard->principal = $principal;
        return $guard;
    }

    private function key(int $version): string {
        return $this->memo.':'.(string)$version;
    }

    private async function identity(
        Request $request,
    ): Awaitable<?SessionGuardIdentity> {
        $version = $request->sessionAuthVersion();
        $result = await $request->context->once<?SessionGuardIdentity>(
            $this->key($version),
            async () ==> {
                $identity = await $this->auth->sessionIdentity($request);
                if ($identity is null) return null;
                $user = await ($this->findUser)($identity['principal']);
                if (
                    $user is null || $request->sessionAuthVersion() !== $version
                )
                    return null;
                return shape(
                    'principal' => $identity['principal'],
                    'user' => $user,
                    'csrf' => $identity['csrf'],
                );
            },
        );
        if ($result is null || $request->sessionAuthVersion() !== $version)
            return null;
        $csrf = $result['csrf'];
        if ($csrf is null) {
            $request->setRequestUser($result['principal'], $result['user']);
        } else {
            $request->setSessionUser(
                shape('principal' => $result['principal'], 'csrf' => $csrf),
                $result['user'],
            );
        }
        return $result;
    }

    public async function user(Request $request): Awaitable<?TUser> {
        $user = (await $this->identity($request))['user'] ?? null;
        return $user is TUser ? $user : null;
    }

    public async function id(Request $request): Awaitable<?string> {
        return (await $this->identity($request))['principal'] ?? null;
    }

    public async function check(Request $request): Awaitable<bool> {
        return (await $this->user($request)) is nonnull;
    }

    public async function isGuest(Request $request): Awaitable<bool> {
        return !await $this->check($request);
    }

    public async function authenticate(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        if (await $this->isGuest($request))
            return BrowserAuth::unauthenticated($request, $this->login);
        return await $next($request);
    }

    public async function requireUser(Request $request): Awaitable<TUser> {
        $user = await $this->user($request);
        if ($user is null) throw new HttpError(401, 'Authentication required');
        return $user;
    }

    public async function guest(
        Request $request,
        Handler $next,
        string $destination,
    ): Awaitable<Response> {
        return await $this->auth->guest(
            $request,
            $next,
            $destination,
            await $this->check($request),
        );
    }

    public function getProvider(): ?UserProvider<TUser> {
        return $this->provider;
    }

    private function credentialsProvider(): UserProvider<TUser> {
        $provider = $this->getProvider();
        invariant(
            $provider is nonnull,
            'Configure a provider with SessionGuard::withProvider',
        );
        return $provider;
    }

    private function identifier(TUser $user): string {
        $principal = $this->principal;
        invariant(
            $principal is nonnull,
            'Configure a principal with SessionGuard::withProvider',
        );
        return $principal($user);
    }

    private async function verifiedUser(
        UserProvider<TUser> $provider,
        dict<string, string> $credentials,
        ?(function(TUser): Awaitable<bool>) $allow = null,
    ): Awaitable<?TUser> {
        $started = (float)\microtime(true);
        $user = await $provider->retrieveByCredentials($credentials);
        if ($user is nonnull) {
            $valid = await $provider->validateCredentials($user, $credentials);
            if ($valid) {
                if ($allow is null) return $user;
                if (await $allow($user)) return $user;
            }
        }

        // Apply the same minimum duration to each rejected credential lookup.
        $remaining =
            200000 - (int)(((float)\microtime(true) - $started) * 1000000);
        if ($remaining > 0) await \HH\Asio\usleep($remaining);
        return null;
    }

    public async function validate(
        dict<string, string> $credentials,
    ): Awaitable<bool> {
        return (
            await $this->verifiedUser(
                $this->credentialsProvider(),
                $credentials,
            )
        ) is nonnull;
    }

    private async function rememberUser(
        Request $request,
        string $principal,
        TUser $user,
        ?BrowserSessionIdentity $identity = null,
    ): Awaitable<void> {
        if ($identity is null) {
            $request->clearSessionUser();
            $request->setRequestUser($principal, $user);
        } else {
            $request->setSessionUser($identity, $user);
        }
        $key = $this->key($request->sessionAuthVersion());
        await $request->context->once<?SessionGuardIdentity>(
            $key,
            async () ==> shape(
                'principal' => $principal,
                'user' => $user,
                'csrf' => $identity['csrf'] ?? null,
            ),
        );
    }

    public function setUser(Request $request, TUser $user): Awaitable<void> {
        return $this->rememberUser($request, $this->identifier($user), $user);
    }

    public async function once(
        Request $request,
        dict<string, string> $credentials,
    ): Awaitable<bool> {
        $provider = $this->credentialsProvider();
        $user = await $this->verifiedUser($provider, $credentials);
        if ($user is null) return false;
        await $provider->rehashPasswordIfRequired($user, $credentials, false);
        await $this->setUser($request, $user);
        return true;
    }

    public async function onceUsingId(
        Request $request,
        string $id,
    ): Awaitable<?TUser> {
        $user = await ($this->findUser)($id);
        if ($user is nonnull)
            await $this->rememberUser(
                $request,
                $this->principal is null ? $id : $this->identifier($user),
                $user,
            );
        return $user;
    }

    public function attempt(
        Request $request,
        dict<string, string> $credentials,
        bool $remember = false,
    ): Awaitable<?Response> {
        return $this->attemptWhen($request, $credentials, null, $remember);
    }

    public async function attemptWhen(
        Request $request,
        dict<string, string> $credentials,
        ?(function(TUser): Awaitable<bool>) $allow,
        bool $remember = false,
    ): Awaitable<?Response> {
        $provider = $this->credentialsProvider();
        $user = await $this->verifiedUser($provider, $credentials, $allow);
        if ($user is null) return null;
        await $provider->rehashPasswordIfRequired($user, $credentials, false);
        return await $this->login($request, $user, $remember);
    }

    private function loginUser(
        Request $request,
        string $principal,
        TUser $user,
        bool $remember,
    ): Awaitable<Response> {
        return $this->auth->loginWithIdentity(
            $request,
            $principal,
            $remember,
            $identity ==>
                $this->rememberUser($request, $principal, $user, $identity),
        );
    }

    public function login(
        Request $request,
        TUser $user,
        bool $remember = false,
    ): Awaitable<Response> {
        return $this->loginUser(
            $request,
            $this->identifier($user),
            $user,
            $remember,
        );
    }

    public async function loginUsingId(
        Request $request,
        string $id,
        bool $remember = false,
    ): Awaitable<?(TUser, Response)> {
        $user = await ($this->findUser)($id);
        if ($user is null) return null;
        $principal = $this->principal is null ? $id : $this->identifier($user);
        return tuple(
            $user,
            await $this->loginUser($request, $principal, $user, $remember),
        );
    }

    public async function viaRemember(Request $request): Awaitable<bool> {
        if (!$request->sessionWasRecalled()) return false;
        $hasUser = await $this->check($request);
        return $hasUser && $request->sessionWasRecalled();
    }

    public function logout(Request $request): Awaitable<Response> {
        return $this->auth->logout($request, false);
    }
}
