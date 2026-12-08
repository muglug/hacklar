namespace Illuminate\Broadcasting\Mercure;

use namespace HH\Lib\Str;
use type HackCompat\Broadcasting\{
    MercureFactoryTokenProvider,
    MercureGrant,
    MercureHub,
    MercureTokenFactory,
};
use type Illuminate\Broadcasting\BroadcastConnectionConfig;
use type Illuminate\Broadcasting\Broadcasters\MercureBroadcaster;

/**
 * Laravel's Mercure driver for the broadcast manager. The hub publishes
 * over HTTP to the connection's "url"; FrankenPHP's built-in hub (no
 * "url") is not ported, so a missing url is an error, and the "async"
 * option and Laravel's check for synchronous Mercure connections are not
 * needed. Tokens are signed with HMAC secrets; the RSA and ECDSA
 * algorithms, their passphrases and the hub's "client_options" are not
 * ported.
 */
trait CreatesMercureDrivers {
    require class \Illuminate\Broadcasting\BroadcastManager;

    // Create an instance of the driver.
    protected function createMercureDriver(
        BroadcastConnectionConfig $config,
    ): MercureBroadcaster {
        $expiration = $this->mercureSubscribeExpiration($config);
        if ($expiration <= 0)
            throw new \InvalidArgumentException(
                'The Mercure "subscribe_expiration" configuration value must be a positive number of minutes.',
            );
        $hub = $this->mercure($config);
        if ($hub->getFactory() is null)
            throw new \InvalidArgumentException(
                'The Mercure broadcasting connection requires a "secret" (or "subscribe_secret") configuration value.',
            );
        if (
            Str\starts_with($hub->getCookieName(), '__') &&
            \parse_url($hub->getPublicUrl(), \PHP_URL_SCHEME) === 'http'
        )
            throw new \InvalidArgumentException(Str\format(
                'The Mercure "%s" cookie requires an "https" hub "public_url". Use HTTPS, or configure a "cookie_name" without the "__Secure-" or "__Host-" prefix for plain-HTTP development.',
                $hub->getCookieName(),
            ));
        $prefix = $config['topic_prefix'] ?? '';
        return new MercureBroadcaster(
            $hub,
            $expiration,
            $this->mercureChannelEncrypter($config),
            $prefix === '' ? 'https://laravel.alt/echo/' : $prefix,
            $config['client_events'] ?? true,
        );
    }

    // Get a Mercure hub instance for the given configuration.
    public function mercure(BroadcastConnectionConfig $config): MercureHub {
        $url = $config['url'] ?? '';
        if ($url === '')
            throw new \InvalidArgumentException(
                'The Mercure broadcasting connection requires a "url" configuration value: FrankenPHP\'s built-in hub is not supported.',
            );
        $minutes = $config['publish_expiration'] ?? 0;
        $publishExpiration = (int)($minutes * 60);
        if (
            $publishExpiration < 0 ||
            ($publishExpiration === 0 && $minutes != 0)
        )
            throw new \InvalidArgumentException(
                'The Mercure "publish_expiration" configuration value must be a positive number of minutes, or 0 to use the default lifetime.',
            );
        $publishTokenFactory = new MercureTokenFactory(
            $this->mercureSecret($config, 'publish'),
            $config['publish_algorithm'] ?? $config['algorithm'] ?? 'HS256',
            $publishExpiration,
            $this->mercurePublishClaims($config),
        );
        $publicUrl = $config['public_url'] ?? '';
        $cookieName = $config['cookie_name'] ?? '';
        return new MercureHub(
            $this->mercureUrl($url),
            new CachingTokenProvider(new MercureFactoryTokenProvider(
                $publishTokenFactory,
                vec[new MercureGrant(
                    vec[MercureGrant::ACTION_PUBLISH],
                    vec['*'],
                )],
            )),
            $this->mercureSubscribeFactory($config),
            $publicUrl === '' ? null : $this->mercureUrl($publicUrl),
            $config['client'] ?? null,
            $cookieName === '' ? null : $cookieName,
        );
    }

    // Get the lifetime of subscriber tokens and cookies, in seconds.
    protected function mercureSubscribeExpiration(
        BroadcastConnectionConfig $config,
    ): int {
        return (int)(($config['subscribe_expiration'] ?? 5) * 60);
    }

    // Get the factory that signs subscriber tokens, or null when no secret
    // is configured.
    protected function mercureSubscribeFactory(
        BroadcastConnectionConfig $config,
    ): ?MercureTokenFactory {
        if (
            ($config['subscribe_secret'] ?? '') === '' &&
            ($config['secret'] ?? '') === ''
        )
            return null;
        $claims = $this->mercureClaims($config);
        $sub = $claims['sub'] ?? null;
        if ($sub is null || $sub === '') $claims['sub'] = 'anonymous';
        return new MercureTokenFactory(
            $this->mercureSecret($config, 'subscribe'),
            $config['subscribe_algorithm'] ?? $config['algorithm'] ?? 'HS256',
            $this->mercureSubscribeExpiration($config),
            $claims,
        );
    }

    // Get the end-to-end channel encrypter, if an encryption key is set.
    protected function mercureChannelEncrypter(
        BroadcastConnectionConfig $config,
    ): ?ChannelEncrypter {
        $encodedKey = $config['encryption_key'] ?? '';
        if ($encodedKey === '') return null;
        $encodedKey = Str\strip_prefix($encodedKey, 'base64:');
        $key = \base64_decode($encodedKey, true);
        if (!($key is string) || Str\length($key) !== 32)
            throw new \InvalidArgumentException(
                'The Mercure "encryption_key" configuration value must be a base64-encoded 32-byte key.',
            );
        return new ChannelEncrypter($key);
    }

    // Get the claims of publisher tokens.
    protected function mercurePublishClaims(
        BroadcastConnectionConfig $config,
    ): dict<string, mixed> {
        $claims = $this->mercureClaims($config);
        $url = $config['url'] ?? '';
        // The hub matches "aud" against the URL it was reached on, which
        // is "url" here, not "public_url".
        $aud = ($config['claims'] ?? dict[])['aud'] ?? null;
        $claims['aud'] =
            $aud is nonnull && $aud !== '' ? $aud : $this->mercureUrl($url);
        $sub = $claims['sub'] ?? null;
        if ($sub is null || $sub === '') {
            $clientId = $claims['client_id'] ?? null;
            $claims['sub'] =
                $clientId is nonnull && $clientId !== '' ? $clientId : $url;
        }
        return $claims;
    }

    // Get the given URL, made absolute against app.url.
    protected function mercureUrl(string $url): string {
        if (\parse_url($url, \PHP_URL_SCHEME) is string) return $url;
        return Str\trim_right($this->mercureAppUrl() ?? '', '/').
            '/'.
            Str\trim_left($url, '/');
    }

    // Get the secret for the publish or subscribe side.
    protected function mercureSecret(
        BroadcastConnectionConfig $config,
        string $side,
    ): string {
        $sideSecret = $side === 'publish'
            ? $config['publish_secret'] ?? ''
            : $config['subscribe_secret'] ?? '';
        $secret = $sideSecret !== '' ? $sideSecret : $config['secret'] ?? '';
        if ($secret === '')
            throw new \InvalidArgumentException(Str\format(
                'The Mercure broadcasting connection requires a "secret" (or "%s_secret") configuration value.',
                $side,
            ));
        $algorithm = (
            $side === 'publish'
                ? $config['publish_algorithm'] ?? null
                : $config['subscribe_algorithm'] ?? null
        ) ??
            $config['algorithm'] ??
            'HS256';
        $minimumLength =
            dict['HS256' => 32, 'HS384' => 48, 'HS512' => 64][$algorithm] ?? 0;
        if (Str\length($secret) < $minimumLength)
            throw new \InvalidArgumentException(Str\format(
                'The Mercure "secret" (or "%s_secret") configuration value must be at least %d bytes long to sign %s tokens.',
                $side,
                $minimumLength,
                $algorithm,
            ));
        return $secret;
    }

    // Get the claims shared by publisher and subscriber tokens.
    protected function mercureClaims(
        BroadcastConnectionConfig $config,
    ): dict<string, mixed> {
        $claims = $config['claims'] ?? dict[];
        $appUrl = $this->mercureAppUrl();
        $configUrl = $config['url'] ?? '';
        $publicUrl = $config['public_url'] ?? '';
        $url = $configUrl !== ''
            ? $configUrl
            : ($publicUrl !== '' ? $publicUrl : '/.well-known/mercure');
        $endpoint = $publicUrl !== '' ? $publicUrl : $configUrl;
        $aud = $claims['aud'] ?? null;
        if ($aud is null || $aud === '')
            $claims['aud'] =
                $endpoint !== '' ? $this->mercureUrl($endpoint) : $url;
        $iss = $claims['iss'] ?? null;
        if ($iss is null || $iss === '')
            $claims['iss'] =
                $appUrl is nonnull && $appUrl !== '' ? $appUrl : $url;
        $clientId = $claims['client_id'] ?? null;
        if ($clientId is null || $clientId === '')
            $claims['client_id'] = $claims['iss'] ?? null;
        return $claims;
    }

    // The app.url config value, if the container has config.
    private function mercureAppUrl(): ?string {
        $app = $this->getApplication();
        if (!$app->bound<\Illuminate\Config\Repository>()) return null;
        $url = $app->get<\Illuminate\Config\Repository>()->get('app.url');
        return $url is string ? $url : null;
    }
}
