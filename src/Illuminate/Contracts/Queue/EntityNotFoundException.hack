namespace Illuminate\Contracts\Queue;

// Thrown when a queued entity no longer exists.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class EntityNotFoundException extends \InvalidArgumentException {
    // Create a new exception instance.
    public function __construct(string $type, arraykey $id) {
        parent::__construct(
            'Queueable entity ['.$type.'] not found for ID ['.(string)$id.'].',
        );
    }
}
