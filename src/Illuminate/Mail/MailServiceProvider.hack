namespace Illuminate\Mail;

use type Illuminate\Config\Repository as Config;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Mail\{
    Factory,
    MailQueue,
    Mailer as MailerContract,
};
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's Illuminate\Mail\MailServiceProvider. Laravel's "mail.manager"
 * binding is the MailManager class (and the mail Factory contract) and
 * "mailer" the default Mailer (and the Mailer and MailQueue contracts).
 * The manager's config is the "mail" item of the bound config Repository,
 * read into a MailConfig shape (keys the shape does not declare are
 * dropped; a mailer's HTTP client cannot come from config). Laravel's
 * Markdown renderer and its publishable views are not registered:
 * Markdown mail is not ported, as there is no Markdown parser.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class MailServiceProvider extends ServiceProvider implements DeferrableProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->registerIlluminateMailer();
    }

    // Register the Illuminate mailer instance.
    protected function registerIlluminateMailer(): void {
        $this->app->withServices($services ==> {
            $services->singleton<MailManager>(
                $container ==>
                    new MailManager($container, self::config($container)),
            );
            $services->bind<Factory>(
                $container ==> $container->get<MailManager>(),
            );
            $services->bind<Mailer>(
                $container ==> $container->get<MailManager>()->mailer(),
            );
            $services->bind<MailerContract>(
                $container ==> $container->get<Mailer>(),
            );
            $services->bind<MailQueue>(
                $container ==> $container->get<Mailer>(),
            );
        });
    }

    // Get the services provided by the provider.
    <<__Override>>
    public function provides(): vec<class<nonnull>> {
        return vec[
            MailManager::class,
            Factory::class,
            Mailer::class,
            MailerContract::class,
            MailQueue::class,
        ];
    }

    // The mail config, checked key by key: Hack's `as` cannot check a
    // shape with generic fields, and config is untyped.
    private static function config(Container $container): MailConfig {
        $result = shape();
        if (!$container->bound<Config>()) return $result;
        $config = $container->get<Config>()->get('mail');
        if (!($config is KeyedContainer<_, _>)) return $result;
        $default = $config['default'] ?? null;
        if ($default is string) $result['default'] = $default;
        $logChannel = $config['log_channel'] ?? null;
        if ($logChannel is string) $result['log_channel'] = $logChannel;
        $mailers = $config['mailers'] ?? null;
        if ($mailers is KeyedContainer<_, _>) {
            $result['mailers'] = dict[];
            foreach ($mailers as $name => $mailer) {
                if ($mailer is KeyedContainer<_, _>)
                    $result['mailers'][(string)$name] = self::mailer($mailer);
            }
        }
        $address = self::address($config['from'] ?? null);
        if ($address is nonnull) $result['from'] = $address;
        $address = self::address($config['reply_to'] ?? null);
        if ($address is nonnull) $result['reply_to'] = $address;
        $address = self::address($config['to'] ?? null);
        if ($address is nonnull) $result['to'] = $address;
        $address = self::address($config['return_path'] ?? null);
        if ($address is nonnull) $result['return_path'] = $address;
        return $result;
    }

    private static function mailer(
        KeyedContainer<arraykey, mixed> $mailer,
    ): MailerConfig {
        $result = shape();
        foreach ($mailer as $key => $value) {
            switch ($key) {
                case 'transport':
                    $result['transport'] = $value as string;
                    break;
                case 'mailers':
                    $names = vec[];
                    foreach (($value as Traversable<_>) as $name) {
                        $names[] = $name as string;
                    }
                    $result['mailers'] = $names;
                    break;
                case 'retry_after':
                    $result['retry_after'] = $value as int;
                    break;
                case 'key':
                    $result['key'] = $value as string;
                    break;
                case 'secret':
                    $result['secret'] = $value as string;
                    break;
                case 'token':
                    $result['token'] = $value as string;
                    break;
                case 'region':
                    $result['region'] = $value as string;
                    break;
                case 'endpoint':
                    $result['endpoint'] = $value as string;
                    break;
                case 'account_id':
                    $result['account_id'] = $value as string;
                    break;
                case 'channel':
                    $result['channel'] = $value as string;
                    break;
                case 'options':
                    $options = dict[];
                    foreach (($value as KeyedContainer<_, _>) as $k => $v) {
                        $options[(string)$k] = $v;
                    }
                    $result['options'] = $options;
                    break;
                case 'from':
                case 'reply_to':
                case 'to':
                case 'return_path':
                    $address = self::address($value);
                    if ($address is null) break;
                    if ($key === 'from') {
                        $result['from'] = $address;
                    } else if ($key === 'reply_to') {
                        $result['reply_to'] = $address;
                    } else if ($key === 'to') {
                        $result['to'] = $address;
                    } else {
                        $result['return_path'] = $address;
                    }
                    break;
                default:
                    break;
            }
        }
        return $result;
    }

    private static function address(mixed $value): ?MailGlobalAddress {
        if (!($value is KeyedContainer<_, _>)) return null;
        $address = $value['address'] ?? null;
        $name = $value['name'] ?? null;
        return shape(
            'address' => $address is string ? $address : null,
            'name' => $name is string ? $name : null,
        );
    }
}
