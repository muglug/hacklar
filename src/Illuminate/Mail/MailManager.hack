namespace Illuminate\Mail;

use namespace HH\Lib\{Str, Vec};
use type HackCompat\Mailer\Transport\{
    FailoverTransport,
    RoundRobinTransport,
    TransportInterface,
};
use type Illuminate\Contracts\Container\Container;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Mail\Transport\{
    ArrayTransport,
    CloudflareTransport,
    LogTransport,
    ResendTransport,
    SesTransport,
    SesV2Transport,
};

// One address of Laravel's mail.from, mail.reply_to and mail.to config.
type MailGlobalAddress = shape(?'address' => ?string, ?'name' => ?string);

// One entry of Laravel's mail.mailers config, with the services.* keys
// (key, secret, token, region, endpoint, account_id) the SES, Resend and
// Cloudflare transports read folded in.
type MailerConfig = shape(
    ?'transport' => string,
    // The failover and roundrobin transports' mailer names.
    ?'mailers' => vec<string>,
    ?'retry_after' => int,
    ?'key' => string,
    ?'secret' => string,
    ?'token' => string,
    ?'region' => string,
    ?'endpoint' => string,
    ?'account_id' => string,
    // SES's SendRawEmail or SendEmail options.
    ?'options' => dict<string, mixed>,
    // The HTTP client the API transports use; defaults to curl.
    ?'client' => \Hacklar\HttpClient,
    ?'from' => MailGlobalAddress,
    ?'reply_to' => MailGlobalAddress,
    ?'to' => MailGlobalAddress,
    ?'return_path' => MailGlobalAddress,
    // The log transport's log channel.
    ?'channel' => string,
);

// Laravel's mail config: the default mailer, each mailer and the global
// from, reply-to, to and return-path addresses.
type MailConfig = shape(
    ?'default' => string,
    ?'mailers' => dict<string, MailerConfig>,
    // The log transport's default log channel.
    ?'log_channel' => string,
    ?'from' => MailGlobalAddress,
    ?'reply_to' => MailGlobalAddress,
    ?'to' => MailGlobalAddress,
    ?'return_path' => MailGlobalAddress,
);

type MailTransportCreator = (function(
    Container,
    MailerConfig,
): TransportInterface);

/**
 * Laravel's mail manager. The config is a typed shape rather than the
 * config repository, and the event dispatcher is passed in, since a
 * generic Dispatcher cannot be resolved from the container by type.
 * The smtp, sendmail, mailgun and postmark transports are not ported: an
 * extend() creator can supply any other transport. Laravel's extend()
 * binds the creator closure to the manager; Hack closures cannot be
 * rebound, so creators receive the container and the mailer config.
 */
final class MailManager implements \Illuminate\Contracts\Mail\Factory {
    private dict<string, Mailer> $mailers = dict[];
    private dict<string, MailTransportCreator> $customCreators = dict[];

    public function __construct(
        private Container $app,
        private MailConfig $config = shape(),
        private ?Dispatcher<MailEvent> $events = null,
    ) {}

    public function mailer(?string $name = null): Mailer {
        $name ??= $this->getDefaultDriver();
        $mailer = $this->get($name);
        $this->mailers[$name] = $mailer;
        return $mailer;
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function driver(?string $driver = null): Mailer {
        return $this->mailer($driver);
    }

    // A mailer built from an on-demand config, as Laravel's build().
    public function build(MailerConfig $config): Mailer {
        $mailer = new Mailer(
            'ondemand',
            $this->createSymfonyTransport($config),
            $this->events,
        );
        $this->configureMailer($mailer, $config);
        return $mailer;
    }

    // Attempt to get the mailer from the local cache.
    protected function get(string $name): Mailer {
        return $this->mailers[$name] ?? $this->resolve($name);
    }

    protected function resolve(string $name): Mailer {
        $config = $this->getConfig($name);
        if ($config is null)
            throw new \InvalidArgumentException(
                'Mailer ['.$name.'] is not defined.',
            );
        $mailer = new Mailer(
            $name,
            $this->createSymfonyTransport($config),
            $this->events,
        );
        $this->configureMailer($mailer, $config);
        return $mailer;
    }

    private function configureMailer(
        Mailer $mailer,
        MailerConfig $config,
    ): void {
        if ($this->app->bound<\Illuminate\Bus\Dispatcher>())
            $mailer->setQueue($this->app->get<\Illuminate\Bus\Dispatcher>());
        foreach (vec['from', 'reply_to', 'to', 'return_path'] as $type)
            $this->setGlobalAddress($mailer, $config, $type);
    }

    public function createSymfonyTransport(
        MailerConfig $config,
    ): TransportInterface {
        $transport = $config['transport'] ?? '';
        $creator = $this->customCreators[$transport] ?? null;
        if ($creator is nonnull) return $creator($this->app, $config);
        switch ($transport) {
            case 'ses':
                return $this->createSesTransport($config);
            case 'ses-v2':
                return $this->createSesV2Transport($config);
            case 'resend':
                return $this->createResendTransport($config);
            case 'cloudflare':
                return $this->createCloudflareTransport($config);
            case 'failover':
                return $this->createFailoverTransport($config);
            case 'roundrobin':
                return $this->createRoundrobinTransport($config);
            case 'log':
                return $this->createLogTransport($config);
            case 'array':
                return $this->createArrayTransport();
            default:
                throw new \InvalidArgumentException(
                    'Unsupported mail transport ['.$transport.'].',
                );
        }
    }

    protected function createSesTransport(MailerConfig $config): SesTransport {
        $endpoint = $this->sesEndpoint($config);
        return new SesTransport(
            $this->getHttpClient($config) ??
                $this->awsClient($config, $endpoint),
            $config['options'] ?? dict[],
            $endpoint,
        );
    }

    protected function createSesV2Transport(
        MailerConfig $config,
    ): SesV2Transport {
        $endpoint = $this->sesEndpoint($config);
        return new SesV2Transport(
            $this->getHttpClient($config) ??
                $this->awsClient($config, $endpoint),
            $config['options'] ?? dict[],
            $endpoint,
        );
    }

    private function sesEndpoint(MailerConfig $config): string {
        $endpoint = $config['endpoint'] ?? null;
        if ($endpoint is nonnull) return Str\strip_suffix($endpoint, '/');
        return 'https://email.'.
            ($config['region'] ?? 'us-east-1').
            '.amazonaws.com';
    }

    // A curl client that signs requests with SigV4 for the endpoint.
    private function awsClient(
        MailerConfig $config,
        string $endpoint,
    ): \Hacklar\HttpClient {
        return new \Hacklar\CurlClient(
            $this->addSesCredentials(
                $config,
                shape(
                    'origin' => $endpoint,
                    'region' => $config['region'] ?? 'us-east-1',
                    'service' => 'ses',
                ),
            ),
        );
    }

    // Add the SES credentials to the signing configuration: the configured
    // key, secret and token when given, otherwise the AWS credential chain.
    // Laravel adds them to the SES client's config array.
    protected function addSesCredentials(
        MailerConfig $config,
        \Hacklar\AwsSigning $signing,
    ): \Hacklar\AwsSigning {
        $key = $config['key'] ?? '';
        $secret = $config['secret'] ?? '';
        if ($key !== '' && $secret !== '') {
            $signing['access_key'] = $key;
            $signing['secret'] = $secret;
            $token = $config['token'] ?? '';
            if ($token !== '') $signing['token'] = $token;
        } else {
            $signing['credentials'] = \Hacklar\AwsCredentialChain::configured();
        }
        return $signing;
    }

    // The HTTP client the API transports use: the configured one, else
    // null for the transport's default. Laravel builds a Symfony client
    // from the client options.
    protected function getHttpClient(
        MailerConfig $config,
    ): ?\Hacklar\HttpClient {
        return $config['client'] ?? null;
    }

    // Create an instance of the Array transport driver.
    protected function createArrayTransport(): ArrayTransport {
        return new ArrayTransport();
    }

    protected function createResendTransport(
        MailerConfig $config,
    ): ResendTransport {
        $endpoint = $config['endpoint'] ?? null;
        $client = $this->getHttpClient($config) ?? new \Hacklar\CurlClient();
        $key = $config['key'] ?? '';
        return $endpoint is null
            ? new ResendTransport($client, $key)
            : new ResendTransport(
                $client,
                $key,
                Str\strip_suffix($endpoint, '/'),
            );
    }

    protected function createCloudflareTransport(
        MailerConfig $config,
    ): CloudflareTransport {
        return new CloudflareTransport(
            $config['account_id'] ?? '',
            $config['token'] ?? $config['key'] ?? '',
            $this->getHttpClient($config),
        );
    }

    protected function createFailoverTransport(
        MailerConfig $config,
    ): FailoverTransport {
        return $this->createRoundrobinTransportOfClass(
            $config,
            ($transports, $retryAfter) ==>
                new FailoverTransport($transports, $retryAfter),
        );
    }

    protected function createRoundrobinTransport(
        MailerConfig $config,
    ): RoundRobinTransport {
        return $this->createRoundrobinTransportOfClass(
            $config,
            ($transports, $retryAfter) ==>
                new RoundRobinTransport($transports, $retryAfter),
        );
    }

    // Create a failover or roundrobin transport over the configured mailers'
    // transports, each built from its own mailer config. Laravel takes the
    // transport's class name; Hack builds it with a typed factory, as it
    // does not construct classes by name.
    protected function createRoundrobinTransportOfClass<T>(
        MailerConfig $config,
        (function(vec<TransportInterface>, int): T) $class,
    ): T {
        $transports = Vec\map(
            $config['mailers'] ?? vec[],
            $name ==> {
                $mailer = $this->getConfig($name);
                if ($mailer is null)
                    throw new \InvalidArgumentException(
                        'Mailer ['.$name.'] is not defined.',
                    );
                return $this->createSymfonyTransport($mailer);
            },
        );
        return $class($transports, $config['retry_after'] ?? 60);
    }

    // Logs to the mailer's channel, else mail.log_channel, through the
    // bound LogManager; without a channel or a LogManager, to the bound
    // logger.
    protected function createLogTransport(MailerConfig $config): LogTransport {
        $channel = $config['channel'] ?? $this->config['log_channel'] ?? null;
        if (
            $channel is nonnull &&
            $this->app->bound<\Illuminate\Log\LogManager>()
        ) {
            return new LogTransport(
                $this->app
                    ->get<\Illuminate\Log\LogManager>()
                    ->channel($channel),
            );
        }
        return new LogTransport($this->app->get<\Illuminate\Log\Logger>());
    }

    // Applies the mailer's, or else the global, from, reply_to, to or
    // return_path address.
    protected function setGlobalAddress(
        Mailer $mailer,
        MailerConfig $config,
        string $type,
    ): void {
        $address = self::addressFor($config, $type) ??
            self::addressFor($this->config, $type);
        if ($address is null) return;
        $email = $address['address'] ?? null;
        if ($email is null) return;
        $name = $address['name'] ?? null;
        switch ($type) {
            case 'from':
                $mailer->alwaysFrom($email, $name);
                break;
            case 'reply_to':
                $mailer->alwaysReplyTo($email, $name);
                break;
            case 'to':
                $mailer->alwaysTo($email, $name);
                break;
            default:
                $mailer->alwaysReturnPath($email);
        }
    }

    private static function addressFor(
        shape(
            ?'from' => MailGlobalAddress,
            ?'reply_to' => MailGlobalAddress,
            ?'to' => MailGlobalAddress,
            ?'return_path' => MailGlobalAddress,
            ...
        ) $config,
        string $type,
    ): ?MailGlobalAddress {
        switch ($type) {
            case 'from':
                return $config['from'] ?? null;
            case 'reply_to':
                return $config['reply_to'] ?? null;
            case 'to':
                return $config['to'] ?? null;
            default:
                return $config['return_path'] ?? null;
        }
    }

    // The named mailer's config; Laravel's legacy single-driver config
    // is not supported.
    protected function getConfig(string $name): ?MailerConfig {
        return ($this->config['mailers'] ?? dict[])[$name] ?? null;
    }

    public function getDefaultDriver(): string {
        return $this->config['default'] ?? 'array';
    }

    public function setDefaultDriver(string $name): void {
        $this->config['default'] = $name;
    }

    // Forgets a resolved mailer so the next call rebuilds it.
    public function purge(?string $name = null): void {
        $name ??= $this->getDefaultDriver();
        unset($this->mailers[$name]);
    }

    public function extend(
        string $driver,
        MailTransportCreator $callback,
    ): this {
        $this->customCreators[$driver] = $callback;
        return $this;
    }

    public function getApplication(): Container {
        return $this->app;
    }

    public function setApplication(Container $app): this {
        $this->app = $app;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function forgetMailers(): this {
        $this->mailers = dict[];
        return $this;
    }
}
