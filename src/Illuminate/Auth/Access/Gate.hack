namespace Illuminate\Auth\Access;

use namespace HH\Lib\{C, Str};
use type HackCompat\Auth\Policy;
use namespace Illuminate\Support;

// An ability callback, called only for an authenticated identity, as Laravel
// calls a callback whose user parameter is not nullable.
type GateAbility<T> = (function(string, T): AuthorizationDecision);
// An ability callback that guests reach too, with a null identity: Laravel's
// callback with a nullable user parameter.
type GateGuestAbility<T> = (function(?string, T): AuthorizationDecision);
// Runs before every ability check; a non-null decision ends the check.
type GateBeforeCallback<T> = (function(
    string,
    string,
    T,
): ?AuthorizationDecision);
type GateGuestBeforeCallback<T> = (function(
    ?string,
    string,
    T,
): ?AuthorizationDecision);
// Runs after every ability check with its result, null when nothing
// decided; the first non-null answer fills an undecided result.
type GateAfterCallback<T> = (function(
    string,
    string,
    ?AuthorizationDecision,
    T,
): ?AuthorizationDecision);
type GateGuestAfterCallback<T> = (function(
    ?string,
    string,
    ?AuthorizationDecision,
    T,
): ?AuthorizationDecision);
// A stored callback: null when it decides nothing, which is also its result
// for a guest when it does not allow guests.
type GateCallback<T> = (function(?string, T): ?AuthorizationDecision);
case type GateAbilities = string | vec<string>;
// allowIf/denyIf conditions; a callback receives the identity and denies
// guests without being called, as Laravel does for a non-nullable parameter.
case type GateCondition = bool
    | Response
    | (function(string): AuthorizationDecision);

/**
 * Laravel's gate over arguments of type T. The user is the identity string
 * the resolver returns, null for a guest; forUser binds another identity.
 * An ability is decided by the before callbacks, then the policy registered
 * for the first argument's class when it has the ability's method, then the
 * defined ability, then the after callbacks.
 *
 * Callbacks take the arguments as one T value. When T is a vec or tuple,
 * its first element picks the policy, as Laravel's first argument does; a
 * class name picks it too, but is passed to the policy rather than dropped.
 * Guests reach only the callbacks registered as allowing them (the
 * *AllowingGuests methods and Policy::guestAbilities), where Laravel
 * reflects on the user parameter's nullability: callbackAllowsGuests()
 * and methodAllowsGuests() read those registrations, and
 * parameterAllowsGuests() has no counterpart. A model's UsePolicy
 * attribute names one of the registered policy instances, which
 * resolvePolicy() finds by class name, as Hack cannot construct a policy
 * from its name. The GateEvaluated event goes to the dispatcher that
 * setEventDispatcher() gives (Laravel resolves the events Dispatcher from
 * its container); ability checks are synchronous, so the gate joins the
 * dispatch.
 */
final class Gate<T> implements \Illuminate\Contracts\Auth\Access\Gate<T> {
    use HandlesAuthorization;

    private dict<string, GateCallback<T>> $abilities = dict[];
    // The abilities whose callbacks guests reach.
    private keyset<string> $guestAbilities = keyset[];
    private dict<string, Policy<T>> $policies = dict[];
    private vec<GateGuestBeforeCallback<T>> $beforeCallbacks = vec[];
    private vec<GateGuestAfterCallback<T>> $afterCallbacks = vec[];
    private ?Response $defaultDenialResponse = null;
    private ?(function(string): ?Policy<T>) $guessPolicyNamesUsingCallback =
        null;
    // Hack-only: where GateEvaluated goes (Laravel's container Dispatcher).
    private ?\Illuminate\Events\Dispatcher<Events\GateEvaluated<T>> $events =
        null;

    public function __construct(private (function(): ?string) $userResolver) {}

    public function has(GateAbilities $ability): bool {
        return C\every(
            self::abilityList($ability),
            $name ==> C\contains_key($this->abilities, $name),
        );
    }

    // Authorizes on the spot: allowIf throws unless the condition allows,
    // denyIf throws when it does.
    public function allowIf(
        GateCondition $condition,
        ?string $message = null,
        mixed $code = null,
    ): Response {
        return $this->authorizeOnDemand($condition, $message, $code, true);
    }

    public function denyIf(
        GateCondition $condition,
        ?string $message = null,
        mixed $code = null,
    ): Response {
        return $this->authorizeOnDemand($condition, $message, $code, false);
    }

    protected function authorizeOnDemand(
        GateCondition $condition,
        ?string $message,
        mixed $code,
        bool $allowWhenResponseIs,
    ): Response {
        if ($condition is Response || $condition is bool) {
            $response = $condition;
        } else {
            $user = $this->resolveUser();
            $response = $user is nonnull
                ? $condition($user)
                : new Response(false, $message, $code);
        }
        return (
            $response is Response
                ? $response
                : new Response(
                    $response === $allowWhenResponseIs,
                    $message,
                    $code,
                )
        )->authorize();
    }

    public function define(string $ability, GateAbility<T> $callback): this {
        $this->abilities[$ability] = self::forUsers($callback);
        unset($this->guestAbilities[$ability]);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function defineAllowingGuests(
        string $ability,
        GateGuestAbility<T> $callback,
    ): this {
        $this->abilities[$ability] = $callback;
        $this->guestAbilities[] = $ability;
        return $this;
    }

    // Determine whether the ability can be called with the given user: a
    // user always can; a guest only when the policy method (given the
    // policy) or the defined ability allows guests.
    protected function canBeCalledWithUser(
        ?string $user,
        string $ability,
        ?Policy<T> $policy = null,
    ): bool {
        if ($user is nonnull) return true;
        return $policy is nonnull
            ? $this->methodAllowsGuests($policy, $ability)
            : $this->callbackAllowsGuests($ability);
    }

    // Determine if the given policy method allows guests.
    protected function methodAllowsGuests(
        Policy<T> $policy,
        string $method,
    ): bool {
        return C\contains_key($policy->guestAbilities(), $method);
    }

    // Determine if the defined ability's callback allows guests.
    protected function callbackAllowsGuests(string $ability): bool {
        return C\contains_key($this->guestAbilities, $ability);
    }

    // Defines "$name.$ability" for each ability mapped to a policy method,
    // Laravel's resource abilities by default.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function resource(
        string $name,
        Policy<T> $policy,
        ?dict<string, string> $abilities = null,
    ): this {
        // Laravel's `$abilities ?: [...]`: an empty map takes the defaults.
        if ($abilities is null || C\is_empty($abilities))
            $abilities = dict[
                'viewAny' => 'viewAny',
                'view' => 'view',
                'create' => 'create',
                'update' => 'update',
                'delete' => 'delete',
            ];
        foreach ($abilities as $ability => $method) {
            $this->abilities[$name.'.'.$ability] =
                $this->buildAbilityCallback($ability, $policy, $method);
        }
        return $this;
    }

    // Laravel resolves the "Class@method" string here; the policy is
    // already an instance.
    protected function buildAbilityCallback(
        string $ability,
        Policy<T> $policy,
        string $method,
    ): GateCallback<T> {
        return (?string $user, T $arguments) ==>
            $this->callPolicyBefore($policy, $user, $ability, $arguments) ??
            $this->callPolicyMethod($policy, $method, $user, $arguments);
    }

    // Registers the policy for a class, its subclasses and, for an
    // interface, its implementations.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function policy(classname<mixed> $class, Policy<T> $policy): this {
        $this->policies[$class] = $policy;
        return $this;
    }

    public function before(GateBeforeCallback<T> $callback): this {
        $this->beforeCallbacks[] = (
            ?string $user,
            string $ability,
            T $arguments,
        ) ==> $user is null ? null : $callback($user, $ability, $arguments);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function beforeAllowingGuests(
        GateGuestBeforeCallback<T> $callback,
    ): this {
        $this->beforeCallbacks[] = $callback;
        return $this;
    }

    public function after(GateAfterCallback<T> $callback): this {
        $this->afterCallbacks[] = (
            ?string $user,
            string $ability,
            ?AuthorizationDecision $result,
            T $arguments,
        ) ==> $user is null
            ? null
            : $callback($user, $ability, $result, $arguments);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function afterAllowingGuests(
        GateGuestAfterCallback<T> $callback,
    ): this {
        $this->afterCallbacks[] = $callback;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function allows(GateAbilities $ability, T $arguments): bool {
        return $this->check($ability, $arguments);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function denies(GateAbilities $ability, T $arguments): bool {
        return !$this->allows($ability, $arguments);
    }

    // Whether every ability is granted.
    public function check(GateAbilities $abilities, T $arguments): bool {
        return C\every(
            self::abilityList($abilities),
            $ability ==> $this->inspect($ability, $arguments)->allowed(),
        );
    }

    public function any(GateAbilities $abilities, T $arguments): bool {
        return C\any(
            self::abilityList($abilities),
            $ability ==> $this->check($ability, $arguments),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function none(GateAbilities $abilities, T $arguments): bool {
        return !$this->any($abilities, $arguments);
    }

    public function authorize(string $ability, T $arguments): Response {
        return $this->inspect($ability, $arguments)->authorize();
    }

    public function inspect(string $ability, T $arguments): Response {
        try {
            $result = $this->raw($ability, $arguments);
            if ($result is Response) return $result;
            return $result === true
                ? Response::allow()
                : ($this->defaultDenialResponse ?? Response::deny());
        } catch (AuthorizationException $error) {
            return $error->toResponse();
        }
    }

    // The decision before it becomes a response: null when nothing decided.
    public function raw(string $ability, T $arguments): ?AuthorizationDecision {
        $user = $this->resolveUser();
        $result = $this->callBeforeCallbacks($user, $ability, $arguments) ??
            $this->callAuthCallback($user, $ability, $arguments);
        $result =
            $this->callAfterCallbacks($user, $ability, $arguments, $result);
        $this->dispatchGateEvaluatedEvent($user, $ability, $arguments, $result);
        return $result;
    }

    // Hack-only: the dispatcher GateEvaluated goes to, where Laravel resolves
    // the events Dispatcher from the gate's container.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setEventDispatcher(
        \Illuminate\Events\Dispatcher<Events\GateEvaluated<T>> $events,
    ): this {
        $this->events = $events;
        return $this;
    }

    // Dispatch a gate evaluation event.
    protected function dispatchGateEvaluatedEvent(
        ?string $user,
        string $ability,
        T $arguments,
        ?AuthorizationDecision $result,
    ): void {
        $events = $this->events;
        if ($events is null) return;
        \HH\Asio\join(
            $events->dispatch(
                new Events\GateEvaluated($user, $ability, $result, $arguments),
            ),
        );
    }

    protected function callAuthCallback(
        ?string $user,
        string $ability,
        T $arguments,
    ): ?AuthorizationDecision {
        $callback = $this->resolveAuthCallback($user, $ability, $arguments);
        return $callback($user, $arguments);
    }

    protected function callBeforeCallbacks(
        ?string $user,
        string $ability,
        T $arguments,
    ): ?AuthorizationDecision {
        foreach ($this->beforeCallbacks as $before) {
            $result = $before($user, $ability, $arguments);
            if ($result is nonnull) return $result;
        }
        return null;
    }

    protected function callAfterCallbacks(
        ?string $user,
        string $ability,
        T $arguments,
        ?AuthorizationDecision $result,
    ): ?AuthorizationDecision {
        foreach ($this->afterCallbacks as $after) {
            $afterResult = $after($user, $ability, $result, $arguments);
            $result ??= $afterResult;
        }
        return $result;
    }

    protected function resolveAuthCallback(
        ?string $user,
        string $ability,
        T $arguments,
    ): GateCallback<T> {
        $policy = $this->getPolicyFor(self::firstArgument($arguments));
        if ($policy is nonnull) {
            $callback = $this->resolvePolicyCallback(
                $user,
                $ability,
                $arguments,
                $policy,
            );
            if ($callback is nonnull) return $callback;
        }
        return $this->abilities[$ability] ?? (($_user, $_arguments) ==> null);
    }

    // The policy for an object's class or a class name: registered for the
    // class itself, then from the guess callback, then registered for a
    // parent class or interface.
    public function getPolicyFor(mixed $class): ?Policy<T> {
        if ($class is string) {
            $name = $class;
        } else if (\is_object($class)) {
            $name = \get_class($class);
        } else {
            return null;
        }
        $policy = $this->policies[$name] ??
            $this->resolvePolicy($this->getPolicyFromAttribute($class)) ??
            $this->guessPolicyName($name);
        if ($policy is nonnull) return $policy;
        foreach ($this->policies as $expected => $policy) {
            if (\is_subclass_of($name, $expected)) return $policy;
        }
        return
            $this->resolvePolicy($this->getPolicyFromAttribute($class, true));
    }

    // Get the policy class named by the class's UsePolicy attribute.
    // Laravel takes the class name; an object is reflected on directly.
    protected function getPolicyFromAttribute(
        mixed $class,
        bool $includeParents = false,
    ): ?string {
        if ($class is null || !\is_object($class)) return null;
        $reflection = new \ReflectionObject($class);
        while (true) {
            $attribute = $reflection->getAttributeClass(
                \Illuminate\Database\Eloquent\Attributes\UsePolicy::class,
            );
            if ($attribute is nonnull) return $attribute->class;
            $parent = $includeParents ? $reflection->getParentClass() : false;
            if (!($parent is \ReflectionClass)) return null;
            $reflection = $parent;
        }
    }

    // Build a policy class instance of the given type: the registered
    // policy instance of that class.
    public function resolvePolicy(?string $class): ?Policy<T> {
        if ($class is null) return null;
        foreach ($this->policies as $policy) {
            if (\get_class($policy) === $class) return $policy;
        }
        return null;
    }

    // Laravel derives Policies\{Class}Policy names and instantiates the
    // first class that exists; here only the guess callback can supply one.
    protected function guessPolicyName(string $class): ?Policy<T> {
        $guess = $this->guessPolicyNamesUsingCallback;
        return $guess is null ? null : $guess($class);
    }

    // The callback returns the policy for a class name, or null.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function guessPolicyNamesUsing(
        (function(string): ?Policy<T>) $callback,
    ): this {
        $this->guessPolicyNamesUsingCallback = $callback;
        return $this;
    }

    // Null when the policy has no method for the ability, so the defined
    // ability decides.
    protected function resolvePolicyCallback(
        ?string $user,
        string $ability,
        T $arguments,
        Policy<T> $policy,
    ): ?GateCallback<T> {
        $method = $this->formatAbilityToMethod($ability);
        if (
            !C\contains_key($policy->abilities(), $method) &&
            !C\contains_key($policy->guestAbilities(), $method)
        )
            return null;
        return ($_user, $_arguments) ==>
            $this->callPolicyBefore($policy, $user, $ability, $arguments) ??
            $this->callPolicyMethod($policy, $method, $user, $arguments);
    }

    protected function callPolicyBefore(
        Policy<T> $policy,
        ?string $user,
        string $ability,
        T $arguments,
    ): ?AuthorizationDecision {
        return $policy->before($user, $ability, $arguments);
    }

    protected function callPolicyMethod(
        Policy<T> $policy,
        string $method,
        ?string $user,
        T $arguments,
    ): ?AuthorizationDecision {
        $guest = $policy->guestAbilities()[$method] ?? null;
        if ($guest is nonnull) return $guest($user, $arguments);
        $callback = $policy->abilities()[$method] ?? null;
        if (
            $callback is null ||
            $user is null ||
            !$this->canBeCalledWithUser($user, $method, $policy)
        )
            return null;
        return $callback($user, $arguments);
    }

    protected function formatAbilityToMethod(string $ability): string {
        return Str\contains($ability, '-')
            ? Support\Str::camel($ability)
            : $ability;
    }

    // A copy of the gate bound to another identity, null for a guest.
    public function forUser(?string $user): Gate<T> {
        $gate = clone $this;
        $gate->userResolver = () ==> $user;
        return $gate;
    }

    protected function resolveUser(): ?string {
        $resolver = $this->userResolver;
        return $resolver();
    }

    public function abilities(): dict<string, GateCallback<T>> {
        return $this->abilities;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function policies(): dict<string, Policy<T>> {
        return $this->policies;
    }

    public function defaultDenialResponse(Response $response): this {
        $this->defaultDenialResponse = $response;
        return $this;
    }

    private static function forUsers(
        GateAbility<T> $callback,
    ): GateCallback<T> {
        return (?string $user, T $arguments) ==>
            $user is null ? null : $callback($user, $arguments);
    }

    private static function abilityList(GateAbilities $abilities): vec<string> {
        return $abilities is string ? vec[$abilities] : $abilities;
    }

    // Laravel's first argument: a vec's (or tuple's) first element, or the
    // arguments value itself.
    private static function firstArgument(mixed $arguments): mixed {
        return $arguments is vec<_> ? C\first($arguments) : $arguments;
    }
}
