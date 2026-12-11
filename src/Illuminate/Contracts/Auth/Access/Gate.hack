namespace Illuminate\Contracts\Auth\Access;

use type HackCompat\Auth\Policy;
use type Illuminate\Auth\Access\{
    AuthorizationDecision,
    GateAbilities,
    GateAbility,
    GateAfterCallback,
    GateBeforeCallback,
    GateCallback,
    Response,
};

/**
 * Laravel's Gate contract over ability arguments of type T (see
 * Illuminate\Auth\Access\Gate): the user is the identity string the gate
 * resolves, policies are typed Policy<T> objects and abilities typed
 * callbacks, where Laravel passes Authenticatable users, class names and
 * argument arrays.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract; applications may implement it. */
interface Gate<T> {
    // Determine if a given ability has been defined.
    public function has(GateAbilities $ability): bool;

    // Define a new ability.
    public function define(string $ability, GateAbility<T> $callback): this;

    // Define abilities for a resource.
    public function resource(
        string $name,
        Policy<T> $policy,
        ?dict<string, string> $abilities = null,
    ): this;

    // Define a policy class for a given class type.
    public function policy(classname<mixed> $class, Policy<T> $policy): this;

    // Register a callback to run before all Gate checks.
    public function before(GateBeforeCallback<T> $callback): this;

    // Register a callback to run after all Gate checks.
    public function after(GateAfterCallback<T> $callback): this;

    // Determine if all of the given abilities should be granted for the current user.
    public function allows(GateAbilities $ability, T $arguments): bool;

    // Determine if any of the given abilities should be denied for the current user.
    public function denies(GateAbilities $ability, T $arguments): bool;

    // Determine if all of the given abilities should be granted for the current user.
    public function check(GateAbilities $abilities, T $arguments): bool;

    // Determine if any one of the given abilities should be granted for the current user.
    public function any(GateAbilities $abilities, T $arguments): bool;

    // Determine if the given ability should be granted for the current user.
    public function authorize(string $ability, T $arguments): Response;

    // Inspect the user for the given ability.
    public function inspect(string $ability, T $arguments): Response;

    // Get the raw result from the authorization callback.
    public function raw(string $ability, T $arguments): ?AuthorizationDecision;

    // Get a policy instance for a given class.
    public function getPolicyFor(mixed $class): ?Policy<T>;

    // Get a guard instance for the given user.
    public function forUser(?string $user): Gate<T>;

    // Get all of the defined abilities.
    public function abilities(): dict<string, GateCallback<T>>;
}
