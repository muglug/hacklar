namespace Illuminate\Auth;

use type Hacklar\{BrowserAuth, BrowserSessionIdentity, HttpError};
use type HackCompat\{Handler};
use type Illuminate\Auth\Events\{
    Attempting,
    Authenticated,
    CurrentDeviceLogout,
    Failed,
    Login,
    Logout,
    OtherDeviceLogout,
    Validated,
};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Contracts\Auth\{
    Authenticatable,
    StatefulGuard,
    UserProvider,
};
use type Illuminate\Http\{Request, Response};

case type SessionGuardEvent<TUser as nonnull> = Attempting
    | Authenticated<TUser>
    | Failed<TUser>
    | Login<TUser>
    | Logout<TUser>
    | CurrentDeviceLogout<TUser>
    | OtherDeviceLogout<TUser>
    | Validated<TUser>;

type SessionGuardIdentity = shape(
    'principal' => string,
    'user' => nonnull,
    'csrf' => ?string,
    'observed' => bool,
);

/**
 * Laravel's Illuminate\Auth\SessionGuard. One guard serves concurrent
 * requests, so the request is a parameter rather than state
 * (setRequest/getRequest are not ported) and the user is cached on the
 * request. Hacklar\BrowserAuth keeps the session and remember tokens in the
 * database and sets their cookies on the login response, so Laravel's
 * session and cookie-jar plumbing (getSession, getCookieJar, recaller,
 * queueRecallerCookie, cycleRememberToken, updateSession and their kin) is
 * not ported. logoutOtherDevices deletes the principal's other sessions
 * rather than rehashing the password to invalidate them.
 */
final class SessionGuard<<<__Enforceable>> reify TUser as Authenticatable>
    implements
        StatefulGuard<TUser>,
        \Illuminate\Contracts\Auth\SupportsBasicAuth {
    use GuardHelpers;

    private string $memo;
    private ?UserProvider<TUser> $provider = null;
    private ?(function(TUser): string) $principal = null;
    private ?Dispatcher<SessionGuardEvent<TUser>> $events = null;
    // The number of minutes a "remember me" login lasts; null keeps
    // BrowserAuth's default.
    private ?int $rememberDuration = null;

    public function __construct(
        private BrowserAuth $auth,
        private (function(string): Awaitable<?TUser>) $findUser,
        private ?string $login = '/login',
        private string $name = 'web',
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel's guard takes a timebox to substitute. */
        ?\Illuminate\Support\Timebox $timebox = null,
        // Laravel's hashing.rehash_on_login: rehash a password whose hash
        // needs it after a successful attempt.
        private bool $rehashOnLogin = true,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel's guard takes the timebox duration. */
        private int $timeboxDuration = 200000,
    ) {
        $this->memo = 'auth.session.'.\Illuminate\Support\Str::uuid();
        $this->timebox = $timebox ?? new \Illuminate\Support\Timebox();
    }

    private \Illuminate\Support\Timebox $timebox;

    // The timebox that gives every credential check the same minimum
    // duration.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel's public guard API. */
    public function getTimebox(): \Illuminate\Support\Timebox {
        return $this->timebox;
    }

    public static function withProvider<
        <<__Enforceable>> reify TModel as Authenticatable,
    >(
        BrowserAuth $auth,
        UserProvider<TModel> $provider,
        (function(TModel): string) $principal,
        ?string $login = '/login',
        string $name = 'web',
        bool $rehashOnLogin = true,
    ): SessionGuard<TModel> {
        $guard = new SessionGuard<TModel>(
            $auth,
            $id ==> $provider->retrieveById($id),
            $login,
            $name,
            null,
            $rehashOnLogin,
        );
        $guard->provider = $provider;
        $guard->principal = $principal;
        return $guard;
    }

    public function getDispatcher(): ?Dispatcher<SessionGuardEvent<TUser>> {
        return $this->events;
    }

    public function setDispatcher(
        Dispatcher<SessionGuardEvent<TUser>> $events,
    ): void {
        $this->events = $events;
    }

    private async function emit(
        SessionGuardEvent<TUser> $event,
    ): Awaitable<void> {
        $events = $this->getDispatcher();
        if ($events is nonnull) await $events->dispatch($event);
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
                    'observed' => true,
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
        $user = $result['user'];
        if ($result['observed'] && $this->events is nonnull && $user is TUser) {
            // Mark first, so listeners can ask this guard for the current user.
            $eventKey = $this->key($version).':observed';
            if ($request->context->getHidden($eventKey) !== true) {
                $request->context->addHidden($eventKey, true);
                if ($request->sessionWasRecalled()) {
                    await $this->emit(new Login($this->name, $user, true));
                } else {
                    await $this->emit(new Authenticated($this->name, $user));
                }
            }
        }
        return $request->sessionAuthVersion() === $version ? $result : null;
    }

    public async function user(Request $request): Awaitable<?TUser> {
        $user = (await $this->identity($request))['user'] ?? null;
        return $user is TUser ? $user : null;
    }

    public async function id(Request $request): Awaitable<?string> {
        return (await $this->identity($request))['principal'] ?? null;
    }

    // GuardHelpers' check(), by the resolved user rather than the id.
    <<__Override>>
    public async function check(Request $request): Awaitable<bool> {
        return (await $this->user($request)) is nonnull;
    }

    public async function authenticate(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        if (await $this->guest($request))
            return BrowserAuth::unauthenticated($request, $this->login);
        return await $next($request);
    }

    public async function requireUser(Request $request): Awaitable<TUser> {
        $user = await $this->user($request);
        if ($user is null) throw new HttpError(401, 'Authentication required');
        return $user;
    }

    // Laravel's RedirectIfAuthenticated middleware: lets guests through
    // and sends signed-in users to $destination.
    public async function redirectIfAuthenticated(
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

    // Get a unique identifier for the auth session value.
    public function getName(): string {
        return 'login_'.$this->name.'_'.\sha1(nameof static);
    }

    // Get the name of the cookie used to store the "recaller".
    public function getRecallerName(): string {
        return \Hacklar\RememberLogin::COOKIE;
    }

    // Get the number of minutes the remember me cookie should be valid for.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function getRememberDuration(): int {
        return $this->rememberDuration ??
            (int)(\Hacklar\RememberLogin::LIFETIME / 60);
    }

    // Set the number of minutes the remember me cookie should be valid for.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setRememberDuration(int $minutes): this {
        $this->rememberDuration = $minutes;
        return $this;
    }

    // Return the currently cached user of the request, without loading
    // one.
    public function getUser(Request $request): ?TUser {
        return $request->user<TUser>();
    }

    // Get the last user the request attempted to authenticate.
    // The request context holds scalars, so the principal is kept and
    // the user found again.
    public async function getLastAttempted(
        Request $request,
    ): Awaitable<?TUser> {
        $principal = $request->context->getHidden($this->lastAttemptedKey());
        if (!($principal is string)) return null;
        return await ($this->findUser)($principal);
    }

    private function lastAttemptedKey(): string {
        return $this->memo.':last-attempted';
    }

    // Forget the request's current user.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function forgetUser(Request $request): this {
        $request->clearSessionUser();
        return $this;
    }

    // Register an authentication attempt event listener.
    public function attempting(
        (function(Attempting): Awaitable<void>) $callback,
    ): void {
        $events = $this->events;
        if ($events is null) return;
        $events->listen(async $event ==> {
            if ($event is Attempting) await $callback($event);
        });
    }

    // Determine if the user matches the credentials.
    protected async function hasValidCredentials(
        ?TUser $user,
        dict<string, string> $credentials,
    ): Awaitable<bool> {
        if ($user is null) return false;
        $valid = await $this->credentialsProvider()
            ->validateCredentials($user, $credentials);
        if ($valid) await $this->fireValidatedEvent($user);
        return $valid;
    }

    // Determine if the user should login by executing the given callbacks.
    protected async function shouldLogin(
        vec<(function(TUser): Awaitable<bool>)> $callbacks,
        TUser $user,
    ): Awaitable<bool> {
        foreach ($callbacks as $callback) {
            if (!await $callback($user)) return false;
        }
        return true;
    }

    // Log the user out of the application on their current device only:
    // the remembered login of other devices stays.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function logoutCurrentDevice(
        Request $request,
    ): Awaitable<Response> {
        $user = await $this->user($request);
        $published = new \HH\Lib\Ref(false);
        $response = await $this->auth->logout($request, false, async () ==> {
            $published->value = true;
        });
        await $this->auth->afterCommit(async () ==> {
            if ($published->value && $user is nonnull)
                await $this->emit(new CurrentDeviceLogout($this->name, $user));
        });
        return $response;
    }

    // Invalidate other sessions for the current user after checking the
    // password.
    public async function logoutOtherDevices(
        Request $request,
        string $password,
    ): Awaitable<?TUser> {
        $user = await $this->user($request);
        if ($user is null) return null;
        await $this->rehashUserPasswordForDeviceLogout($user, $password);
        await $this->auth
            ->logoutOtherSessions($request, $this->identifier($user));
        await $this->fireOtherDeviceLogoutEvent($user);
        return $user;
    }

    // Laravel rehashes the password so other sessions fail; the sessions
    // are deleted here, so this only checks the password.
    protected async function rehashUserPasswordForDeviceLogout(
        TUser $user,
        string $password,
    ): Awaitable<void> {
        $valid = await $this->credentialsProvider()
            ->validateCredentials($user, dict['password' => $password]);
        if (!$valid)
            throw new \InvalidArgumentException(
                'The given password does not match the current password.',
            );
    }

    // Fire the other device logout event if the dispatcher is set.
    protected function fireOtherDeviceLogoutEvent(
        TUser $user,
    ): Awaitable<void> {
        return $this->emit(new OtherDeviceLogout($this->name, $user));
    }

    public function getProvider(): ?UserProvider<TUser> {
        return $this->provider;
    }

    public function setProvider(UserProvider<TUser> $provider): void {
        $this->provider = $provider;
    }

    protected function rehashPasswordIfRequired(
        TUser $user,
        dict<string, string> $credentials,
    ): Awaitable<void> {
        if (!$this->rehashOnLogin)
            return async {
            };
        return $this->credentialsProvider()
            ->rehashPasswordIfRequired($user, $credentials, false);
    }

    protected function fireAttemptEvent(
        dict<string, string> $credentials,
        bool $remember = false,
    ): Awaitable<void> {
        return
            $this->emit(new Attempting($this->name, $credentials, $remember));
    }

    protected function fireValidatedEvent(TUser $user): Awaitable<void> {
        return $this->emit(new Validated($this->name, $user));
    }

    protected function fireLoginEvent(
        TUser $user,
        bool $remember = false,
    ): Awaitable<void> {
        return $this->emit(new Login($this->name, $user, $remember));
    }

    protected function fireAuthenticatedEvent(TUser $user): Awaitable<void> {
        return $this->emit(new Authenticated($this->name, $user));
    }

    protected function fireFailedEvent(
        ?TUser $user,
        dict<string, string> $credentials,
    ): Awaitable<void> {
        return $this->emit(new Failed($this->name, $user, $credentials));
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

    // Checked inside the timebox, as Laravel's attempt and validate are;
    // only an accepted user returns before the minimum duration.
    private async function verifyCredentials(
        UserProvider<TUser> $provider,
        dict<string, string> $credentials,
        ?(function(TUser): Awaitable<bool>) $allow = null,
        bool $reportFailure = false,
        ?Request $request = null,
    ): Awaitable<?TUser> {
        return await $this->timebox->call(
            async $timebox ==> {
                $user = await $provider->retrieveByCredentials($credentials);
                if ($request is nonnull)
                    $request->context->addHidden(
                        $this->lastAttemptedKey(),
                        $user is null ? null : $this->identifier($user),
                    );
                if ($user is nonnull) {
                    $valid =
                        await $this->hasValidCredentials($user, $credentials);
                    $allowed = $valid;
                    if ($valid && $allow is nonnull)
                        $allowed = await $this->shouldLogin(vec[$allow], $user);
                    if ($allowed) {
                        $timebox->returnEarly();
                        return $user;
                    }
                }

                if ($reportFailure)
                    await $this->fireFailedEvent($user, $credentials);
                return null;
            },
            $this->timeboxDuration,
        );
    }

    public async function validate(
        dict<string, string> $credentials = dict[],
    ): Awaitable<bool> {
        return (
            await $this->verifyCredentials(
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
                'observed' => false,
            ),
        );
    }

    private async function assignUser(
        Request $request,
        string $principal,
        TUser $user,
    ): Awaitable<void> {
        await $this->rememberUser($request, $principal, $user);
        await $this->fireAuthenticatedEvent($user);
    }

    // Laravel's guards take any Authenticatable; this one keeps users of
    // its own class.
    private function ofUserType(Authenticatable $user): TUser {
        return $user as TUser;
    }

    public async function setUser(
        Request $request,
        Authenticatable $user,
    ): Awaitable<this> {
        $user = $this->ofUserType($user);
        await $this->assignUser($request, $this->identifier($user), $user);
        return $this;
    }

    public async function once(
        Request $request,
        dict<string, string> $credentials,
    ): Awaitable<bool> {
        $provider = $this->credentialsProvider();
        await $this->fireAttemptEvent($credentials, false);
        $user = await $this->verifyCredentials(
            $provider,
            $credentials,
            null,
            true,
            $request,
        );
        if ($user is null) return false;
        await $this->rehashPasswordIfRequired($user, $credentials);
        await $this->setUser($request, $user);
        return true;
    }

    // Logs in from HTTP Basic credentials unless the request already has a
    // user. Returns the login response to send with the session cookie, or
    // null when the request was already authenticated; invalid or missing
    // credentials throw a 401 asking for Basic authentication.
    public async function basic(
        Request $request,
        string $field = 'email',
        dict<string, string> $extraConditions = dict[],
    ): Awaitable<?Response> {
        if (await $this->check($request)) return null;
        $response =
            await $this->attemptBasic($request, $field, $extraConditions);
        if ($response is null) $this->failedBasicResponse();
        return $response;
    }

    // Authenticates this request alone from HTTP Basic credentials.
    public async function onceBasic(
        Request $request,
        string $field = 'email',
        dict<string, string> $extraConditions = dict[],
    ): Awaitable<void> {
        $credentials = \HH\Lib\Dict\merge(
            $this->basicCredentials($request, $field),
            $extraConditions,
        );
        if (!await $this->once($request, $credentials))
            $this->failedBasicResponse();
    }

    protected async function attemptBasic(
        Request $request,
        string $field,
        dict<string, string> $extraConditions = dict[],
    ): Awaitable<?Response> {
        if (($request->getUser() ?? '') === '') return null;
        return await $this->attempt(
            $request,
            \HH\Lib\Dict\merge(
                $this->basicCredentials($request, $field),
                $extraConditions,
            ),
        );
    }

    protected function basicCredentials(
        Request $request,
        string $field,
    ): dict<string, string> {
        return dict[
            $field => $request->getUser() ?? '',
            'password' => $request->getPassword() ?? '',
        ];
    }

    protected function failedBasicResponse(): noreturn {
        throw new HttpError(
            401,
            'Invalid credentials.',
            dict['WWW-Authenticate' => 'Basic'],
        );
    }

    public async function onceUsingId(
        Request $request,
        string $id,
    ): Awaitable<?TUser> {
        $user = await ($this->findUser)($id);
        if ($user is nonnull)
            await $this->assignUser(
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
        await $this->fireAttemptEvent($credentials, $remember);
        $user = await $this->verifyCredentials(
            $provider,
            $credentials,
            $allow,
            true,
            $request,
        );
        if ($user is null) return null;
        await $this->rehashPasswordIfRequired($user, $credentials);
        return await $this->login($request, $user, $remember);
    }

    private async function loginUser(
        Request $request,
        string $principal,
        TUser $user,
        bool $remember,
    ): Awaitable<Response> {
        $published = new \HH\Lib\Ref(false);
        $response = await $this->auth->loginWithIdentity(
            $request,
            $principal,
            $remember,
            async $identity ==> {
                await $this->rememberUser(
                    $request,
                    $principal,
                    $user,
                    $identity,
                );
                $published->value = true;
            },
            $this->rememberDuration is null
                ? null
                : $this->rememberDuration * 60,
        );
        // Dispatch outside the browser operation queue so listeners can start
        // a new authentication operation on the same request.
        await $this->auth->afterCommit(async () ==> {
            if (!$published->value) return;
            await $this->fireLoginEvent($user, $remember);
            await $this->fireAuthenticatedEvent($user);
        });
        return $response;
    }

    public function login(
        Request $request,
        Authenticatable $user,
        bool $remember = false,
    ): Awaitable<Response> {
        $user = $this->ofUserType($user);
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

    public async function logout(Request $request): Awaitable<Response> {
        if ($this->events is null)
            return await $this->auth->logout($request, false);
        $user = await $this->user($request);
        $published = new \HH\Lib\Ref(false);
        $response = await $this->auth->logout($request, false, async () ==> {
            $published->value = true;
        });
        await $this->auth->afterCommit(async () ==> {
            if ($published->value)
                await $this->emit(new Logout($this->name, $user));
        });
        return $response;
    }
}
