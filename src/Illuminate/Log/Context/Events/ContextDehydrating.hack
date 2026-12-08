namespace Illuminate\Log\Context\Events;

// Laravel's Illuminate\Log\Context\Events\ContextDehydrating. Dispatched with a copy of the context just before it is dehydrated, so listeners can change what is sent.
final class ContextDehydrating {
    public function __construct(
        public \Illuminate\Log\Context\Repository $context,
    ) {}
}
