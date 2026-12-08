namespace Illuminate\Support;

use namespace HH\Lib\{C, Vec};

/**
 * Laravel's DefaultProviders: the framework's providers, for an
 * application's provider list. Only providers that exist here are listed;
 * Laravel also lists Auth, Broadcast, Bus, ConsoleSupport, Concurrency,
 * Database, Foundation, Mail, Notification, Pagination, PasswordReset,
 * Queue, Session and Validation providers. merge(), replace() and except()
 * return new lists, as in Laravel.
 */
final class DefaultProviders {
    protected vec<class<ServiceProvider>> $providers;

    public function __construct(
        ?vec<class<ServiceProvider>> $providers = null,
    ) {
        $this->providers = $providers is null || C\is_empty($providers)
            ? vec[
                \Illuminate\Cache\CacheServiceProvider::class,
                \Illuminate\Cookie\CookieServiceProvider::class,
                \Illuminate\Encryption\EncryptionServiceProvider::class,
                \Illuminate\Filesystem\FilesystemServiceProvider::class,
                \Illuminate\Image\ImageServiceProvider::class,
                \Illuminate\Hashing\HashServiceProvider::class,
                \Illuminate\Pipeline\PipelineServiceProvider::class,
                \Illuminate\Redis\RedisServiceProvider::class,
                \Illuminate\Translation\TranslationServiceProvider::class,
                \Illuminate\View\ViewServiceProvider::class,
            ]
            : $providers;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function merge(vec<class<ServiceProvider>> $providers): this {
        $this->providers = Vec\concat($this->providers, $providers);
        return new static($this->providers);
    }

    // Replace providers, given as (replaced, replacement) pairs; Laravel
    // takes an array keyed by the replaced class.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function replace(
        vec<(class<ServiceProvider>, class<ServiceProvider>)> $replacements,
    ): this {
        $current = $this->providers;
        foreach ($replacements as list($from, $to)) {
            $key = C\find_key($current, $provider ==> $provider === $from);
            if ($key is nonnull) $current[$key] = $to;
        }
        return new static($current);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function except(vec<class<ServiceProvider>> $providers): this {
        return new static(Vec\filter(
            $this->providers,
            $provider ==> !C\contains($providers, $provider),
        ));
    }

    public function toArray(): vec<class<ServiceProvider>> {
        return $this->providers;
    }
}
