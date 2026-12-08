namespace Illuminate\Foundation\Events;

// Dispatched by Application::setLocale().
final class LocaleUpdated {
    use Dispatchable;

    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public string $locale,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public ?string $previousLocale = null,
    ) {}

    public static function dispatcher(
    ): \Illuminate\Events\Dispatcher<LocaleUpdated> {
        return \HackCompat\Foundation\FoundationEvents::instance()->locale;
    }
}
