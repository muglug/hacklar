namespace App;

use namespace Hacklar;
use type App\Views\{account_settings, confirm_email, recovery};

final class BrowserUser
    implements \HackCompat\Broadcasting\BroadcastIdentifiable {
    public function __construct(public string $id, public ?string $email) {}

    // Presence channels report an opaque hash of the principal.
    public function getAuthIdentifierForBroadcasting(): string {
        return \hash('sha256', $this->id) as string;
    }

    public static async function find(
        Hacklar\Accounts $accounts,
        string $principal,
    ): Awaitable<?BrowserUser> {
        if (
            $principal === 'admin' ||
            \HH\Lib\Regex\matches(
                $principal,
                re'/^oauth:(?:github|google|microsoft):[a-f0-9]{64}$/D',
            )
        ) return new BrowserUser($principal, null);
        if (await $accounts->verified($principal))
            return new BrowserUser($principal, $principal);
        return null;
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
    \Illuminate\Container\Container $services,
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

function accountRoutes(
    \Illuminate\Routing\Router $routes,
    \Illuminate\Database\Connection $db,
    \Illuminate\Auth\SessionGuard<BrowserUser> $browser,
    \Illuminate\Session\Middleware\StartSession $sessions,
    (function(): Hacklar\JobQueue) $resolveQueue,
    \Illuminate\Cache\RateLimiter $limiter,
): void {
    $accounts = new Hacklar\Accounts($db);
    $verification = new \Illuminate\Auth\Middleware\EnsureEmailIsVerified(
        $identity ==> $accounts->verified($identity),
        '/account/verify/request',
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
        $email = Hacklar\Accounts::email($input['email'] ?? null);
        $password = $input['current_password'] ?? null;
        if (!($password is string))
            throw new Hacklar\HttpError(422, 'Current password required');
        $queue = $resolveQueue();
        await $accounts->requestEmailChange($r, $email, $password, async (
            $tx,
            $token,
        ) ==> {
            $message = accountMail(
                $email,
                'Confirm your email change',
                '/account/email/confirm',
                $token,
            );
            await (new \Illuminate\Mail\SendQueuedMailable($message))
                ->enqueue($queue, $tx);
        });
        if ($r->isForm())
            return new \Illuminate\Http\Response(
                '',
                303,
                dict['Location' => '/account', 'Cache-Control' => 'no-store'],
            );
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
            $email = Hacklar\Accounts::email($r->query['email'] ?? null);
            $code = ($r->query('token') |> $$ is string ? $$ : '');
            await $accounts->checkEmailChange(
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
            $response = await $accounts->confirmEmailChange(
                $r,
                Hacklar\Accounts::email($input['email'] ?? null),
                $input['token'] ?? null,
            );
            if ($r->isForm()) {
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
            await (new Hacklar\Accounts($db))->logoutOtherDevices($r, $current);
            if ($r->isForm())
                return new \Illuminate\Http\Response(
                    '',
                    303,
                    dict[
                        'Location' => '/account',
                        'Cache-Control' => 'no-store',
                    ],
                );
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
        return await (new Hacklar\Accounts($db))->changePassword(
            $r,
            $current,
            $input['password'] ?? null,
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
    foreach (
        vec[Hacklar\AccountAction::VERIFY, Hacklar\AccountAction::RESET] as
            $action
    ) {
        $path = '/account/'.(string)$action;
        $title = $action === Hacklar\AccountAction::VERIFY
            ? 'Create your account'
            : 'Reset your password';
        foreach (
            dict[$path => false, $path.'/request' => true] as $url => $request
        )
            $routes->get($url, async $r ==> {
                $email = null;
                $code = ($r->query('token') |> $$ is string ? $$ : '');
                $address = $r->query['email'] ?? null;
                if (!$request && ($code !== '' || $address is nonnull)) {
                    $email = Hacklar\Accounts::email($address);
                    await (new Hacklar\Accounts($db))->checkToken(
                        $action,
                        $email,
                        $code,
                    );
                }
                $page = await Hacklar\View::page(
                    new \Laravel\Head\Head($title),
                    <recovery
                        title={$title}
                        token={Hacklar\FormToken::issue($r)}
                        request-code={$request}
                        destination={$url}
                        email={$email}
                        email-code={$email is null ? null : $code}
                    />,
                );
                $page->headers['Cache-Control'] = 'no-store';
                $page->headers['Referrer-Policy'] = 'no-referrer';
                return $page;
            });
        $routes->addRoute(
            Hacklar\Method::POST,
            $path.'/request',
            async $request ==> {
                if ($request->isForm()) Hacklar\FormToken::verify($request);
                else if (($request->headers['x-lara-login'] ?? '') !== '1')
                    throw new Hacklar\HttpError(403, 'Login header required');
                $email = Hacklar\Accounts::email($request->input('email'));
                $requestKey = 'account-request:'.$request->remoteAddress;
                if (await $limiter->tooManyAttempts($requestKey, 20))
                    throw new Hacklar\HttpError(429, 'Too many requests');
                await $limiter->hit($requestKey, 300);
                $emailKey = 'account-email:'.(string)$action.':'.$email;
                if (!await $limiter->tooManyAttempts($emailKey, 3)) {
                    await $limiter->hit($emailKey, 900);
                    await $resolveQueue()->push(
                        'account.'.(string)$action,
                        $email,
                    );
                }
                if ($request->isForm())
                    return new \Illuminate\Http\Response(
                        '',
                        303,
                        dict[
                            'Location' => $path,
                            'Cache-Control' => 'no-store',
                        ],
                    );
                return \Illuminate\Http\Response::json(
                    shape(
                        'message' => 'If eligible, you will receive an email.',
                    ),
                    202,
                );
            },
        );
        $routes->addRoute(Hacklar\Method::POST, $path, async $request ==> {
            if ($request->isForm()) Hacklar\FormToken::verify($request);
            $input = $request->array();
            await (new Hacklar\Accounts($db))->finish(
                $action,
                Hacklar\Accounts::email($input['email'] ?? null),
                $input['token'] ?? null,
                $input['password'] ?? null,
            );
            if ($request->isForm())
                return new \Illuminate\Http\Response(
                    '',
                    303,
                    dict['Location' => '/login', 'Cache-Control' => 'no-store'],
                );
            return \Illuminate\Http\Response::json(
                shape('message' => 'Password saved. You can now sign in.'),
            );
        });
    }
}

function registerAccountMail(
    Hacklar\JobQueue $queue,
    \Illuminate\Database\Connection $db,
): void {
    $queue->register('account.email-change', async $payload ==> {
        $fields = \HH\Lib\Str\split($payload, "\n", 2);
        invariant(
            \HH\Lib\C\count($fields) === 2,
            'Malformed email change notice',
        );
        await sendAccountMail(
            $fields[0],
            'Confirm your email change',
            '/account/email/confirm',
            $fields[1],
        );
    });
    foreach (
        vec[Hacklar\AccountAction::VERIFY, Hacklar\AccountAction::RESET] as
            $action
    ) {
        $queue->register(
            'account.'.(string)$action,
            async $email ==> {
                $token =
                    await (new Hacklar\Accounts($db))->issue($action, $email);
                if ($token is null) return;
                $subject = $action === Hacklar\AccountAction::VERIFY
                    ? 'Verify your email address'
                    : 'Reset your password';
                await sendAccountMail(
                    $email,
                    $subject,
                    '/account/'.(string)$action,
                    $token,
                );
            },
        );
    }
}

async function sendAccountMail(
    string $email,
    string $subject,
    string $path,
    string $token,
): Awaitable<void> {
    await mailFactory()->mailer()
        ->send(accountMail($email, $subject, $path, $token));
}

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
