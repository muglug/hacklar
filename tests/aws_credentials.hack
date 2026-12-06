namespace Hacklar\Test;

use namespace HH\Lib\{C, File, Str};
use namespace Hacklar;

function aws_document(string $key, int $expires): string {
    return \json_encode(dict[
        'Version' => 1,
        'AccessKeyId' => $key,
        'SecretAccessKey' => 'fixture-secret',
        'Token' => 'fixture-token',
        'Expiration' => \gmdate('Y-m-d\TH:i:s\Z', $expires),
    ]) as string;
}

function aws_chain(
    Hacklar\HttpClient $http,
    Hacklar\ProcessRunner $processes,
    Hacklar\Clock $clock,
    dict<string, string> $env,
): Hacklar\AwsCredentialChain {
    return new Hacklar\AwsCredentialChain(
        $http,
        $http,
        $processes,
        $clock,
        ($name, $fallback) ==> $env[$name] ?? $fallback,
    );
}

<<__EntryPoint>>
async function aws_credentials_test(): Awaitable<void> {
    $fixture = \Illuminate\Support\Env::get('TEST_AWS_FIXTURE', '');
    if ($fixture !== '') {
        await aws_network($fixture);
        return;
    }
    $never = new Hacklar\Testing\FakeHttpClient($_ ==> {
        invariant_violation('Unexpected metadata request');
    });
    $process = new Hacklar\Testing\FakeProcesses(($args, $options) ==> {
        invariant(
            $args ===
                vec[
                    'aws',
                    'configure',
                    'export-credentials',
                    '--format',
                    'process',
                    '--profile=reports',
                ] &&
                ($options['env']['AWS_CLI_AUTO_PROMPT'] ?? '') === 'off',
            'Credential export delegates profile and disables prompts',
        );
        return shape(
            'code' => 0,
            'stderr' => '',
            'timed_out' => false,
            'stdout' => aws_document('CLIKEY', 1750000900),
        );
    });
    $clock = new Hacklar\Clock('UTC', 1750000000);
    using $shared = File\temporary_file('lara-aws-credentials-');
    using $config = File\temporary_file('lara-aws-config-');
    $configFile = $config->getHandle();
    $sharedFile = $shared->getHandle();
    await $configFile->writeAllAsync(
        "[profile reports]\nregion = eu-central-1\nsso_session = local-session\n",
    );
    await $sharedFile->writeAllAsync(
        "[reports]\naws_access_key_id = FILEKEY\naws_secret_access_key = local+secret\n",
    );
    $env = dict[
        'AWS_PROFILE' => 'reports',
        'AWS_CONFIG_FILE' => $configFile->getPath(),
        'AWS_SHARED_CREDENTIALS_FILE' => $sharedFile->getPath(),
        'AWS_EC2_METADATA_DISABLED' => 'true',
    ];
    $local = aws_chain($never, $process, $clock, $env);
    invariant(
        (await $local->credentials())['access_key'] === 'FILEKEY',
        'Named shared credential profile',
    );
    invariant(
        Hacklar\AwsCredentialChain::region(
            ($name, $fallback) ==> $env[$name] ?? $fallback,
        ) ===
            'eu-central-1',
        'Profile region fallback',
    );
    $explicit = $env;
    $explicit['AWS_ACCESS_KEY_ID'] = 'ENVKEY';
    $explicit['AWS_SECRET_ACCESS_KEY'] = 'env+secret';
    $explicit['AWS_SESSION_TOKEN'] = 'env-token';
    $selected =
        await aws_chain($never, $process, $clock, $explicit)->credentials();
    invariant(
        $selected['access_key'] === 'ENVKEY' &&
            $selected['token'] === 'env-token',
        'Environment precedence',
    );
    $delegated = $env;
    $delegated['AWS_SHARED_CREDENTIALS_FILE'] =
        $sharedFile->getPath().'.absent';
    invariant(
        (
            await aws_chain($never, $process, $clock, $delegated)->credentials()
        )['access_key'] ===
            'CLIKEY',
        'Delegated SSO profile uses CLI credentials',
    );
    invariant(C\count($process->calls()) === 1, 'One CLI call');

    $calls = new \HH\Lib\Ref(0);
    $ecs = new Hacklar\Testing\FakeHttpClient($req ==> {
        invariant(
            $req['url'] === 'http://169.254.170.2/credentials' &&
                $req['method'] === 'GET' &&
                ($req['headers']['Authorization'] ?? '') === 'container-auth',
            'Relative URI wins and uses container authorization',
        );
        $calls->value++;
        if ($calls->value >= 3) return shape('status' => 503, 'body' => '');
        return shape(
            'status' => 200,
            'body' => aws_document(
                'KEY'.(string)$calls->value,
                1750000000 + 120 * $calls->value,
            ),
        );
    });
    $service = aws_chain($ecs, $process, $clock, dict[
        'AWS_CONTAINER_CREDENTIALS_RELATIVE_URI' => '/credentials',
        'AWS_CONTAINER_CREDENTIALS_FULL_URI' => 'https://ignored.invalid/',
        'AWS_CONTAINER_AUTHORIZATION_TOKEN' => 'container-auth',
    ]);
    concurrent {
        $first = await $service->credentials();
        $second = await $service->credentials();
    }
    invariant(
        $first === $second && $calls->value === 1,
        'Concurrent credential loads coalesce',
    );
    $clock->advance(61);
    invariant(
        (await $service->credentials())['access_key'] === 'KEY2',
        'Refresh before role credential expiry',
    );
    $clock->advance(120);
    invariant(
        (await $service->credentials())['access_key'] === 'KEY2',
        'Failed refresh can use still-valid credentials',
    );
    $clock->advance(59);
    try {
        await $service->credentials();
        invariant_violation('Expired role credentials were returned');
    } catch (\HH\InvariantException $error) {
        invariant(
            Str\contains($error->getMessage(), 'HTTP 503'),
            'Expired role credentials propagate refresh failure',
        );
    }
    $forbidden = aws_chain(
        $never,
        $process,
        $clock,
        dict[
            'AWS_CONTAINER_CREDENTIALS_FULL_URI' => 'http://example.invalid/id',
        ],
    );
    try {
        await $forbidden->credentials();
        invariant_violation('External plaintext metadata URI was accepted');
    } catch (\HH\InvariantException $error) {
        invariant(
            $error->getMessage() === 'AWS metadata URL host is not permitted',
            'Unsafe metadata URI rejected before HTTP',
        );
    }

    $imds = new Hacklar\Testing\FakeHttpClient($req ==> {
        $url = $req['url'];
        if ($req['method'] === 'PUT') {
            invariant(
                $url === 'http://169.254.169.254/latest/api/token' &&
                    (
                        $req['headers']['X-aws-ec2-metadata-token-ttl-seconds'] ??
                        ''
                    ) ===
                        '21600',
                'IMDSv2 token request',
            );
            return shape('status' => 200, 'body' => 'instance-token');
        }
        invariant(
            ($req['headers']['X-aws-ec2-metadata-token'] ?? '') ===
                'instance-token',
            'IMDS token included',
        );
        return shape(
            'status' => 200,
            'body' => Str\ends_with($url, '/')
                ? "role+test\n"
                : aws_document('IMDSKEY', 1750000900),
        );
    });
    invariant(
        (
            await aws_chain($imds, $process, $clock, dict[])->credentials()
        )['access_key'] ===
            'IMDSKEY',
        'IMDSv2 role credentials',
    );
    invariant(
        Str\ends_with($imds->sent()[2]['url'], '/role%2Btest'),
        'IMDS role path safely encoded',
    );

    using $identity = File\temporary_file('lara-aws-web-identity-');
    $handle = $identity->getHandle();
    await $handle->writeAllAsync("web-token\n");
    $sts = new Hacklar\Testing\FakeHttpClient($req ==> {
        invariant(
            $req['method'] === 'POST' &&
                $req['url'] === 'https://sts.eu-west-1.amazonaws.com/' &&
                Str\contains(
                    $req['body'] ?? '',
                    'Action=AssumeRoleWithWebIdentity',
                ) &&
                Str\contains($req['body'] ?? '', 'WebIdentityToken=web-token'),
            'Web identity POSTs its token to regional STS',
        );
        return shape(
            'status' => 200,
            'body' =>
                '<AssumeRoleWithWebIdentityResponse><AssumeRoleWithWebIdentityResult><Credentials>'.
                '<AccessKeyId>STSKEY</AccessKeyId><SecretAccessKey>sts-secret</SecretAccessKey><SessionToken>sts-token</SessionToken>'.
                '<Expiration>2025-06-15T15:21:40Z</Expiration></Credentials></AssumeRoleWithWebIdentityResult></AssumeRoleWithWebIdentityResponse>',
        );
    });
    $web = aws_chain($sts, $process, $clock, dict[
        'AWS_WEB_IDENTITY_TOKEN_FILE' => $handle->getPath(),
        'AWS_ROLE_ARN' => 'arn:aws:iam::123456789012:role/fixture',
        'AWS_REGION' => 'eu-west-1',
    ]);
    invariant(
        (await $web->credentials())['token'] === 'sts-token',
        'Web identity receives session credentials',
    );
    echo "AWS provider chain, refresh, and metadata contracts passed\n";
}

async function aws_network(string $mode): Awaitable<void> {
    $chain = Hacklar\AwsCredentialChain::configured();
    if ($mode === 'process') {
        invariant(
            (await $chain->credentials())['access_key'] === 'PROCKEY',
            'Live credential_process argv',
        );
        return;
    }
    if ($mode === 'redirect') {
        try {
            await $chain->credentials();
            invariant_violation('Metadata redirect was followed');
        } catch (\HH\InvariantException $error) {
            invariant(
                Str\contains($error->getMessage(), 'HTTP 302'),
                'Metadata redirects are rejected',
            );
        }
        return;
    }
    invariant(
        (await $chain->credentials())['access_key'] === 'REALFIXTURE',
        'Live role credential response',
    );
    if ($mode === 'proxy') return;
    $origin = \Illuminate\Support\Env::get('TEST_AWS_ORIGIN', '');
    $signing = shape(
        'origin' => $origin,
        'service' => 's3',
        'region' => 'us-east-1',
        'credentials' => $chain,
    );
    $client = new Hacklar\CurlClient($signing);
    $response = await $client->request('GET', $origin.'/signed', dict[], null);
    invariant(
        $response['status'] === 200,
        'Live AWS signature with session credentials',
    );
    $disk = new \Illuminate\Filesystem\AwsS3V3Adapter(
        $client,
        $origin,
        'fixture-bucket',
        $signing,
    );
    $presigned = await $disk->temporaryUrl('test.txt', 'GET', 1800);
    $response = await (new Hacklar\CurlClient())->request(
        'GET',
        $presigned,
        dict[],
        null,
    );
    invariant(
        $response['status'] === 200,
        'Live presigned URL limits expiration to the session',
    );
}
