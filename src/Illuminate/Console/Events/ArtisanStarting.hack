namespace Illuminate\Console\Events;

// Dispatched once, before the console application runs its first command.
final class ArtisanStarting {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public \Illuminate\Console\Application $artisan,
    ) {}
}
