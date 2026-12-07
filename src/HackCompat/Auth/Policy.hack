namespace HackCompat\Auth;

use type Illuminate\Auth\Access\AuthorizationDecision;

/**
 * A Laravel policy class as typed entries, registered with
 * Gate::policy(Post::class, new PostPolicy()). Laravel calls the policy
 * method named after the ability; here abilities() maps those method names
 * ('update', 'updatePost' for the 'update-post' ability) to callbacks.
 * Laravel calls a method for guests only when its user parameter is
 * nullable, so guestAbilities() lists those methods, which receive a null
 * identity for guests. before() is Laravel's optional before method; it
 * receives null for guests and returns null to leave the decision to the
 * ability. PolicyDefaults supplies the optional members. The callbacks are
 * Gate's GateAbility and GateGuestAbility, spelled out because type aliases
 * are invariant.
 */
interface Policy<-T> {
    public function abilities(
    ): dict<string, (function(string, T): AuthorizationDecision)>;

    public function guestAbilities(
    ): dict<string, (function(?string, T): AuthorizationDecision)>;

    public function before(
        ?string $user,
        string $ability,
        T $arguments,
    ): ?AuthorizationDecision;
}
