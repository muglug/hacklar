namespace Illuminate\Support\Traits;

use type Illuminate\Container\Container;
use type Illuminate\Foundation\Application;

/**
 * Laravel's Localizable: run a callback in another application locale.
 * The application is the one bound in the global container. The callback
 * is synchronous: an async callback's awaitable would finish after the
 * locale is restored.
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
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
}
