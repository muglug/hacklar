namespace HackCompat\Auth;

use type Illuminate\Auth\Access\AuthorizationDecision;

// A policy without guest methods or a before method, as most Laravel
// policies are.
trait PolicyDefaults {
    public function guestAbilities(): dict<string, nothing> {
        return dict[];
    }

    public function before(
        ?string $_user,
        string $_ability,
        mixed $_arguments,
    ): ?AuthorizationDecision {
        return null;
    }
}
