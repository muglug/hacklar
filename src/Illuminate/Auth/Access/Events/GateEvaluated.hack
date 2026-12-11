namespace Illuminate\Auth\Access\Events;

use type Illuminate\Auth\Access\AuthorizationDecision;

/**
 * Laravel's GateEvaluated event, dispatched after the gate decides an
 * ability. The user is the gate's identity string (null for a guest), the
 * result the decision (null when nothing decided), and the arguments the
 * gate's typed T value.
 */
final class GateEvaluated<T> {
    // Create a new event instance.
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public ?string $user,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public string $ability,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public ?AuthorizationDecision $result,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public T $arguments,
    ) {}
}
