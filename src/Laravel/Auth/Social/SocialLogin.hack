namespace Laravel\Auth\Social;

use namespace HH\Lib\{C, Regex, SecureRandom, Str};
type SocialProfile = shape(
    'provider' => string,
    'id' => string,
    'attributes' => dict<arraykey, mixed>,
    ?'verified_email' => string,
);

type OAuthProvider = shape(
    ?'principal' => (function(
        \Laravel\Auth\Social\SocialProfile,
    ): Awaitable<string>),
    ?'verified_email_source' => \Laravel\Auth\Social\SocialEmailSource,
    ?'verified_email' => (function(
        \Laravel\Auth\Social\SocialProfile,
    ): ?string),
    'name' => string,
    'client_id' => string,
    'secret' => string,
    'redirect' => string,
    'authorize' => string,
    'token' => string,
    'profile' => string,
    'scope' => string,
    'subject' => string,
);

final class SocialLogin {
    const string MICROSOFT_ISSUER = 'https://login.microsoftonline.com/';
    const string MICROSOFT_CONSUMERS = '9188040d-6c67-4c5b-b112-36a304b66dad';

    private ?string $microsoftTenant = null;

    public function __construct(
        private \Illuminate\Database\Connection $db,
        private \Hacklar\HttpClient $http,
        private \Laravel\Auth\Social\OAuthProvider $provider,
    ) {
        invariant(
            Regex\matches($provider['name'], re'/^[a-z0-9_-]+$/D'),
            'Invalid provider name',
        );
        foreach (
            vec[
                $provider['authorize'],
                $provider['token'],
                $provider['profile'],
            ] as $endpoint
        )
            invariant(
                Str\starts_with($endpoint, 'https://'),
                'OAuth provider endpoints require HTTPS',
            );
        $source = $provider['verified_email_source'] ?? null;
        invariant(
            $source is null || ($provider['verified_email'] ?? null) is null,
            'Select one verified email source',
        );
        if ($source === \Laravel\Auth\Social\SocialEmailSource::GOOGLE) {
            invariant(
                $provider['authorize'] ===
                    'https://accounts.google.com/o/oauth2/v2/auth' &&
                    $provider['token'] ===
                        'https://oauth2.googleapis.com/token' &&
                    $provider['profile'] ===
                        'https://openidconnect.googleapis.com/v1/userinfo' &&
                    $provider['subject'] === 'sub',
                'Expected Google OpenID Connect endpoints for verified email',
            );
        } else if ($source === \Laravel\Auth\Social\SocialEmailSource::GITHUB) {
            invariant(
                $provider['authorize'] ===
                    'https://github.com/login/oauth/authorize' &&
                    $provider['token'] ===
                        'https://github.com/login/oauth/access_token' &&
                    $provider['profile'] === 'https://api.github.com/user' &&
                    $provider['subject'] === 'id',
                'Expected GitHub OAuth endpoints for verified email',
            );
        } else if (
            $source === \Laravel\Auth\Social\SocialEmailSource::MICROSOFT
        ) {
            $this->microsoftTenant = self::microsoftTenant($provider);
        }
    }

    private static function microsoftTenant(
        \Laravel\Auth\Social\OAuthProvider $provider,
    ): string {
        $tenant = Str\strip_suffix(
            Str\strip_prefix($provider['token'], self::MICROSOFT_ISSUER),
            '/oauth2/v2.0/token',
        );
        $base = self::MICROSOFT_ISSUER.$tenant.'/oauth2/v2.0/';
        invariant(
            (
                C\contains(
                    keyset['common', 'organizations', 'consumers'],
                    $tenant,
                ) ||
                self::isTenantId($tenant)
            ) &&
                $provider['authorize'] === $base.'authorize' &&
                $provider['token'] === $base.'token' &&
                $provider['profile'] ===
                    'https://graph.microsoft.com/oidc/userinfo' &&
                $provider['subject'] === 'sub',
            'Expected matching Microsoft v2 OpenID Connect endpoints for verified email',
        );
        return Str\lowercase($tenant);
    }

    private static function isTenantId(string $tenant): bool {
        return Regex\matches(
            $tenant,
            re'/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/iD',
        );
    }

    private static function microsoftNonce(
        string $state,
        string $verifier,
    ): string {
        return \hash('sha256', "lara-oauth-microsoft\0".$state."\0".$verifier)
            as string;
    }

    public static function providerPrincipal(
        string $provider,
        string $subject,
    ): string {
        invariant(
            Regex\matches($provider, re'/^[a-z0-9_-]+$/D') && $subject !== '',
            'Invalid provider identity',
        );
        // The provider pair occupies a namespace separate from local emails.
        return 'oauth:'.$provider.':'.(\hash('sha256', $subject) as string);
    }

    private function binding(string $state, string $cookie): string {
        return \hash(
            'sha256',
            $this->provider['name'].
            "\0".
            $this->provider['client_id'].
            "\0".
            $state.
            "\0".
            $cookie,
        ) as string;
    }
    private function cookieName(): string {
        return '__Host-lara-oauth-'.$this->provider['name'];
    }
    public async function redirect(
        vec<string> $scopes = vec[],
        dict<string, string> $options = dict[],
    ): Awaitable<\Illuminate\Http\Response> {
        $requested = keyset(Str\split($this->provider['scope'], ' '));
        foreach ($scopes as $scope) {
            invariant(
                Regex\matches($scope, re'/^[!-~]+$/D'),
                'Invalid OAuth scope',
            );
            $requested[] = $scope;
        }
        foreach ($options as $key => $_)
            invariant(
                Regex\matches($key, re'/^[a-zA-Z][a-zA-Z0-9_]*$/D') &&
                    ($this->microsoftTenant is null || $key !== 'nonce') &&
                    !C\contains(
                        keyset[
                            'response_type',
                            'client_id',
                            'redirect_uri',
                            'scope',
                            'state',
                            'code_challenge',
                            'code_challenge_method',
                            'client_secret',
                        ],
                        $key,
                    ),
                'Reserved or invalid OAuth parameter',
            );
        $state = SecureRandom\string(64, '0123456789abcdef');
        $cookie = SecureRandom\string(64, '0123456789abcdef');
        $verifier = SecureRandom\string(64, '0123456789abcdef');
        if ($this->microsoftTenant is nonnull) {
            $requested[] = 'openid';
            $requested[] = 'email';
            $options['nonce'] = self::microsoftNonce($state, $verifier);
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
        await \Hacklar\Writes::insert(
            $this->db,
            'lara_oauth_states',
            vec[dict[
                'id' => $this->binding($state, $cookie),
                'verifier' => $verifier,
                'expires' => \time() + 600,
            ]],
        );
        $url = $this->provider['authorize'].
            '?'.
            \http_build_query(\HH\Lib\Dict\merge($options, dict[
                'response_type' => 'code',
                'client_id' => $this->provider['client_id'],
                'redirect_uri' => $this->provider['redirect'],
                'scope' => Str\join($requested, ' '),
                'state' => $state,
                'code_challenge' => $challenge,
                'code_challenge_method' => 'S256',
            ]));
        return new \Illuminate\Http\RedirectResponse($url, 302, dict[
            'Cache-Control' => 'no-store',
            'Set-Cookie' => $this->cookieName().
                '='.
                $cookie.
                '; Path=/; Max-Age=600; HttpOnly; Secure; SameSite=Lax',
        ]);
    }
    private static function object(string $body): dict<arraykey, mixed> {
        $decoded = self::decodeJson($body);
        if (!($decoded is dict<_, _>))
            throw new \Hacklar\HttpError(
                502,
                'Invalid identity provider response',
            );
        return $decoded;
    }

    private static function decodeJson(string $body): mixed {
        return \json_decode($body, true, 512, \JSON_FB_HACK_ARRAYS);
    }

    // The trimmed, lowercased address, or null when it is not one.
    private static function normalizedEmail(mixed $email): ?string {
        if (!($email is string)) return null;
        $email = \HH\Lib\Str\lowercase(\HH\Lib\Str\trim($email));
        if (
            \HH\Lib\Str\length($email) > 254 ||
            \filter_var($email, \FILTER_VALIDATE_EMAIL) === false
        ) return null;
        return $email;
    }

    private static function microsoftJwtPart(string $encoded): mixed {
        $json = \base64_decode(
            Str\replace(Str\replace($encoded, '-', '+'), '_', '/'),
            true,
        );
        return $json is string ? self::decodeJson($json) : null;
    }

    private function microsoftIdentity(
        string $configuredTenant,
        mixed $token,
        string $nonce,
    ): shape('subject' => string, 'email' => ?string) {
        $invalid = new \Hacklar\HttpError(
            401,
            'Identity provider returned an invalid ID token',
        );
        // OIDC Core 3.1.3.7 permits TLS validation for this direct token exchange.
        // Only the matching Microsoft HTTPS endpoint above can supply this token.
        if (
            !($token is string) ||
            !Regex\matches(
                $token,
                re'/^[a-z0-9_-]+\.[a-z0-9_-]+\.[a-z0-9_-]+$/iD',
            )
        )
            throw $invalid;
        list($headerPart, $claimsPart, $_) = Str\split($token, '.', 3);
        $header = self::microsoftJwtPart($headerPart);
        $claims = self::microsoftJwtPart($claimsPart);
        if (
            !($header is dict<_, _>) ||
            ($header['alg'] ?? null) !== 'RS256' ||
            !($claims is dict<_, _>)
        )
            throw $invalid;

        $tenant = $claims['tid'] ?? null;
        $subject = $claims['sub'] ?? null;
        $expires = $claims['exp'] ?? null;
        $issued = $claims['iat'] ?? null;
        $starts = C\contains_key($claims, 'nbf') ? $claims['nbf'] : $issued;
        $client = $this->provider['client_id'];
        $now = \time();
        if (
            !($tenant is string) ||
            !self::isTenantId($tenant) ||
            !($subject is string) ||
            $subject === '' ||
            !($expires is int) ||
            $expires <= $now ||
            !($issued is int) ||
            $issued > $now ||
            !($starts is int) ||
            $starts > $now ||
            ($claims['aud'] ?? null) !== $client ||
            (C\contains_key($claims, 'azp') && $claims['azp'] !== $client) ||
            ($claims['nonce'] ?? null) !== $nonce
        )
            throw $invalid;

        $tenant = Str\lowercase($tenant);
        $consumer = $tenant === self::MICROSOFT_CONSUMERS;
        if (
            ($claims['iss'] ?? null) !==
                self::MICROSOFT_ISSUER.$tenant.'/v2.0' ||
            !(
                $configuredTenant === 'common' ||
                ($configuredTenant === 'consumers' && $consumer) ||
                ($configuredTenant === 'organizations' && !$consumer) ||
                $configuredTenant === $tenant
            )
        )
            throw $invalid;

        $verified = $claims['xms_edov'] ?? null;
        $email = $consumer ||
            $verified === true ||
            $verified === 'true' ||
            $verified === '1'
            ? self::normalizedEmail($claims['email'] ?? null)
            : null;
        return shape('subject' => $subject, 'email' => $email);
    }

    private static function googleEmail(dict<arraykey, mixed> $data): ?string {
        if (($data['email_verified'] ?? null) !== true) return null;
        $email = self::normalizedEmail($data['email'] ?? null);
        if ($email is null) return null;
        // A verified third-party address may have changed owners since sign-up.
        $hosted = $data['hd'] ?? null;
        return Str\ends_with($email, '@gmail.com') ||
            ($hosted is string && Str\trim($hosted) !== '')
            ? $email
            : null;
    }

    private static function githubEmailScope(mixed $scopes): bool {
        return $scopes is string &&
            Regex\matches(
                $scopes,
                re'/(?:^|[,\s])(?:user:email|user)(?:$|[,\s])/D',
            );
    }

    private static function githubEmailGranted(
        mixed $scopes,
        dict<string, vec<string>> $headers,
    ): bool {
        if (self::githubEmailScope($scopes)) return true;
        foreach ($headers as $name => $values) {
            if (Str\lowercase($name) !== 'x-oauth-scopes') continue;
            foreach ($values as $value)
                if (self::githubEmailScope($value)) return true;
        }
        return false;
    }

    private async function githubEmail(
        string $token,
        mixed $scopes,
        dict<string, vec<string>> $profileHeaders,
    ): Awaitable<?string> {
        if (!self::githubEmailGranted($scopes, $profileHeaders)) return null;
        try {
            $reply = await $this->http->request(
                'GET',
                'https://api.github.com/user/emails',
                dict[
                    'Authorization' => 'Bearer '.$token,
                    'Accept' => 'application/vnd.github+json',
                    'User-Agent' => 'Hacklar',
                ],
                null,
            );
        } catch (\Illuminate\Http\Client\ConnectionException $_) {
            return null;
        }
        if ($reply['status'] !== 200) return null;
        $addresses = self::decodeJson($reply['body']);
        if (!($addresses is vec<_>)) return null;
        $email = null;
        $primary = false;
        foreach ($addresses as $address) {
            if (
                !($address is dict<_, _>) ||
                ($address['primary'] ?? null) !== true
            )
                continue;
            if ($primary) return null;
            $primary = true;
            if (($address['verified'] ?? null) === true)
                $email = self::normalizedEmail($address['email'] ?? null);
        }
        return $email;
    }

    private async function verifiedEmail(
        \Laravel\Auth\Social\SocialProfile $profile,
        string $token,
        mixed $scopes,
        dict<string, vec<string>> $headers,
    ): Awaitable<?string> {
        $verify = $this->provider['verified_email'] ?? null;
        if ($verify is nonnull) return self::normalizedEmail($verify($profile));
        $source = $this->provider['verified_email_source'] ?? null;
        if ($source === \Laravel\Auth\Social\SocialEmailSource::GOOGLE)
            return self::googleEmail($profile['attributes']);
        if ($source === \Laravel\Auth\Social\SocialEmailSource::GITHUB)
            return await $this->githubEmail($token, $scopes, $headers);
        return null;
    }

    public async function callback(
        \Illuminate\Http\Request $request,
    ): Awaitable<\Illuminate\Http\Response> {
        $cookie = $request->cookies[$this->cookieName()] ?? '';
        $state = ($request->query('state') |> $$ is string ? $$ : '');
        $code = ($request->query('code') |> $$ is string ? $$ : '');
        if (Str\length($cookie) !== 64 || Str\length($state) !== 64)
            throw new \Hacklar\HttpError(400, 'Invalid sign-in callback');
        $id = $this->binding($state, $cookie);
        $verifier = await $this->db->transaction(
            async $tx ==> {
                $select = \Hacklar\Sql::raw(
                    'SELECT verifier FROM lara_oauth_states WHERE id = ',
                )
                    ->then(\Hacklar\Sql::value($id))
                    ->then(\Hacklar\Sql::raw(' AND expires > '))
                    ->then(\Hacklar\Sql::value(\time()));
                $result = await $tx->execute(
                    $tx->dialect() === \Hacklar\Dialect::MYSQL
                        ? $select->then(\Hacklar\Sql::raw(' FOR UPDATE'))
                        : $select,
                );
                $value = $result['rows'][0]['verifier'] ?? null;
                if (!($value is string))
                    throw new \Hacklar\HttpError(
                        400,
                        'Invalid or expired sign-in state',
                    );
                await $tx->execute(
                    \Hacklar\Sql::raw(
                        'DELETE FROM lara_oauth_states WHERE id = ',
                    )
                        ->then(\Hacklar\Sql::value($id)),
                );
                return $value;
            },
            1,
            $this->db->dialect() === \Hacklar\Dialect::SQLITE,
        );
        if (($request->query['error'] ?? '') === 'access_denied')
            throw new \Hacklar\HttpError(403, 'Sign-in was declined');
        if ($code === '')
            throw new \Hacklar\HttpError(400, 'Missing authorization code');
        $exchange = await $this->http->request(
            'POST',
            $this->provider['token'],
            dict[
                'Content-Type' => 'application/x-www-form-urlencoded',
                'Accept' => 'application/json',
            ],
            \http_build_query(dict[
                'grant_type' => 'authorization_code',
                'code' => $code,
                'code_verifier' => $verifier,
                'redirect_uri' => $this->provider['redirect'],
                'client_id' => $this->provider['client_id'],
                'client_secret' => $this->provider['secret'],
            ]),
        );
        if ($exchange['status'] !== 200)
            throw new \Hacklar\HttpError(
                401,
                'Identity provider rejected sign-in',
            );
        $grant = self::object($exchange['body']);
        $token = $grant['access_token'] ?? null;
        if (!($token is string) || $token === '')
            throw new \Hacklar\HttpError(
                401,
                'Identity provider rejected sign-in',
            );
        $tenant = $this->microsoftTenant;
        $microsoft = $tenant is null
            ? null
            : $this->microsoftIdentity(
                $tenant,
                $grant['id_token'] ?? null,
                self::microsoftNonce($state, $verifier),
            );
        $profile = await $this->http->request(
            'GET',
            $this->provider['profile'],
            dict[
                'Authorization' => 'Bearer '.$token,
                'Accept' => 'application/json',
                'User-Agent' => 'Hacklar',
            ],
            null,
        );
        if ($profile['status'] !== 200)
            throw new \Hacklar\HttpError(
                401,
                'Identity provider rejected sign-in',
            );
        $attributes = self::object($profile['body']);
        $subject = $attributes[$this->provider['subject']] ?? null;
        if ($microsoft is nonnull && $subject !== $microsoft['subject'])
            throw new \Hacklar\HttpError(
                401,
                'Identity provider returned mismatched subjects',
            );
        if (!($subject is arraykey) || (string)$subject === '')
            throw new \Hacklar\HttpError(
                502,
                'Missing identity provider subject',
            );
        $identity =
            self::providerPrincipal($this->provider['name'], (string)$subject);
        $map = $this->provider['principal'] ?? null;
        if ($map is nonnull) {
            $social = shape(
                'provider' => $this->provider['name'],
                'id' => (string)$subject,
                'attributes' => $attributes,
            );
            $email = $microsoft['email'] ?? null;
            if ($microsoft is null)
                $email = await $this->verifiedEmail(
                    $social,
                    $token,
                    $grant['scope'] ?? null,
                    $profile['headers'] ?? dict[],
                );
            if ($email is nonnull) $social['verified_email'] = $email;
            $identity = await $map($social);
            invariant($identity !== '', 'Expected a social login principal');
        }
        $auth = new \Hacklar\BrowserAuth($this->db);
        $response = await $auth->login($request, $identity);
        $response->withoutCookie($this->cookieName());
        if (
            $request->prefers(vec['application/json', 'text/html']) ===
                'text/html'
        ) {
            $response->status = 303;
            $response->body = '';
            $response->headers['Location'] = $auth->intended($request, '/me');
        }
        return $response;
    }
}
