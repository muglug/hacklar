namespace Illuminate\Foundation\Auth\Access;

use type Illuminate\Auth\Access\GateAbilities;
use type Illuminate\Support\Facades\Gate;

/**
 * Laravel's Authorizable trait for users: checks abilities through the
 * Gate facade's gate for this user. The gate identifies users by their
 * auth identifier, so the trait requires Authenticatable.
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait Authorizable {
    require implements \Illuminate\Contracts\Auth\Authenticatable;

    // Determine if the entity has the given abilities.
    public function can(
        GateAbilities $abilities,
        mixed $arguments = vec[],
    ): bool {
        return Gate::forUser($this->getAuthIdentifier())
            ->check($abilities, $arguments);
    }

    // Determine if the entity has any of the given abilities.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function canAny(
        GateAbilities $abilities,
        mixed $arguments = vec[],
    ): bool {
        return Gate::forUser($this->getAuthIdentifier())
            ->any($abilities, $arguments);
    }

    // Determine if the entity does not have the given abilities.
    public function cant(
        GateAbilities $abilities,
        mixed $arguments = vec[],
    ): bool {
        return !$this->can($abilities, $arguments);
    }

    // Determine if the entity does not have the given abilities.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function cannot(
        GateAbilities $abilities,
        mixed $arguments = vec[],
    ): bool {
        return $this->cant($abilities, $arguments);
    }
}
