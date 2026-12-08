namespace Illuminate\Log\Context\Events;

// Laravel's Illuminate\Log\Context\Events\ContextHydrated. Dispatched after the context has been hydrated.
final class ContextHydrated {
    public function __construct(
        public \Illuminate\Log\Context\Repository $context,
    ) {}
}
