namespace Hacklar;

use namespace HH\Lib\{C, File, Regex, Str};
type AwsCredentials = shape(
    'access_key' => string,
    'secret' => string,
    'token' => string,
    ?'expires' => int,
);

final class AwsCredentialChain {
    // The runtime exposes INI_SCANNER_RAW, which is absent from Hack's HHI.
    const int RAW_INI = 1;

    private ?\Hacklar\AwsCredentials $cached = null;
    private int $refreshAt = 0;
    private ?Awaitable<\Hacklar\AwsCredentials> $pending = null;

    public function __construct(
        private \Hacklar\HttpClient $metadata,
        private \Hacklar\HttpClient $sts,
        private \Hacklar\ProcessRunner $processes,
        private \Hacklar\Clock $clock,
        private (function(string, string): string) $setting,
    ) {}

    public static function configured(): \Hacklar\AwsCredentialChain {
        return new \Hacklar\AwsCredentialChain(
            new \Hacklar\CurlClient(null, 2, null, true),
            new \Hacklar\CurlClient(null, 10),
            new \Illuminate\Process\Factory(),
            new \Hacklar\Clock(),
            \Illuminate\Support\Env::get<>,
        );
    }

    public static function region(
        (function(string, string): string) $setting,
    ): string {
        $region = $setting('AWS_REGION', '');
        if ($region === '') $region = $setting('AWS_DEFAULT_REGION', '');
        if ($region === '') {
            list($_, $config) = self::profile($setting);
            $region = $config['region'] ?? 'us-east-1';
        }
        invariant(
            Regex\matches($region, re'/^[a-z0-9-]+$/D'),
            'Invalid AWS region',
        );
        return $region;
    }

    public static async function forSigning(
        \Hacklar\AwsSigning $signing,
    ): Awaitable<\Hacklar\AwsCredentials> {
        $chain = $signing['credentials'] ?? null;
        if ($chain is nonnull) return await $chain->credentials();
        return self::keys(
            $signing['access_key'] ?? '',
            $signing['secret'] ?? '',
            $signing['token'] ?? '',
            null,
        );
    }

    public async function credentials(): Awaitable<\Hacklar\AwsCredentials> {
        $cached = $this->cached;
        if ($cached is nonnull && $this->clock->timestamp() < $this->refreshAt)
            return $cached;
        $this->pending ??= $this->refresh();
        return await $this->pending;
    }

    private async function refresh(): Awaitable<\Hacklar\AwsCredentials> {
        // Let the caller store this awaitable before discovering a synchronous source.
        await \HH\RescheduleWaitHandle::create(
            \HH\RescheduleWaitHandle::QUEUE_DEFAULT,
            0,
        );
        try {
            $credentials = await $this->load();
            $expires = $credentials['expires'] ?? null;
            $now = $this->clock->timestamp();
            invariant(
                $expires is null || $expires > $now,
                'AWS credentials have expired',
            );
            $this->cached = $credentials;
            $this->refreshAt = $expires is null
                ? \PHP_INT_MAX
                : \HH\Lib\Math\maxva($now + 1, $expires - 60);
            return $credentials;
        } catch (\Exception $error) {
            return $this->fallback($error);
        } finally {
            $this->pending = null;
        }
    }

    private function fallback(\Exception $error): \Hacklar\AwsCredentials {
        $cached = $this->cached;
        $now = $this->clock->timestamp();
        if ($cached is null) throw $error;
        $expires = $cached['expires'] ?? null;
        if ($expires is null || $expires <= $now) throw $error;
        $this->refreshAt = \HH\Lib\Math\minva($now + 5, $expires);
        return $cached;
    }

    private async function load(): Awaitable<\Hacklar\AwsCredentials> {
        $setting = $this->setting;
        $key = $setting('AWS_ACCESS_KEY_ID', '');
        $secret = $setting('AWS_SECRET_ACCESS_KEY', '');
        $token =
            $setting('AWS_SESSION_TOKEN', $setting('AWS_SECURITY_TOKEN', ''));
        if ($key !== '' || $secret !== '' || $token !== '')
            return self::keys(
                $key,
                $secret,
                $token,
                self::expiration($setting('AWS_CREDENTIAL_EXPIRATION', '')),
            );

        $webToken = $setting('AWS_WEB_IDENTITY_TOKEN_FILE', '');
        $role = $setting('AWS_ROLE_ARN', '');
        if ($webToken !== '' || $role !== '')
            return await $this->webIdentity(
                $webToken,
                $role,
                $setting('AWS_ROLE_SESSION_NAME', 'larahack'),
            );

        list($profile, $config) = self::profile($setting);
        if (
            C\contains_key($config, 'aws_access_key_id') ||
            C\contains_key($config, 'aws_secret_access_key')
        )
            return self::keys(
                $config['aws_access_key_id'] ?? '',
                $config['aws_secret_access_key'] ?? '',
                $config['aws_session_token'] ??
                    $config['aws_security_token'] ??
                    '',
                self::expiration($config['expiration'] ?? ''),
            );
        if (C\contains_key($config, 'web_identity_token_file'))
            return await $this->webIdentity(
                $config['web_identity_token_file'],
                $config['role_arn'] ?? '',
                $config['role_session_name'] ?? 'larahack',
            );
        foreach (
            vec['sso_start_url', 'sso_session', 'role_arn'] as $delegated
        ) {
            if (C\contains_key($config, $delegated))
                return await $this->processCredentials(
                    vec[
                        'aws',
                        'configure',
                        'export-credentials',
                        '--format',
                        'process',
                        '--profile='.$profile,
                    ],
                );
        }
        $command = $config['credential_process'] ?? null;
        if ($command is nonnull)
            return await $this->processCredentials(
                self::processArguments($command),
            );

        $relative = $setting('AWS_CONTAINER_CREDENTIALS_RELATIVE_URI', '');
        $full = $setting('AWS_CONTAINER_CREDENTIALS_FULL_URI', '');
        if ($relative !== '' || $full !== '')
            return await $this->container($relative, $full);
        if (
            Str\lowercase($setting('AWS_EC2_METADATA_DISABLED', 'false')) !==
                'true'
        )
            return await $this->instance();
        throw new \RuntimeException('No AWS credentials were found');
    }

    private async function processCredentials(
        vec<string> $arguments,
    ): Awaitable<\Hacklar\AwsCredentials> {
        $result = await $this->processes->run(
            $arguments,
            shape(
                'timeout_ms' => 30000,
                'env' =>
                    dict['AWS_PAGER' => '', 'AWS_CLI_AUTO_PROMPT' => 'off'],
            ),
        );
        invariant(
            $result['code'] === 0 && !$result['timed_out'],
            'AWS credential process failed',
        );
        $response = self::json($result['stdout']);
        invariant(
            ($response['Version'] ?? null) === 1,
            'Unsupported AWS credential process version',
        );
        return self::document($response, false);
    }

    // AWS profile commands are argument vectors with double-quoted values.
    private static function processArguments(string $command): vec<string> {
        $args = vec[];
        $current = '';
        $quoted = false;
        $started = false;
        for ($index = 0; $index < Str\length($command); $index++) {
            $character = $command[$index];
            if ($character === '"') {
                $quoted = !$quoted;
                $started = true;
            } else if (
                !$quoted && ($character === ' ' || $character === "\t")
            ) {
                if ($started) $args[] = $current;
                $current = '';
                $started = false;
            } else {
                $current .= $character;
                $started = true;
            }
        }
        if ($started) $args[] = $current;
        invariant(
            !$quoted && !C\is_empty($args) && $args[0] !== '',
            'Invalid credential_process command',
        );
        return $args;
    }

    private static function profile(
        (function(string, string): string) $setting,
    ): (string, dict<string, string>) {
        $profile =
            $setting('AWS_PROFILE', $setting('AWS_DEFAULT_PROFILE', 'default'));
        invariant($profile !== '', 'Invalid AWS profile');
        $home = $setting('HOME', $setting('USERPROFILE', ''));
        $config = self::section(
            $setting(
                'AWS_CONFIG_FILE',
                $home === '' ? '' : $home.'/.aws/config',
            ),
            $profile === 'default' ? 'default' : 'profile '.$profile,
        );
        $credentials = self::section(
            $setting(
                'AWS_SHARED_CREDENTIALS_FILE',
                $home === '' ? '' : $home.'/.aws/credentials',
            ),
            $profile,
        );
        return tuple($profile, \HH\Lib\Dict\merge($config, $credentials));
    }

    private static function section(
        string $path,
        string $name,
    ): dict<string, string> {
        if ($path === '' || !\is_file($path)) return dict[];
        $data = self::ini($path);
        $section = $data[$name] ?? null;
        if ($section is null) return dict[];
        invariant($section is dict<_, _>, 'Invalid AWS profile section');
        $fields = dict[];
        foreach ($section as $key => $value) {
            invariant(
                $key is string && $value is string,
                'Invalid AWS profile setting',
            );
            $fields[Str\lowercase($key)] = $value;
        }
        return $fields;
    }

    private static function ini(string $path): dict<arraykey, mixed> {
        return \parse_ini_file($path, true, self::RAW_INI) as dict<_, _>;
    }

    private async function container(
        string $relative,
        string $full,
    ): Awaitable<\Hacklar\AwsCredentials> {
        if ($relative !== '')
            invariant(
                Str\starts_with($relative, '/') &&
                    !Str\starts_with($relative, '//'),
                'Invalid ECS credential path',
            );
        $url = $relative !== '' ? 'http://169.254.170.2'.$relative : $full;
        self::endpoint(
            $url,
            keyset['169.254.170.2', '169.254.170.23', 'fd00:ec2::23'],
            true,
        );
        $setting = $this->setting;
        $file = $setting('AWS_CONTAINER_AUTHORIZATION_TOKEN_FILE', '');
        $token = $setting('AWS_CONTAINER_AUTHORIZATION_TOKEN', '');
        if ($file !== '') $token = await self::tokenFile($file);
        $headers = $token === '' ? dict[] : dict['Authorization' => $token];
        return self::document(
            self::json(await $this->metadataRequest('GET', $url, $headers)),
            true,
        );
    }

    private async function instance(): Awaitable<\Hacklar\AwsCredentials> {
        $setting = $this->setting;
        $mode = Str\lowercase(
            $setting('AWS_EC2_METADATA_SERVICE_ENDPOINT_MODE', 'IPv4'),
        );
        invariant(
            $mode === 'ipv4' || $mode === 'ipv6',
            'Invalid IMDS endpoint mode',
        );
        $origin = Str\trim_right(
            $setting(
                'AWS_EC2_METADATA_SERVICE_ENDPOINT',
                $mode === 'ipv6'
                    ? 'http://[fd00:ec2::254]'
                    : 'http://169.254.169.254',
            ),
            '/',
        );
        self::endpoint(
            $origin,
            keyset['169.254.169.254', 'fd00:ec2::254'],
            false,
        );
        $originParts = self::urlParts($origin);
        invariant(
            !C\contains_key($originParts, 'path') &&
                !C\contains_key($originParts, 'query'),
            'Expected an IMDS origin',
        );
        $token = Str\trim(await $this->metadataRequest(
            'PUT',
            $origin.'/latest/api/token',
            dict['X-aws-ec2-metadata-token-ttl-seconds' => '21600'],
        ));
        invariant(
            $token !== '' && !Regex\matches($token, re'/[\x00-\x20\x7f]/'),
            'Invalid IMDSv2 token',
        );
        $headers = dict['X-aws-ec2-metadata-token' => $token];
        $base = $origin.'/latest/meta-data/iam/security-credentials/';
        $role = Str\trim(await $this->metadataRequest('GET', $base, $headers));
        invariant(
            Regex\matches($role, re'/^[a-zA-Z0-9+=,.@_-]{1,64}$/D') &&
                $role !== '.' &&
                $role !== '..',
            'Invalid IMDS role name',
        );
        return self::document(
            self::json(await $this->metadataRequest(
                'GET',
                $base.\rawurlencode($role),
                $headers,
            )),
            true,
        );
    }

    private static function urlParts(string $url): dict<arraykey, mixed> {
        return \parse_url($url) as dict<_, _>;
    }

    private static function endpoint(
        string $url,
        keyset<string> $allowed,
        bool $allowHttps,
    ): void {
        invariant(
            !Regex\matches($url, re'/[\x00-\x20\x7f\\\\]/'),
            'Invalid AWS metadata URL',
        );
        $parts = self::urlParts($url);
        $scheme = $parts['scheme'] ?? '';
        $host = Str\lowercase(Str\trim(($parts['host'] ?? '') as string, '[]'));
        invariant(
            ($scheme === 'http' || $scheme === 'https') &&
                $host !== '' &&
                !C\contains_key($parts, 'user') &&
                !C\contains_key($parts, 'pass') &&
                !C\contains_key($parts, 'fragment'),
            'Invalid AWS metadata URL',
        );
        invariant(
            ($allowHttps && $scheme === 'https') ||
                C\contains($allowed, $host) ||
                C\contains(keyset['localhost', '127.0.0.1', '::1'], $host),
            'AWS metadata URL host is not permitted',
        );
    }

    private async function metadataRequest(
        string $method,
        string $url,
        dict<string, string> $headers,
    ): Awaitable<string> {
        $response = await $this->metadata
            ->request($method, $url, $headers, null);
        invariant(
            $response['status'] === 200,
            'AWS metadata request failed (HTTP %d)',
            $response['status'],
        );
        return $response['body'];
    }

    private async function webIdentity(
        string $file,
        string $role,
        string $session,
    ): Awaitable<\Hacklar\AwsCredentials> {
        invariant(
            $file !== '' && $role !== '' && $session !== '',
            'Incomplete AWS web identity configuration',
        );
        $region = self::region($this->setting);
        $domain = Str\starts_with($region, 'cn-')
            ? 'amazonaws.com.cn'
            : 'amazonaws.com';
        $response = await $this->sts->request(
            'POST',
            'https://sts.'.$region.'.'.$domain.'/',
            dict['Content-Type' => 'application/x-www-form-urlencoded'],
            \http_build_query(
                dict[
                    'Action' => 'AssumeRoleWithWebIdentity',
                    'Version' => '2011-06-15',
                    'RoleArn' => $role,
                    'RoleSessionName' => $session,
                    'WebIdentityToken' => await self::tokenFile($file),
                ],
                '',
                '&',
                \PHP_QUERY_RFC3986,
            ),
        );
        invariant(
            $response['status'] === 200,
            'AWS STS request failed (HTTP %d)',
            $response['status'],
        );
        $xml = new \DOMDocument();
        invariant(
            $xml->loadXML(
                $response['body'],
                \LIBXML_NONET | \LIBXML_NOERROR | \LIBXML_NOWARNING,
            ),
            'Invalid AWS STS response',
        );
        $elements = $xml->getElementsByTagName('Credentials');
        invariant(
            $elements->length === 1,
            'Expected one AWS STS credential set',
        );
        $credentials = $elements->item(0);
        $fields = dict[];
        foreach ($credentials->childNodes as $node)
            if ($node is \DOMElement)
                $fields[$node->nodeName] = $node->textContent;
        $expires = self::expiration($fields['Expiration'] ?? '');
        invariant(
            $expires is nonnull && ($fields['SessionToken'] ?? '') !== '',
            'Incomplete AWS STS credentials',
        );
        return self::keys(
            $fields['AccessKeyId'] ?? '',
            $fields['SecretAccessKey'] ?? '',
            $fields['SessionToken'] ?? '',
            $expires,
        );
    }

    private static async function tokenFile(string $path): Awaitable<string> {
        invariant(\is_file($path), 'AWS token file is missing');
        $file = File\open_read_only($path);
        try {
            $bytes = $file->getSize();
            invariant(
                $bytes > 0 && $bytes <= 65536,
                'Invalid AWS token file size',
            );
            $token = Str\trim(await $file->readFixedSizeAsync($bytes));
            invariant($token !== '', 'AWS token file is empty');
            return $token;
        } finally {
            $file->close();
        }
    }

    private static function document(
        dict<arraykey, mixed> $fields,
        bool $temporary,
    ): \Hacklar\AwsCredentials {
        invariant(
            ($fields['Code'] ?? 'Success') === 'Success',
            'AWS credential source reported a failure',
        );
        $expires = self::expiration(($fields['Expiration'] ?? '') as string);
        $token = ($fields['SessionToken'] ?? $fields['Token'] ?? '') as string;
        invariant(
            !$temporary || ($expires is nonnull && $token !== ''),
            'Incomplete temporary AWS credentials',
        );
        return self::keys(
            ($fields['AccessKeyId'] ?? '') as string,
            ($fields['SecretAccessKey'] ?? '') as string,
            $token,
            $expires,
        );
    }

    private static function json(string $value): dict<arraykey, mixed> {
        return \json_decode($value, true, 512, \JSON_FB_HACK_ARRAYS)
            as dict<_, _>;
    }

    private static function expiration(string $value): ?int {
        if ($value === '') return null;
        invariant(
            Regex\matches(
                $value,
                re'/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$/D',
            ),
            'Invalid AWS credential expiration',
        );
        return (new \DateTimeImmutable($value))->getTimestamp();
    }

    private static function keys(
        string $key,
        string $secret,
        string $token,
        ?int $expires,
    ): \Hacklar\AwsCredentials {
        invariant(
            $key !== '' &&
                $secret !== '' &&
                !Regex\matches($key, re'/[:\x00-\x20\x7f]/') &&
                !Regex\matches($secret.$token, re'/[\x00-\x20\x7f]/'),
            'Incomplete or invalid AWS credentials',
        );
        $credentials =
            shape('access_key' => $key, 'secret' => $secret, 'token' => $token);
        if ($expires is nonnull) $credentials['expires'] = $expires;
        return $credentials;
    }
}
