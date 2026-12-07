namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\{C, Dict, Str};
use type HH\Lib\Ref;

<<__EntryPoint>>
async function social_test(): Awaitable<void> {
    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        $http = new Hacklar\Testing\FakeHttpClient(
            $r ==> shape(
                'status' => 200,
                'body' => $r['method'] === 'POST'
                    ? '{"access_token":"fixture-access"}'
                    : '{"sub":"fixture-subject"}',
            ),
        );
        $login = new \Laravel\Auth\Social\SocialLogin($db, $http, shape(
            'name' => 'fixture',
            'client_id' => 'app',
            'secret' => 'test-secret',
            'redirect' => 'https://app.example/auth/fixture/callback',
            'authorize' => 'https://provider.example/authorize',
            'token' => 'https://provider.example/token',
            'profile' => 'https://provider.example/me',
            'scope' => 'profile',
            'subject' => 'sub',
            'principal' => async (
                \Laravel\Auth\Social\SocialProfile $profile,
            ) ==> {
                invariant(
                    ($profile['attributes']['sub'] ?? '') ===
                        'fixture-subject' &&
                        $profile['provider'] === 'fixture',
                    'Provider profile',
                );
                return 'fixture-user:'.$profile['id'];
            },
        ));
        $response =
            await $login->redirect(vec['email'], dict['prompt' => 'consent']);
        $url = $response->headers['Location'] ?? '';
        $query = dict[];
        foreach (Str\split(Str\split($url, '?', 2)[1], '&') as $pair) {
            list($key, $value) = Str\split($pair, '=', 2);
            $query[$key] = \urldecode($value);
        }
        invariant(
            ($query['scope'] ?? '') === 'profile email' &&
                ($query['prompt'] ?? '') === 'consent',
            'Additional scopes and provider options',
        );
        $query['code'] = 'fixture-code';
        $cookie = Str\split(
            Str\split($response->headers['Set-Cookie'] ?? '', ';', 2)[0],
            '=',
            2,
        );
        $request = new \Illuminate\Http\Request(
            'GET',
            '/auth/fixture/callback',
            '',
            dict[],
            dict[],
            $query,
        );
        try {
            await $login->callback($request);
            invariant_violation('Expected browser binding');
        } catch (Hacklar\HttpError $error) {
            invariant($error->status === 400, 'Missing state cookie');
        }
        $request->cookies[$cookie[0]] = $cookie[1];
        $session = await $login->callback($request);
        invariant(
            $session->status === 200 && C\count($http->sent()) === 2,
            'OAuth login',
        );
        $exchange = $http->sent()[0]['body'] ?? '';
        $verifier = '';
        foreach (Str\split($exchange, '&') as $pair) {
            list($key, $value) = Str\split($pair, '=', 2);
            if ($key === 'code_verifier') $verifier = $value;
        }
        $challenge = Str\trim_right(
            Str\replace(
                Str\replace(
                    \base64_encode(\hash('sha256', $verifier, true) as string),
                    '+',
                    '-',
                ),
                '/',
                '_',
            ),
            '=',
        );
        invariant(
            $challenge === ($query['code_challenge'] ?? null),
            'PKCE verifier matches authorization request',
        );
        try {
            await $login->callback($request);
            invariant_violation('Expected consumed state');
        } catch (Hacklar\HttpError $error) {
            invariant($error->status === 400, 'Replay rejected');
        }
        await google_verified_email_tests($db);
        await github_verified_email_tests($db);
        await microsoft_verified_email_tests($db);
        await custom_verified_email_tests($db);
    } finally {
        await $db->close();
    }
}

function social_email_fixture(
    string $name,
    (string, string, string, string, string) $endpoints,
): \Laravel\Auth\Social\OAuthProvider {
    return shape(
        'name' => $name,
        'client_id' => 'app',
        'secret' => 'test-secret',
        'redirect' => 'https://app.example/auth/'.$name.'/callback',
        'authorize' => $endpoints[0],
        'token' => $endpoints[1],
        'profile' => $endpoints[2],
        'scope' => $endpoints[3],
        'subject' => $endpoints[4],
    );
}

function select_fixture_principal(
    \Laravel\Auth\Social\SocialProfile $profile,
    ?string $verified,
): string {
    invariant(
        ($profile['verified_email'] ?? null) === $verified,
        'Only the provider-confirmed, normalized email reaches the mapper',
    );
    return $verified is null
        ? \Laravel\Auth\Social\SocialLogin::providerPrincipal(
            $profile['provider'],
            $profile['id'],
        )
        : 'linked:'.$verified;
}

async function assert_social_principal(
    \Illuminate\Database\Connection $db,
    \Laravel\Auth\Social\SocialLogin $login,
    string $expected,
): Awaitable<void> {
    $request = await social_callback_request($login);
    await assert_social_callback($db, $login, $request, $expected);
}

async function social_callback_request(
    \Laravel\Auth\Social\SocialLogin $login,
): Awaitable<\Illuminate\Http\Request> {
    $start = await $login->redirect();
    $location = $start->headers['Location'] ?? '';
    $query = dict['code' => 'fixture-code'];
    foreach (Str\split(Str\split($location, '?', 2)[1], '&') as $pair) {
        list($key, $value) = Str\split($pair, '=', 2);
        $query[$key] = \urldecode($value);
    }
    $cookie = Str\split(
        Str\split($start->headers['Set-Cookie'] ?? '', ';', 2)[0],
        '=',
        2,
    );
    $request = new \Illuminate\Http\Request(
        'GET',
        '/callback',
        '',
        dict[],
        dict[],
        $query,
    );
    $request->cookies[$cookie[0]] = $cookie[1];
    return $request;
}

async function assert_social_callback(
    \Illuminate\Database\Connection $db,
    \Laravel\Auth\Social\SocialLogin $login,
    \Illuminate\Http\Request $request,
    string $expected,
): Awaitable<void> {
    $response = await $login->callback($request);
    invariant(
        $response->status === 200,
        'Fixture completed the OAuth callback',
    );
    $session = Str\split(
        Str\split($response->headers['Set-Cookie'] ?? '', ';', 2)[0],
        '=',
        2,
    );
    $request->cookies[$session[0]] = $session[1];
    invariant(
        await (new Hacklar\BrowserAuth($db))->user($request) === $expected,
        'The browser session uses the selected identity',
    );
}

async function google_verified_email_tests(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $provider = social_email_fixture('google', tuple(
        'https://accounts.google.com/o/oauth2/v2/auth',
        'https://oauth2.googleapis.com/token',
        'https://openidconnect.googleapis.com/v1/userinfo',
        'openid profile',
        'sub',
    ));
    $provider['verified_email_source'] =
        \Laravel\Auth\Social\SocialEmailSource::GOOGLE;
    $fallback = \Laravel\Auth\Social\SocialLogin::providerPrincipal(
        'google',
        'google-subject',
    );
    foreach (
        vec[
            tuple(' Gmail@GMAIL.COM ', true, null, 'gmail@gmail.com'),
            tuple(
                'Member@Example.Org',
                true,
                'example.org',
                'member@example.org',
            ),
            tuple('External@Example.Org', true, null, null),
            tuple('fake@gmail.com', 'true', null, null),
            tuple('fake@gmail.com', false, null, null),
            tuple('fake@gmail.com', null, null, null),
            tuple('nonsense', true, 'example.org', null),
        ] as list($email, $verified, $hosted, $expected)
    ) {
        $attributes = dict['sub' => 'google-subject', 'email' => $email];
        if ($verified is nonnull) $attributes['email_verified'] = $verified;
        if ($hosted is nonnull) $attributes['hd'] = $hosted;
        $http = new Hacklar\Testing\FakeHttpClient(
            $request ==> shape(
                'status' => 200,
                'body' => $request['method'] === 'POST'
                    ? '{"access_token":"fixture-access"}'
                    : (\json_encode($attributes) as string),
            ),
        );
        $mapped = $provider;
        $mapped['principal'] = async (
            \Laravel\Auth\Social\SocialProfile $profile,
        ) ==> select_fixture_principal($profile, $expected);
        await assert_social_principal(
            $db,
            new \Laravel\Auth\Social\SocialLogin($db, $http, $mapped),
            $expected is null ? $fallback : 'linked:'.$expected,
        );
        invariant(
            C\count($http->sent()) === 2,
            'Google uses its authenticated profile',
        );
    }
}

async function github_verified_email_tests(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $provider = social_email_fixture('github', tuple(
        'https://github.com/login/oauth/authorize',
        'https://github.com/login/oauth/access_token',
        'https://api.github.com/user',
        'read:user',
        'id',
    ));
    $provider['verified_email_source'] =
        \Laravel\Auth\Social\SocialEmailSource::GITHUB;
    $fallback =
        \Laravel\Auth\Social\SocialLogin::providerPrincipal('github', '42');
    $primary =
        '[{"primary":false,"verified":true,"email":"secondary@example.org"},'.
        '{"primary":true,"verified":true,"email":" VERIFIED@EXAMPLE.ORG "}]';
    $unverified =
        '[{"primary":true,"verified":false,"email":"unverified@example.org"},'.
        '{"primary":false,"verified":true,"email":"secondary@example.org"}]';
    $ambiguous =
        '[{"primary":true,"verified":true,"email":"first@example.org"},'.
        '{"primary":true,"verified":true,"email":"second@example.org"}]';
    foreach (
        vec[
            tuple(
                'read:user,user:email',
                dict[],
                200,
                $primary,
                'verified@example.org',
                3,
            ),
            tuple(
                'read:user',
                dict['X-OAuth-Scopes' => vec['repo, user']],
                200,
                $primary,
                'verified@example.org',
                3,
            ),
            tuple('read:user,user:email:write', dict[], 200, $primary, null, 2),
            tuple('read:user user:email', dict[], 403, $primary, null, 3),
            tuple('user:email', dict[], 200, $unverified, null, 3),
            tuple('user:email', dict[], 200, $ambiguous, null, 3),
            tuple('user:email', dict[], 200, '{"unexpected":true}', null, 3),
            tuple(
                'user:email',
                dict[],
                200,
                '[{"primary":true,"verified":"true","email":"forged@example.org"}]',
                null,
                3,
            ),
        ] as list($scopes, $headers, $status, $addresses, $expected, $count)
    ) {
        $http = new Hacklar\Testing\FakeHttpClient($request ==> {
            if ($request['method'] === 'POST') {
                return shape(
                    'status' => 200,
                    'body' => \json_encode(dict[
                        'access_token' => 'fixture-access',
                        'scope' => $scopes,
                    ]) as string,
                );
            }
            if ($request['url'] === 'https://api.github.com/user') {
                invariant(
                    ($request['headers']['User-Agent'] ?? null) === 'Hacklar',
                    'The profile request identifies Hacklar',
                );
                return shape(
                    'status' => 200,
                    'body' =>
                        '{"id":42,"email":"public@example.org","email_verified":true}',
                    'headers' => $headers,
                );
            }
            invariant(
                $request['url'] === 'https://api.github.com/user/emails' &&
                    ($request['headers']['Authorization'] ?? null) ===
                        'Bearer fixture-access' &&
                    ($request['headers']['User-Agent'] ?? null) === 'Hacklar',
                'The email lookup identifies Hacklar and sends the same bearer token',
            );
            return shape('status' => $status, 'body' => $addresses);
        });
        $mapped = $provider;
        $mapped['principal'] = async (
            \Laravel\Auth\Social\SocialProfile $profile,
        ) ==> select_fixture_principal($profile, $expected);
        await assert_social_principal(
            $db,
            new \Laravel\Auth\Social\SocialLogin($db, $http, $mapped),
            $expected is null ? $fallback : 'linked:'.$expected,
        );
        invariant(
            C\count($http->sent()) === $count,
            'Check exact email grant and lookup',
        );
    }
    $default = new Hacklar\Testing\FakeHttpClient(
        $request ==> shape(
            'status' => 200,
            'body' => $request['method'] === 'POST'
                ? '{"access_token":"fixture-access","scope":"user:email"}'
                : '{"id":42,"email":"public@example.org"}',
        ),
    );
    await assert_social_principal(
        $db,
        new \Laravel\Auth\Social\SocialLogin($db, $default, $provider),
        'oauth:github:'.(\hash('sha256', '42') as string),
    );
    invariant(
        C\count($default->sent()) === 2,
        'Default subject sign-in has no extra email lookup or implicit link',
    );
}

function microsoft_fixture_segment(dict<string, mixed> $data): string {
    return Str\trim_right(
        Str\replace(
            Str\replace(
                \base64_encode(\json_encode($data) as string),
                '+',
                '-',
            ),
            '/',
            '_',
        ),
        '=',
    );
}

async function microsoft_verified_email_tests(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $personal = '9188040d-6c67-4c5b-b112-36a304b66dad';
    $organization = '50123060-e802-462a-8879-3d93dbec975c';
    $fallback = \Laravel\Auth\Social\SocialLogin::providerPrincipal(
        'microsoft',
        'subject',
    );
    $now = \time();
    $cases = vec[
        tuple(
            'common',
            $personal,
            dict[],
            'RS256',
            'subject',
            'microsoft@example.org',
            false,
        ),
        tuple(
            'consumers',
            $personal,
            dict[],
            'RS256',
            'subject',
            'microsoft@example.org',
            false,
        ),
        tuple(
            $organization,
            $organization,
            dict['xms_edov' => true],
            'RS256',
            'subject',
            'microsoft@example.org',
            false,
        ),
        tuple(
            'organizations',
            $organization,
            dict['xms_edov' => '1'],
            'RS256',
            'subject',
            'microsoft@example.org',
            false,
        ),
        tuple('common', $organization, dict[], 'RS256', 'subject', null, false),
        tuple(
            'common',
            $organization,
            dict['xms_edov' => 'false'],
            'RS256',
            'subject',
            null,
            false,
        ),
        tuple(
            'common',
            $personal,
            dict['email' => null],
            'RS256',
            'subject',
            null,
            false,
        ),
        tuple(
            'common',
            $organization,
            dict['aud' => 'wrong-client'],
            'RS256',
            'subject',
            null,
            true,
        ),
        tuple(
            'common',
            $organization,
            dict['iss' => 'https://wrong.example/v2.0'],
            'RS256',
            'subject',
            null,
            true,
        ),
        tuple('common', 'fake-tenant', dict[], 'RS256', 'subject', null, true),
        tuple(
            'organizations',
            $personal,
            dict[],
            'RS256',
            'subject',
            null,
            true,
        ),
        tuple(
            'consumers',
            $organization,
            dict[],
            'RS256',
            'subject',
            null,
            true,
        ),
        tuple($organization, $personal, dict[], 'RS256', 'subject', null, true),
        tuple(
            'common',
            $organization,
            dict['exp' => $now - 60],
            'RS256',
            'subject',
            null,
            true,
        ),
        tuple(
            'common',
            $organization,
            dict['nbf' => $now + 600],
            'RS256',
            'subject',
            null,
            true,
        ),
        tuple(
            'common',
            $organization,
            dict['nonce' => 'another-login'],
            'RS256',
            'subject',
            null,
            true,
        ),
        tuple('common', $organization, dict[], 'none', 'subject', null, true),
        tuple(
            'common',
            $personal,
            dict[],
            'RS256',
            'other-subject',
            null,
            true,
        ),
    ];
    foreach (
        $cases as list(
            $endpoint,
            $tenant,
            $overrides,
            $alg,
            $userinfo,
            $email,
            $rejected,
        )
    ) {
        $base = 'https://login.microsoftonline.com/'.$endpoint.'/oauth2/v2.0/';
        $provider = social_email_fixture('microsoft', tuple(
            $base.'authorize',
            $base.'token',
            'https://graph.microsoft.com/oidc/userinfo',
            'profile',
            'sub',
        ));
        $provider['verified_email_source'] =
            \Laravel\Auth\Social\SocialEmailSource::MICROSOFT;
        $provider['principal'] = async (
            \Laravel\Auth\Social\SocialProfile $profile,
        ) ==> select_fixture_principal($profile, $email);
        $nonce = new Ref('');
        $http = new Hacklar\Testing\FakeHttpClient($request ==> {
            if ($request['method'] === 'POST') {
                invariant(
                    $request['url'] === $base.'token',
                    'Use the configured Microsoft exchange',
                );
                $claims = Dict\merge(
                    dict[
                        'iss' => 'https://login.microsoftonline.com/'.
                            $tenant.
                            '/v2.0',
                        'aud' => 'app',
                        'tid' => $tenant,
                        'sub' => 'subject',
                        'nonce' => $nonce->value,
                        'email' => ' Microsoft@Example.Org ',
                        'iat' => $now - 30,
                        'nbf' => $now - 30,
                        'exp' => $now + 600,
                    ],
                    $overrides,
                );
                $id = microsoft_fixture_segment(dict['alg' => $alg]).
                    '.'.
                    microsoft_fixture_segment($claims).
                    '.signature';
                return shape(
                    'status' => 200,
                    'body' => \json_encode(dict[
                        'access_token' => 'fixture-access',
                        'id_token' => $id,
                    ]) as string,
                );
            }
            invariant(
                $request['url'] ===
                    'https://graph.microsoft.com/oidc/userinfo' &&
                    ($request['headers']['Authorization'] ?? null) ===
                        'Bearer fixture-access',
                'Bind UserInfo to the exchanged access token',
            );
            return shape(
                'status' => 200,
                'body' => \json_encode(dict[
                    'sub' => $userinfo,
                    'email' => 'raw@example.org',
                    'xms_edov' => true,
                ]) as string,
            );
        });
        $login = new \Laravel\Auth\Social\SocialLogin($db, $http, $provider);
        $request = await social_callback_request($login);
        $nonce->value = ($request->query('nonce') |> $$ is string ? $$ : '');
        $scopes = Str\split(
            ($request->query('scope') |> $$ is string ? $$ : ''),
            ' ',
        );
        invariant(
            Str\length($nonce->value) === 64 &&
                $nonce->value !== ($request->query['state'] ?? '') &&
                C\contains($scopes, 'openid') &&
                C\contains($scopes, 'email'),
            'Request an ID token with a login-bound nonce and email scope',
        );
        // Query parameters named by the browser cannot replace the token exchange.
        $request->query['id_token'] = 'untrusted';
        if (!$rejected) {
            await assert_social_callback(
                $db,
                $login,
                $request,
                $email is null ? $fallback : 'linked:'.$email,
            );
            invariant(
                C\count($http->sent()) === 2,
                'Use the exchanged token and UserInfo',
            );
            continue;
        }
        try {
            await $login->callback($request);
            invariant_violation(
                'Expected Microsoft identity validation to fail',
            );
        } catch (Hacklar\HttpError $error) {
            invariant(
                $error->status === 401,
                'Reject the invalid Microsoft identity',
            );
            invariant(
                C\count($http->sent()) === ($userinfo === 'subject' ? 1 : 2),
                'Reject a bad ID token before trusting UserInfo',
            );
        }
    }
}

async function custom_verified_email_tests(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $microsoft = social_email_fixture('microsoft', tuple(
        'https://login.microsoftonline.com/common/oauth2/v2.0/authorize',
        'https://login.microsoftonline.com/common/oauth2/v2.0/token',
        'https://graph.microsoft.com/oidc/userinfo',
        'openid profile',
        'sub',
    ));
    $microsoft['principal'] = async (
        \Laravel\Auth\Social\SocialProfile $profile,
    ) ==> select_fixture_principal($profile, null);
    $http = new Hacklar\Testing\FakeHttpClient(
        $request ==> shape(
            'status' => 200,
            'body' => $request['method'] === 'POST'
                ? '{"access_token":"fixture-access"}'
                : '{"sub":"subject","email":"raw@example.org","email_verified":true,"xms_edov":true}',
        ),
    );
    await assert_social_principal(
        $db,
        new \Laravel\Auth\Social\SocialLogin($db, $http, $microsoft),
        \Laravel\Auth\Social\SocialLogin::providerPrincipal(
            'microsoft',
            'subject',
        ),
    );
    $custom = social_email_fixture('custom', tuple(
        'https://provider.example/authorize',
        'https://provider.example/token',
        'https://provider.example/me',
        'profile',
        'sub',
    ));
    $custom['verified_email'] = (
        \Laravel\Auth\Social\SocialProfile $profile,
    ) ==> {
        $contact = $profile['attributes']['contact'] ?? null;
        return ($profile['attributes']['contact_confirmed'] ?? null) === true &&
            $contact is string
            ? $contact
            : null;
    };
    $custom['principal'] = async (
        \Laravel\Auth\Social\SocialProfile $profile,
    ) ==> select_fixture_principal($profile, 'custom@example.org');
    $custom_http = new Hacklar\Testing\FakeHttpClient(
        $request ==> shape(
            'status' => 200,
            'body' => $request['method'] === 'POST'
                ? '{"access_token":"fixture-access"}'
                : '{"sub":"subject","contact":" CUSTOM@EXAMPLE.ORG ","contact_confirmed":true}',
        ),
    );
    await assert_social_principal(
        $db,
        new \Laravel\Auth\Social\SocialLogin($db, $custom_http, $custom),
        'linked:custom@example.org',
    );

    $wrong = $custom;
    \HH\Shapes::removeKey(inout $wrong, 'verified_email');
    $wrong['verified_email_source'] =
        \Laravel\Auth\Social\SocialEmailSource::GITHUB;
    try {
        new \Laravel\Auth\Social\SocialLogin($db, $custom_http, $wrong);
        invariant_violation(
            'Untrusted endpoint used a built-in verified email source',
        );
    } catch (\HH\InvariantException $error) {
        invariant(
            Str\contains(
                $error->getMessage(),
                'Expected GitHub OAuth endpoints',
            ),
            'Reject built-in verification on arbitrary provider endpoints',
        );
    }
}
