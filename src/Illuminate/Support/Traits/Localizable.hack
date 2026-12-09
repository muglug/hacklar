namespace Illuminate\Support\Traits;

use type Illuminate\Container\Container;
use type Illuminate\Foundation\Application;

/**
 * Laravel's Localizable: run a callback in another application locale.
 * The application is the one bound in the global container. The callback
 * is synchronous: an async callback's awaitable would finish after the
 * locale is restored.
 */
trait Localizable {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withLocale<T>(
        ?string $locale,
        (function(): T) $callback,
    ): T {
        if ($locale is null || $locale === '') return $callback();
        $app = Container::getInstance()->make<Application>();
        $original = $app->getLocale();
        try {
            $app->setLocale($locale);
            return $callback();
        } finally {
            $app->setLocale($original);
        }
    }

    // Hack-only: withLocale() for an async callback. The locale stays
    // switched until the callback's awaitable finishes, so work running
    // concurrently in the meantime sees it too. Without an application
    // bound there is no locale to switch, and the callback runs as is.
    public async function withLocaleAsync<T>(
        ?string $locale,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        if ($locale is null || $locale === '') return await $callback();
        $container = Container::getInstance();
        if (!$container->bound<Application>()) return await $callback();
        $app = $container->make<Application>();
        $original = $app->getLocale();
        try {
            $app->setLocale($locale);
            return await $callback();
        } finally {
            $app->setLocale($original);
        }
    }
}
