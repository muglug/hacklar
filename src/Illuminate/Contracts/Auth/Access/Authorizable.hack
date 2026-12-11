namespace Illuminate\Contracts\Auth\Access;

use type Illuminate\Auth\Access\GateAbilities;

// Laravel's Authorizable contract: an entity that checks abilities through
// the gate (Illuminate\Foundation\Auth\Access\Authorizable implements it).
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract; applications may implement it. */
interface Authorizable {
    // Determine if the entity has a given ability.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function can(
        GateAbilities $abilities,
        mixed $arguments = vec[],
    ): bool;
}
