namespace App;

use namespace Hacklar;
use type App\Views\{
    account_settings,
    confirm_email,
    forgot_password,
    register_account,
    reset_password,
    verify_email,
};
use type Illuminate\Auth\Events\{PasswordReset, Registered, Verified};
use type Illuminate\Auth\Passwords\PasswordBrokerManager;
use type Illuminate\Auth\SessionGuard;

/**
 * The signed-in principal of a browser session: the example admin, a
 * social login, or an email-password Account. Unverified accounts sign in,
 * as in Laravel; routes that need a verified address use the verified
 * middleware.
 */
final class BrowserUser
    implements
        \HackCompat\Broadcasting\BroadcastIdentifiable,
        \Illuminate\Contracts\Auth\Authenticatable {
    public function __construct(
        public string $id,
        public ?string $email,
        public ?Account $account = null,
    ) {}

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getAuthIdentifierName(): string {
        return 'id';
    }

    public function getAuthIdentifier(): string {
        return $this->id;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getAuthPasswordName(): string {
        return 'password';
    }

    public function getAuthPassword(): ?string {
        return null;
    }

    // Presence channels report an opaque hash of the principal.
    public function getAuthIdentifierForBroadcasting(): string {
        return \hash('sha256', $this->id) as string;
    }

    public static async function find(
        AccountProvider $accounts,
        string $principal,
    ): Awaitable<?BrowserUser> {
        if (
            $principal === 'admin' ||
            \HH\Lib\Regex\matches(
                $principal,
                re'/^oauth:(?:github|google|microsoft):[a-f0-9]{64}$/D',
            )
        ) return new BrowserUser($principal, null);
        $account = await $accounts->retrieveById($principal);
        return $account is null
            ? null
            : new BrowserUser($principal, $account->email, $account);
    }
}

// The mail factory: the container's binding (which a test's mail fake
// replaces), or a manager built from the environment.
function mailFactory(): \Illuminate\Contracts\Mail\Factory {
    $services = \Illuminate\Container\Container::getInstance();
    return $services->bound<\Illuminate\Contracts\Mail\Factory>()
        ? $services->get<\Illuminate\Contracts\Mail\Factory>()
        : mailManager($services);
}

/**
 * Laravel's mail config from the environment. MAIL_MAILER names one
 * mailer (file, ses, resend, log or array) or a comma-separated failover
 * list; the file mailer writes JSON messages to MAIL_DIRECTORY. The
 * sender defaults to Laravel's hello@example.com.
 */
function mailManager(
    \Illuminate\Contracts\Container\Container $services,
): \Illuminate\Mail\MailManager {
    $drivers = \HH\Lib\Vec\map(
        \HH\Lib\Str\split(setting('MAIL_MAILER', 'file'), ','),
        $driver ==> \HH\Lib\Str\trim($driver),
    );
    $mailers = dict[];
    foreach ($drivers as $driver)
        $mailers[$driver] = mailerConfig($driver);
    $default = $drivers[0];
    if (\HH\Lib\C\count($drivers) > 1) {
        $default = 'failover';
        $mailers['failover'] =
            shape('transport' => 'failover', 'mailers' => $drivers);
    }
    $config = shape('default' => $default, 'mailers' => $mailers);
    // Laravel's config/mail.php defaults for the global sender.
    $config['from'] = shape(
        'address' => setting('MAIL_FROM_ADDRESS', 'hello@example.com'),
        'name' => setting('MAIL_FROM_NAME', setting('APP_NAME', 'Laravel')),
    );
    return (new \Illuminate\Mail\MailManager($services, $config))
        ->extend('file', ($_, $_) ==> {
            $root = setting('MAIL_DIRECTORY', '');
            invariant($root !== '', 'Configure a private MAIL_DIRECTORY');
            return new FileTransport(
                new \Illuminate\Filesystem\LocalFilesystemAdapter($root),
            );
        });
}

function mailerConfig(string $driver): \Illuminate\Mail\MailerConfig {
    if ($driver === 'ses') {
        $region = awsRegion();
        invariant(
            setting('MAIL_FROM_ADDRESS', '') !== '',
            'Configure the SES sender',
        );
        return shape(
            'transport' => 'ses-v2',
            'region' => $region,
            'endpoint' => setting(
                'SES_ENDPOINT',
                'https://email.'.$region.'.amazonaws.com',
            ),
        );
    }
    if ($driver === 'resend') {
        $key = setting('RESEND_API_KEY', '');
        invariant(
            setting('MAIL_FROM_ADDRESS', '') !== '' && $key !== '',
            'Configure Resend credentials and sender',
        );
        return shape('transport' => 'resend', 'key' => $key);
    }
    invariant(
        $driver === 'file' || $driver === 'log' || $driver === 'array',
        'Configure a supported MAIL_MAILER',
    );
    return shape('transport' => $driver);
}

/**
 * The account services, as a Laravel app's auth config and providers
 * register them: the account user provider and the account events. The
 * session guard is built by accountGuard(). The password broker manager
 * is built by accountPasswords(); its user type is erased, so it cannot
 * be a container key.
 */
function accountServices(\Illuminate\Container\Container $services): void {
    $services->singleton<AccountProvider>(
        $s ==> new AccountProvider(
            $s->get<\Illuminate\Database\Connection>(),
            Hacklar\Hashing::configured(),
        ),
    );
    $services->singleton<AccountEvents>($_ ==> new AccountEvents());
}

// The session guard over the account provider, for credential login.
// The container keys services by class, so SessionGuard<Account> would
// replace the SessionGuard<BrowserUser> binding; it is built here instead.
function accountGuard(
    \Illuminate\Container\Container $services,
): SessionGuard<Account> {
    return SessionGuard::withProvider<Account>(
        $services->get<Hacklar\BrowserAuth>(),
        $services->get<AccountProvider>(),
        $account ==> $account->email,
    );
}

/**
 * Laravel's default auth.passwords broker: the password_reset_tokens
 * table, links that expire after 60 minutes and one link a minute. The
 * tokens are read from the primary connection.
 */
function accountPasswords(
    \Illuminate\Database\Connection $db,
    AccountProvider $accounts,
): PasswordBrokerManager<Account> {
    $connections = new \Illuminate\Database\DatabaseManager();
    $connections->add($db->getName(), $db, null);
    return new PasswordBrokerManager<Account>(
        dict[
            'users' => shape(
                'driver' => 'database',
                'provider' => 'users',
                'table' => 'password_reset_tokens',
                'expire' => 60,
                'throttle' => 60,
            ),
        ],
        'users',
        $_ ==> $accounts,
        $accounts->getHasher(),
        setting('APP_KEY', ''),
        $connections,
    );
}

// A normalized email address, or a 422.
function accountEmail(mixed $value): string {
    if (!($value is string))
        throw new Hacklar\HttpError(422, 'Expected an email address');
    $email = \HH\Lib\Str\lowercase(\HH\Lib\Str\trim($value));
    if (
        \HH\Lib\Str\length($email) > 254 ||
        \filter_var($email, \FILTER_VALIDATE_EMAIL) === false
    ) throw new Hacklar\HttpError(422, 'Invalid email address');
    return $email;
}

// The new password from password and password_confirmation, as Laravel's
// 'confirmed' rule checks them.
function newPassword(dict<arraykey, mixed> $input): string {
    $password = $input['password'] ?? null;
    if (
        !($password is string) ||
        \HH\Lib\Str\length($password) < 12 ||
        \HH\Lib\Str\length($password) > 72 ||
        \HH\Lib\Str\contains($password, "\0")
    ) throw new Hacklar\HttpError(422, 'Choose a password of 12 to 72 bytes');
    if (($input['password_confirmation'] ?? null) !== $password)
        throw new Hacklar\HttpError(
            422,
            'The password field confirmation does not match.',
        );
    return $password;
}

function seeOther(string $location): \Illuminate\Http\Response {
    return new \Illuminate\Http\Response(
        '',
        303,
        dict['Location' => $location, 'Cache-Control' => 'no-store'],
    );
}

// Signs out every session and remembered login of the account and drops
// its pending email change.
async function revokeAccountSessions(
    Hacklar\Executor $db,
    string $email,
): Awaitable<void> {
    $identity = \hash('sha256', $email) as string;
    await $db->execute(
        Hacklar\Sql::raw(
            'DELETE FROM lara_account_email_changes WHERE email = ',
        )
            ->then(Hacklar\Sql::value($email)),
    );
    await $db->execute(
        Hacklar\Sql::raw('DELETE FROM lara_remember WHERE identity_hash = ')
            ->then(Hacklar\Sql::value($identity)),
    );
    await $db->execute(
        Hacklar\Sql::raw('DELETE FROM lara_sessions WHERE identity_hash = ')
            ->then(Hacklar\Sql::value($identity)),
    );
}

// The account's stored password hash, locked on MySQL inside a
// transaction.
async function accountPasswordHash(
    Hacklar\Executor $db,
    string $email,
): Awaitable<?string> {
    $select =
        Hacklar\Sql::raw('SELECT password FROM lara_accounts WHERE email = ')
            ->then(Hacklar\Sql::value($email));
    if ($db is Hacklar\Transaction && $db->dialect() === Hacklar\Dialect::MYSQL)
        $select = $select->then(Hacklar\Sql::raw(' FOR UPDATE'));
    $result = await $db->execute($select);
    return ($result['rows'][0]['password'] ?? null) as ?string;
}

async function accountTransaction<T>(
    \Illuminate\Database\Connection $db,
    (function(Hacklar\Transaction): Awaitable<T>) $work,
): Awaitable<T> {
    return await $db->transaction(
        $work,
        1,
        $db->dialect() === Hacklar\Dialect::SQLITE,
    );
}

/**
 * Creates an account, as Breeze's RegisteredUserController::store does:
 * the account is stored unverified and Registered is dispatched, which
 * sends the verification email. Returns null when the address is taken.
 */
async function registerAccount(
    \Illuminate\Database\Connection $db,
    AccountProvider $accounts,
    AccountEvents $events,
    string $email,
    string $password,
): Awaitable<?Account> {
    $hash = $accounts->getHasher()->make($password);
    $now = (string)\gmdate('Y-m-d H:i:s');
    $created = await accountTransaction($db, async $tx ==> {
        if (await accountPasswordHash($tx, $email) is nonnull) return false;
        await Hacklar\Writes::insert($tx, 'lara_accounts', vec[dict[
            'email' => $email,
            'password' => $hash,
            'email_verified_at' => null,
            'created_at' => $now,
            'updated_at' => $now,
        ]]);
        return true;
    });
    if (!$created) return null;
    $account = new Account($db, $email, $hash, null);
    await $events->registered->dispatch(new Registered($account));
    return $account;
}

/**
 * The password broker's reset callback, as Breeze's NewPasswordController
 * passes it: stores the new password and dispatches PasswordReset, whose
 * listener revokes the account's sessions, in one transaction. The token
 * row is claimed first, so one link resets the password at most once
 * even when two resets race past the broker's token check.
 */
async function resetAccountPassword(
    \Illuminate\Database\Connection $db,
    AccountEvents $events,
    \Illuminate\Contracts\Hashing\Hasher $hasher,
    Account $account,
    string $token,
    string $password,
): Awaitable<void> {
    $hash = $hasher->make($password);
    await accountTransaction($db, async $tx ==> {
        $select = Hacklar\Sql::raw(
            'SELECT token FROM password_reset_tokens WHERE email = ',
        )
            ->then(Hacklar\Sql::value($account->email));
        if ($tx->dialect() === Hacklar\Dialect::MYSQL)
            $select = $select->then(Hacklar\Sql::raw(' FOR UPDATE'));
        $stored = (await $tx->execute($select))['rows'][0]['token'] ?? null;
        if (!($stored is string) || !$hasher->check($token, $stored))
            throw new Hacklar\HttpError(422, 'Invalid or expired token');
        await $tx->execute(
            Hacklar\Sql::raw('DELETE FROM password_reset_tokens WHERE email = ')
                ->then(Hacklar\Sql::value($account->email)),
        );
        await $tx->execute(
            Hacklar\Sql::raw('UPDATE lara_accounts SET ')
                ->then(Hacklar\Writes::assignments(dict[
                    'password' => $hash,
                    'updated_at' => (string)\gmdate('Y-m-d H:i:s'),
                ]))
                ->then(Hacklar\Sql::raw(' WHERE email = '))
                ->then(Hacklar\Sql::value($account->email)),
        );
        await $events->passwordReset
            ->dispatch(new PasswordReset($account), $tx);
    });
}

// Checks the current password and replaces it, signing out every other
// session; the response signs this browser in again.
async function changeAccountPassword(
    \Illuminate\Database\Connection $db,
    AccountProvider $accounts,
    SessionGuard<Account> $guard,
    \Illuminate\Http\Request $request,
    Account $account,
    string $current,
    string $password,
): Awaitable<\Illuminate\Http\Response> {
    $saved = $account->getAuthPassword();
    if (
        !await $accounts->validateCredentials(
            $account,
            dict['email' => $account->email, 'password' => $current],
        )
    ) throw new Hacklar\HttpError(401, 'Invalid credentials');
    $hash = $accounts->getHasher()->make($password);
    return await accountTransaction($db, async $tx ==> {
        if (await accountPasswordHash($tx, $account->email) !== $saved)
            throw new Hacklar\HttpError(401, 'Invalid credentials');
        await $tx->execute(
            Hacklar\Sql::raw('UPDATE lara_accounts SET ')
                ->then(Hacklar\Writes::assignments(dict[
                    'password' => $hash,
                    'updated_at' => (string)\gmdate('Y-m-d H:i:s'),
                ]))
                ->then(Hacklar\Sql::raw(' WHERE email = '))
                ->then(Hacklar\Sql::value($account->email)),
        );
        await revokeAccountSessions($tx, $account->email);
        return await $guard->login(
            $request,
            $account,
            isset($request->cookies[Hacklar\RememberLogin::COOKIE]),
        );
    });
}

// Signs out the account's other sessions and remembered logins after
// checking its password.
async function logoutOtherAccountDevices(
    \Illuminate\Database\Connection $db,
    AccountProvider $accounts,
    \Illuminate\Http\Request $request,
    Account $account,
    string $password,
): Awaitable<void> {
    $saved = $account->getAuthPassword();
    if (
        !await $accounts->validateCredentials(
            $account,
            dict['email' => $account->email, 'password' => $password],
        )
    ) throw new Hacklar\HttpError(401, 'Invalid credentials');
    await accountTransaction($db, async $tx ==> {
        if (await accountPasswordHash($tx, $account->email) !== $saved)
            throw new Hacklar\HttpError(401, 'Invalid credentials');
        if (
            await (new Hacklar\BrowserAuth($tx))->user($request) !==
                $account->email
        )
            throw new Hacklar\HttpError(401, 'Authentication required');
        $current = \hash('sha256', $request->cookies['__Host-lara'] ?? '')
            as string;
        $owner = Hacklar\Sql::raw(' WHERE identity_hash = ')
            ->then(
                Hacklar\Sql::value(\hash('sha256', $account->email) as string),
            );
        await $tx->execute(
            Hacklar\Sql::raw('DELETE FROM lara_remember')->then($owner)
                ->then(Hacklar\Sql::raw(' AND session_id <> '))
                ->then(Hacklar\Sql::value($current)),
        );
        await $tx->execute(
            Hacklar\Sql::raw('DELETE FROM lara_sessions')->then($owner)
                ->then(Hacklar\Sql::raw(' AND id <> '))
                ->then(Hacklar\Sql::value($current)),
        );
    });
}

/**
 * Starts an email change: checks the password and that the new address
 * is free, stores a hash of a one-time token and lets $send queue the
 * confirmation in the same transaction.
 */
async function requestAccountEmailChange(
    \Illuminate\Database\Connection $db,
    AccountProvider $accounts,
    Account $account,
    string $email,
    string $password,
    (function(Hacklar\Transaction, string): Awaitable<void>) $send,
): Awaitable<void> {
    if ($account->email === $email)
        throw new Hacklar\HttpError(422, 'Enter a different email address');
    $saved = $account->getAuthPassword();
    if (
        !await $accounts->validateCredentials(
            $account,
            dict['email' => $account->email, 'password' => $password],
        )
    ) throw new Hacklar\HttpError(401, 'Invalid credentials');
    if (await accountPasswordHash($db, $email) is nonnull)
        throw new Hacklar\HttpError(409, 'Email address unavailable');
    await accountTransaction($db, async $tx ==> {
        if (await accountPasswordHash($tx, $account->email) !== $saved)
            throw new Hacklar\HttpError(401, 'Invalid credentials');
        $token = \HH\Lib\SecureRandom\string(64, '0123456789abcdef');
        $fields = dict[
            'new_email' => $email,
            'token_hash' => \hash('sha256', $token) as string,
            'expires' => \time() + 1800,
        ];
        $row = $fields;
        $row['email'] = $account->email;
        await Hacklar\Writes::insert(
            $tx,
            'lara_account_email_changes',
            vec[$row],
            $fields,
        );
        await $send($tx, $token);
    });
}

async function assertAccountEmailChange(
    Hacklar\Executor $db,
    string $current,
    string $email,
    mixed $token,
): Awaitable<void> {
    if (
        !($token is string) ||
        !\HH\Lib\Regex\matches($token, re'/^[0-9a-f]{64}$/D')
    ) throw new Hacklar\HttpError(422, 'Invalid or expired email change');
    $select = Hacklar\Sql::raw(
        'SELECT email FROM lara_account_email_changes WHERE email = ',
    )
        ->then(Hacklar\Sql::value($current))
        ->then(Hacklar\Sql::raw(' AND new_email = '))
        ->then(Hacklar\Sql::value($email))
        ->then(Hacklar\Sql::raw(' AND token_hash = '))
        ->then(Hacklar\Sql::value(\hash('sha256', $token) as string))
        ->then(Hacklar\Sql::raw(' AND expires > '))
        ->then(Hacklar\Sql::value(\time()));
    if ($db is Hacklar\Transaction && $db->dialect() === Hacklar\Dialect::MYSQL)
        $select = $select->then(Hacklar\Sql::raw(' FOR UPDATE'));
    if (!isset((await $db->execute($select))['rows'][0]))
        throw new Hacklar\HttpError(422, 'Invalid or expired email change');
}

/**
 * Moves the account to the confirmed address, which the link proved the
 * owner controls, so it is stored verified. The old address's sessions,
 * remembered logins and API tokens are revoked and this browser signs in
 * as the new address.
 */
async function confirmAccountEmailChange(
    \Illuminate\Database\Connection $db,
    SessionGuard<Account> $guard,
    \Illuminate\Http\Request $request,
    Account $account,
    string $email,
    mixed $token,
): Awaitable<\Illuminate\Http\Response> {
    $current = $account->email;
    return await accountTransaction($db, async $tx ==> {
        $password = await accountPasswordHash($tx, $current);
        $identity = await (new Hacklar\BrowserAuth($tx))->user($request);
        if ($password is null || $identity !== $current)
            throw new Hacklar\HttpError(401, 'Authentication required');
        await assertAccountEmailChange($tx, $current, $email, $token);
        if (await accountPasswordHash($tx, $email) is nonnull)
            throw new Hacklar\HttpError(409, 'Email address unavailable');
        await revokeAccountSessions($tx, $current);
        $now = (string)\gmdate('Y-m-d H:i:s');
        await $tx->execute(
            Hacklar\Sql::raw('UPDATE lara_accounts SET ')
                ->then(Hacklar\Writes::assignments(dict[
                    'email' => $email,
                    'email_verified_at' => $now,
                    'updated_at' => $now,
                ]))
                ->then(Hacklar\Sql::raw(' WHERE email = '))
                ->then(Hacklar\Sql::value($current)),
        );
        await $tx->execute(
            Hacklar\Sql::raw('DELETE FROM lara_api_tokens WHERE principal = ')
                ->then(Hacklar\Sql::value($current)),
        );
        return await $guard->login(
            $request,
            new Account($db, $email, $password, $now),
            isset($request->cookies[Hacklar\RememberLogin::COOKIE]),
        );
    });
}

// The signed-in account, or a 401.
async function signedInAccount(
    SessionGuard<BrowserUser> $browser,
    \Illuminate\Http\Request $request,
): Awaitable<Account> {
    $account = (await $browser->user($request))?->account;
    if ($account is null)
        throw new Hacklar\HttpError(401, 'Authentication required');
    return $account;
}

function accountRoutes(
    \Illuminate\Routing\Router $routes,
    \Illuminate\Container\Container $services,
): void {
    $db = $services->get<\Illuminate\Database\Connection>();
    $browser = $services->get<SessionGuard<BrowserUser>>();
    $sessions = $services->get<\Illuminate\Session\Middleware\StartSession>();
    $limiter = $services->get<\Illuminate\Cache\RateLimiter>();
    $accounts = $services->get<AccountProvider>();
    $resolveGuard = () ==> accountGuard($services);
    $resolveEvents = () ==> $services->get<AccountEvents>();
    $passwords = new \HH\Lib\Ref(null);
    $resolvePasswords = () ==> {
        $manager = $passwords->value ?? accountPasswords($db, $accounts);
        $passwords->value = $manager;
        return $manager->broker();
    };
    $web = vec[
        (\Illuminate\Http\Request $r, \HackCompat\Handler $next) ==>
            $sessions->handle($r, $next),
    ];
    $verification = new \Illuminate\Auth\Middleware\EnsureEmailIsVerified(
        async $identity ==>
            (await $accounts->retrieveById($identity))?->hasVerifiedEmail() ??
            false,
        '/verify-email',
    );
    // Forms carry the session's token; JSON clients send X-Lara-Login.
    $guestPost = (\Illuminate\Http\Request $r): void ==> {
        if ($r->getContentTypeFormat() === 'form')
            Hacklar\FormToken::verify($r);
        else if (($r->headers['x-lara-login'] ?? '') !== '1')
            throw new Hacklar\HttpError(403, 'Login header required');
    };
    $throttle = async (
        string $key,
        int $attempts,
        int $seconds,
    ): Awaitable<bool> ==> {
        if (await $limiter->tooManyAttempts($key, $attempts)) return false;
        await $limiter->hit($key, $seconds);
        return true;
    };
    $page = async (
        string $title,
        \Facebook\XHP\Core\node $body,
    ): Awaitable<\Illuminate\Http\Response> ==> {
        $page = await Hacklar\View::page(new \Laravel\Head\Head($title), $body);
        $page->headers['Cache-Control'] = 'no-store';
        $page->headers['Referrer-Policy'] = 'no-referrer';
        return $page;
    };

    $routes->named(
        Hacklar\Method::GET,
        'register',
        '/register',
        $r ==> $browser->redirectIfAuthenticated(
            $r,
            async $r ==> await $page(
                'Create your account',
                <register_account token={Hacklar\FormToken::issue($r)} />,
            ),
            '/me',
        ),
        $web,
    );
    $routes->named(
        Hacklar\Method::POST,
        'register.store',
        '/register',
        async $r ==> {
            $guestPost($r);
            if (!await $throttle('account-request:'.$r->remoteAddress, 20, 300))
                throw new Hacklar\HttpError(429, 'Too many requests');
            $input = $r->array();
            $email = accountEmail($input['email'] ?? null);
            $account = await registerAccount(
                $db,
                $accounts,
                $resolveEvents(),
                $email,
                newPassword($input),
            );
            if ($account is null)
                throw new Hacklar\HttpError(
                    422,
                    'The email has already been taken.',
                );
            $response = await $resolveGuard()->login($r, $account);
            if ($r->getContentTypeFormat() === 'form')
                return seeOther('/verify-email');
            $response->status = 201;
            return $response;
        },
        $web,
    );

    $routes->named(
        Hacklar\Method::GET,
        'verification.notice',
        '/verify-email',
        $r ==> $browser->authenticate($r, async $r ==> {
            $account = await signedInAccount($browser, $r);
            if ($account->hasVerifiedEmail()) return seeOther('/account');
            if (
                $r->prefers(vec['application/json', 'text/html']) !==
                    'text/html'
            )
                return \Illuminate\Http\Response::json(
                    shape('message' => 'Verify your email address'),
                );
            $sent = $r->session?->get('status') === 'verification-link-sent';
            return await $page(
                'Verify your email address',
                <verify_email csrf={$r->csrfToken as nonnull} sent={$sent} />,
            );
        }),
        $web,
    );
    $routes->named(
        Hacklar\Method::GET,
        'verification.verify',
        '/verify-email/{id}/{hash}',
        $r ==> $browser->authenticate(
            $r,
            $r ==> (
                new \Illuminate\Routing\Middleware\ValidateSignature(
                    $services->get<\Illuminate\Routing\UrlGenerator>(),
                )
            )->handle($r, async $r ==> {
                // Laravel's EmailVerificationRequest::authorize() and
                // fulfill().
                $account = await signedInAccount($browser, $r);
                if (!await $throttle('account-verify:'.$account->email, 6, 60))
                    throw new Hacklar\HttpError(429, 'Too many requests');
                $route = $r->route();
                if (
                    !\hash_equals(
                        $account->getAuthIdentifier(),
                        $route?->originalParameter('id') ?? '',
                    ) ||
                    !\hash_equals(
                        (string)\sha1($account->getEmailForVerification()),
                        $route?->originalParameter('hash') ?? '',
                    )
                ) throw new Hacklar\HttpError(403, 'Invalid verification link');
                if (!$account->hasVerifiedEmail()) {
                    $marked = await $account->markEmailAsVerified();
                    if ($marked)
                        await $resolveEvents()->verified
                            ->dispatch(new Verified($account));
                }
                return seeOther('/account?verified=1');
            }),
        ),
        $web,
    );
    $routes->named(
        Hacklar\Method::POST,
        'verification.send',
        '/email/verification-notification',
        $r ==> $browser->authenticate($r, async $r ==> {
            $account = await signedInAccount($browser, $r);
            if ($account->hasVerifiedEmail())
                return $r->getContentTypeFormat() === 'form'
                    ? seeOther('/account')
                    : \Illuminate\Http\Response::json(
                        shape('message' => 'Email address already verified'),
                    );
            if (!await $throttle('account-verify:'.$account->email, 6, 60))
                throw new Hacklar\HttpError(429, 'Too many requests');
            await $account->sendEmailVerificationNotification();
            if ($r->getContentTypeFormat() === 'form') {
                $r->session?->flash('status', 'verification-link-sent');
                return seeOther('/verify-email');
            }
            return \Illuminate\Http\Response::json(
                shape('status' => 'verification-link-sent'),
                202,
            );
        }),
        $web,
    );

    $routes->named(
        Hacklar\Method::GET,
        'password.request',
        '/forgot-password',
        async $r ==> {
            $status = $r->session?->get('status');
            return await $page(
                'Reset your password',
                <forgot_password
                    token={Hacklar\FormToken::issue($r)}
                    status={$status is string ? $status : null}
                />,
            );
        },
        $web,
    );
    $routes->named(
        Hacklar\Method::POST,
        'password.email',
        '/forgot-password',
        async $r ==> {
            $guestPost($r);
            $email = accountEmail($r->input('email'));
            if (!await $throttle('account-request:'.$r->remoteAddress, 20, 300))
                throw new Hacklar\HttpError(429, 'Too many requests');
            // The reply is the same whether or not the address has an
            // account; Breeze reports passwords.user as an error instead.
            if (await $throttle('account-email:reset:'.$email, 3, 900))
                await $resolvePasswords()
                    ->sendResetLink(dict['email' => $email]);
            $message =
                'If that address has an account, we have emailed a password reset link.';
            if ($r->getContentTypeFormat() === 'form') {
                $r->session?->flash('status', $message);
                return seeOther('/forgot-password');
            }
            return \Illuminate\Http\Response::json(
                shape('message' => $message),
                202,
            );
        },
        $web,
    );
    $routes->named(
        Hacklar\Method::GET,
        'password.reset',
        '/reset-password/{token}',
        async $r ==> {
            $token = $r->route()?->originalParameter('token') ?? '';
            $address = $r->query('email');
            $email = null;
            if ($address is nonnull) {
                // Laravel renders the form for any link; this one checks
                // the token first.
                $email = accountEmail($address);
                $broker = $resolvePasswords();
                $user = await $broker->getUser(dict['email' => $email]);
                if ($user is null)
                    throw
                        new Hacklar\HttpError(422, 'Invalid or expired token');
                if (!await $broker->tokenExists($user, $token))
                    throw
                        new Hacklar\HttpError(422, 'Invalid or expired token');
            }
            return await $page(
                'Reset your password',
                <reset_password
                    token={Hacklar\FormToken::issue($r)}
                    reset-token={$token}
                    email={$email}
                />,
            );
        },
        $web,
    );
    $routes->named(
        Hacklar\Method::POST,
        'password.store',
        '/reset-password',
        async $r ==> {
            if ($r->getContentTypeFormat() === 'form')
                Hacklar\FormToken::verify($r);
            $input = $r->array();
            $email = accountEmail($input['email'] ?? null);
            $token = $input['token'] ?? null;
            if (!($token is string))
                throw new Hacklar\HttpError(422, 'Invalid or expired token');
            $password = newPassword($input);
            $broker = $resolvePasswords();
            $status = await $broker->reset(
                dict[
                    'email' => $email,
                    'token' => $token,
                    'password' => $password,
                ],
                ($account, $new) ==> resetAccountPassword(
                    $db,
                    $resolveEvents(),
                    $accounts->getHasher(),
                    $account,
                    $token,
                    $new,
                ),
            );
            if (
                $status !==
                    \Illuminate\Contracts\Auth\PasswordBroker::PASSWORD_RESET
            )
                throw new Hacklar\HttpError(422, 'Invalid or expired token');
            if ($r->getContentTypeFormat() === 'form')
                return seeOther('/login');
            return \Illuminate\Http\Response::json(
                shape('status' => 'Your password has been reset.'),
            );
        },
        $web,
    );

    $routes->named(
        Hacklar\Method::GET,
        'account.settings',
        '/account',
        async $r ==> {
            $email = ($r->principal as nonnull);
            if (
                $r->prefers(vec['application/json', 'text/html']) ===
                    'text/html'
            ) {
                $response = await Hacklar\View::page(
                    new \Laravel\Head\Head('Account settings'),
                    <account_settings
                        email={$email}
                        csrf={$r->csrfToken as nonnull}
                    />,
                );
            } else {
                $response = \Illuminate\Http\Response::json(
                    shape('email' => $email, 'verified' => true),
                );
            }
            $response->headers['Cache-Control'] = 'private, no-store';
            return $response;
        },
        vec[
            (\Illuminate\Http\Request $r, \HackCompat\Handler $next) ==>
                $sessions->handle($r, $next),
            (\Illuminate\Http\Request $r, \HackCompat\Handler $next) ==>
                $browser->authenticate($r, $next),
            (\Illuminate\Http\Request $r, \HackCompat\Handler $next) ==>
                $verification->handle($r, $next),
        ],
    );
    $routes->addRoute(Hacklar\Method::POST, '/account/email', async $r ==> {
        $input = $r->array();
        $email = accountEmail($input['email'] ?? null);
        $password = $input['current_password'] ?? null;
        if (!($password is string))
            throw new Hacklar\HttpError(422, 'Current password required');
        $account = await signedInAccount($browser, $r);
        $queue = $services->get<Hacklar\JobQueue>();
        await requestAccountEmailChange(
            $db,
            $accounts,
            $account,
            $email,
            $password,
            async ($tx, $token) ==> {
                $message = accountMail(
                    $email,
                    'Confirm your email change',
                    '/account/email/confirm',
                    $token,
                );
                await (new \Illuminate\Mail\SendQueuedMailable($message))
                    ->enqueue($queue, $tx);
            },
        );
        if ($r->getContentTypeFormat() === 'form') return seeOther('/account');
        return \Illuminate\Http\Response::json(
            shape(
                'message' => 'Check your new address for a confirmation link',
            ),
            202,
        );
    });
    $routes->get(
        '/account/email/confirm',
        $r ==> $browser->authenticate($r, async $r ==> {
            $email = accountEmail($r->query['email'] ?? null);
            $code = ($r->query('token') |> $$ is string ? $$ : '');
            await assertAccountEmailChange(
                $db,
                $r->principal as nonnull,
                $email,
                $code,
            );
            $page = await Hacklar\View::page(
                new \Laravel\Head\Head('Confirm email change'),
                <confirm_email
                    email={$email}
                    code={$code}
                    csrf={$r->csrfToken as nonnull}
                />,
            );
            $page->headers['Cache-Control'] = 'private, no-store';
            $page->headers['Referrer-Policy'] = 'no-referrer';
            return $page;
        }),
    );
    $routes->addRoute(
        Hacklar\Method::POST,
        '/account/email/confirm',
        async $r ==> {
            $input = $r->array();
            $response = await confirmAccountEmailChange(
                $db,
                $resolveGuard(),
                $r,
                await signedInAccount($browser, $r),
                accountEmail($input['email'] ?? null),
                $input['token'] ?? null,
            );
            if ($r->getContentTypeFormat() === 'form') {
                $response->status = 303;
                $response->body = '';
                $response->headers['Location'] = '/account';
            }
            return $response;
        },
    );
    $routes->addRoute(
        Hacklar\Method::POST,
        '/account/sessions/logout-others',
        async $r ==> {
            $current = $r->input('current_password');
            if (!($current is string))
                throw new Hacklar\HttpError(422, 'Current password required');
            await logoutOtherAccountDevices(
                $db,
                $accounts,
                $r,
                await signedInAccount($browser, $r),
                $current,
            );
            if ($r->getContentTypeFormat() === 'form')
                return seeOther('/account');
            return \Illuminate\Http\Response::json(
                shape('message' => 'Other sessions revoked'),
            );
        },
    );
    $routes->addRoute(Hacklar\Method::POST, '/account/password', async $r ==> {
        $input = $r->array();
        $current = $input['current_password'] ?? null;
        if (!($current is string))
            throw new Hacklar\HttpError(422, 'Current password required');
        return await changeAccountPassword(
            $db,
            $accounts,
            $resolveGuard(),
            $r,
            await signedInAccount($browser, $r),
            $current,
            newPassword($input),
        );
    });
    $routes->addRoute(
        Hacklar\Method::GET,
        '/auth/{provider}',
        async $r ==> await socialLogin(
            $db,
            $r->route()?->originalParameter('provider') ?? '',
        )->redirect(),
    );
    $routes->addRoute(
        Hacklar\Method::GET,
        '/auth/{provider}/callback',
        async $r ==> await socialLogin(
            $db,
            $r->route()?->originalParameter('provider') ?? '',
        )->callback($r),
    );
}

// The email change confirmation, with a link to APP_URL.
function accountMail(
    string $email,
    string $subject,
    string $path,
    string $token,
): AccountMail {
    $url = \HH\Lib\Str\trim_right(
        setting('APP_URL', 'http://localhost:8080'),
        '/',
    ).
        $path.
        '?'.
        \http_build_query(
            dict['email' => $email, 'token' => $token],
            '',
            '&',
            \PHP_QUERY_RFC3986,
        );
    return new AccountMail($email, $subject, $url, $token);
}

/**
 * The notification channels: Laravel's mail channel over the container's
 * mailer (or one built from the environment), and the example's sms
 * (Telnyx) and slack channels. Queued text notifications are registered
 * for the worker.
 */
function notifications(
    \Illuminate\Container\Container $services,
): \Illuminate\Notifications\ChannelManager {
    $manager = new \Illuminate\Notifications\ChannelManager($services);
    $manager->extend(
        'mail',
        $s ==> new \Illuminate\Notifications\Channels\MailChannel(
            $s->bound<\Illuminate\Contracts\Mail\Factory>()
                ? $s->get<\Illuminate\Contracts\Mail\Factory>()
                : mailManager($s),
        ),
    );
    $manager->extend('sms', $_ ==> {
        $key = setting('TELNYX_KEY', '');
        $from = setting('SMS_FROM', '');
        invariant(
            $key !== '' && $from !== '',
            'Configure TELNYX_KEY and SMS_FROM',
        );
        return new SmsChannel(new Hacklar\CurlClient(), $key, $from);
    });
    $manager->extend('slack', $_ ==> {
        invariant(
            setting('SLACK_BOT_TOKEN', '') !== '',
            'Configure SLACK_BOT_TOKEN',
        );
        return new \Laravel\Slack\SlackChannel(
            slackBot(new Hacklar\CurlClient(), new Hacklar\Clock()),
        );
    });
    QueuedTextNotification::register($manager->queuedNotifications());
    return $manager;
}

function socialLogin(
    \Illuminate\Database\Connection $db,
    string $name,
): \Laravel\Auth\Social\SocialLogin {
    switch ($name) {
        case 'github':
            $urls = tuple(
                'https://github.com/login/oauth/authorize',
                'https://github.com/login/oauth/access_token',
                'https://api.github.com/user',
                'read:user',
                'id',
            );
            break;
        case 'google':
            $urls = tuple(
                'https://accounts.google.com/o/oauth2/v2/auth',
                'https://oauth2.googleapis.com/token',
                'https://openidconnect.googleapis.com/v1/userinfo',
                'openid profile',
                'sub',
            );
            break;
        case 'microsoft':
            $tenant =
                \HH\Lib\Str\lowercase(setting('MICROSOFT_TENANT', 'common'));
            invariant(
                \HH\Lib\Regex\matches(
                    $tenant,
                    re'/^(?:common|organizations|consumers|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$/D',
                ),
                'Invalid Microsoft tenant',
            );
            $authority =
                'https://login.microsoftonline.com/'.$tenant.'/oauth2/v2.0';
            $urls = tuple(
                $authority.'/authorize',
                $authority.'/token',
                'https://graph.microsoft.com/oidc/userinfo',
                'openid profile',
                'sub',
            );
            break;
        default:
            throw new Hacklar\HttpError(404, 'Unknown provider');
    }
    $prefix = \HH\Lib\Str\uppercase($name);
    $client = setting($prefix.'_CLIENT_ID', '');
    $secret = setting($prefix.'_CLIENT_SECRET', '');
    if ($client === '' || $secret === '')
        throw new Hacklar\HttpError(404, 'Provider is disabled');
    $provider = shape(
        'name' => $name,
        'client_id' => $client,
        'secret' => $secret,
        'redirect' => \HH\Lib\Str\trim_right(
            setting('APP_URL', 'http://localhost:8080'),
            '/',
        ).
            '/auth/'.
            $name.
            '/callback',
        'authorize' => $urls[0],
        'token' => $urls[1],
        'profile' => $urls[2],
        'scope' => $urls[3],
        'subject' => $urls[4],
    );
    if ($name === 'github')
        $provider['verified_email_source'] =
            \Laravel\Auth\Social\SocialEmailSource::GITHUB;
    else if ($name === 'google')
        $provider['verified_email_source'] =
            \Laravel\Auth\Social\SocialEmailSource::GOOGLE;
    else if (\Illuminate\Support\Env::flag('MICROSOFT_VERIFIED_EMAIL', false))
        $provider['verified_email_source'] =
            \Laravel\Auth\Social\SocialEmailSource::MICROSOFT;
    return new \Laravel\Auth\Social\SocialLogin(
        $db,
        new Hacklar\CurlClient(),
        $provider,
    );
}
