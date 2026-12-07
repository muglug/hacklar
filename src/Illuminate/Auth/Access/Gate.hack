namespace Illuminate\Auth\Access;

use namespace HH\Lib\C;
use type Hacklar\HttpError;

type GateAbility<T> = (function(string, T): AuthorizationDecision);
// Runs before every ability check; a non-null decision ends the check.
type GateBeforeCallback<T> = (function(
    string,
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
case type GateCondition = bool | Response | (function(): AuthorizationDecision);

// The same typed policy can be used in route middleware, jobs, or services.
// Named abilities, as Laravel's Gate::define registers them, take the same
// resource type.
final class Gate<T> {
    private dict<string, GateAbility<T>> $abilities = dict[];
    private vec<GateBeforeCallback<T>> $beforeCallbacks = vec[];
    private vec<GateAfterCallback<T>> $afterCallbacks = vec[];
    private ?Response $defaultDenialResponse = null;

    public function __construct(
        private (function(string, T): AuthorizationDecision) $policy,
    ) {}

    public function define(string $ability, GateAbility<T> $callback): this {
        $this->abilities[$ability] = $callback;
        return $this;
    }

    public function has(string ...$abilities): bool {
        return C\every(
            $abilities,
            $ability ==> C\contains_key($this->abilities, $ability),
        );
    }

    public function abilities(): dict<string, GateAbility<T>> {
        return $this->abilities;
    }

    public function before(GateBeforeCallback<T> $callback): this {
        $this->beforeCallbacks[] = $callback;
        return $this;
    }

    public function after(GateAfterCallback<T> $callback): this {
        $this->afterCallbacks[] = $callback;
        return $this;
    }

    public function defaultDenialResponse(Response $response): this {
        $this->defaultDenialResponse = $response;
        return $this;
    }

    // Whether every named ability allows the identity on the resource.
    public function check(
        vec<string> $abilities,
        string $identity,
        T $resource,
    ): bool {
        return C\every(
            $abilities,
            $ability ==> $this->inspectAbility($ability, $identity, $resource)
                ->allowed(),
        );
    }

    public function any(
        vec<string> $abilities,
        string $identity,
        T $resource,
    ): bool {
        return C\any(
            $abilities,
            $ability ==> $this->inspectAbility($ability, $identity, $resource)
                ->allowed(),
        );
    }

    public function none(
        vec<string> $abilities,
        string $identity,
        T $resource,
    ): bool {
        return !$this->any($abilities, $identity, $resource);
    }

    public function inspectAbility(
        string $ability,
        string $identity,
        T $resource,
    ): Response {
        $result = $this->callBeforeCallbacks($identity, $ability, $resource) ??
            $this->callAuthCallback($identity, $ability, $resource);
        $result =
            $this->callAfterCallbacks($identity, $ability, $resource, $result);
        if ($result is null)
            return $this->defaultDenialResponse ?? Response::deny();
        return $this->toResponse($result);
    }

    protected function callBeforeCallbacks(
        string $user,
        string $ability,
        T $arguments,
    ): ?AuthorizationDecision {
        foreach ($this->beforeCallbacks as $before) {
            $result = $before($user, $ability, $arguments);
            if ($result is nonnull) return $result;
        }
        return null;
    }

    // The defined ability's decision, null when the ability is undefined.
    protected function callAuthCallback(
        string $user,
        string $ability,
        T $arguments,
    ): ?AuthorizationDecision {
        $callback = $this->abilities[$ability] ?? null;
        if ($callback is null) return null;
        try {
            return $callback($user, $arguments);
        } catch (AuthorizationException $error) {
            return $error->toResponse();
        }
    }

    protected function callAfterCallbacks(
        string $user,
        string $ability,
        T $arguments,
        ?AuthorizationDecision $result,
    ): ?AuthorizationDecision {
        foreach ($this->afterCallbacks as $after) {
            $answer = $after($user, $ability, $result, $arguments);
            $result ??= $answer;
        }
        return $result;
    }

    public function authorizeAbility(
        string $ability,
        string $identity,
        T $resource,
    ): Response {
        return $this->inspectAbility($ability, $identity, $resource)
            ->authorize();
    }

    // Authorizes on the spot: allowIf throws unless the condition allows,
    // denyIf throws when it does.
    public static function allowIf(
        GateCondition $condition,
        ?string $message = null,
        mixed $code = null,
    ): Response {
        return self::authorizeOnDemand($condition, $message, $code, true);
    }

    public static function denyIf(
        GateCondition $condition,
        ?string $message = null,
        mixed $code = null,
    ): Response {
        return self::authorizeOnDemand($condition, $message, $code, false);
    }

    protected static function authorizeOnDemand(
        GateCondition $condition,
        ?string $message,
        mixed $code,
        bool $allowWhenResponseIs,
    ): Response {
        $decision = $condition is Response || $condition is bool
            ? $condition
            : $condition();
        if ($decision is Response) return $decision->authorize();
        return (
            $decision === $allowWhenResponseIs
                ? Response::allow()
                : Response::deny($message, $code)
        )->authorize();
    }

    public function allow(
        ?string $message = null,
        mixed $code = null,
    ): Response {
        return Response::allow($message, $code);
    }

    public function deny(
        ?string $message = null,
        mixed $code = null,
    ): Response {
        return Response::deny($message, $code);
    }

    public function denyWithStatus(
        int $status,
        ?string $message = null,
        mixed $code = null,
    ): Response {
        return Response::denyWithStatus($status, $message, $code);
    }

    public function denyAsNotFound(
        ?string $message = null,
        mixed $code = null,
    ): Response {
        return Response::denyAsNotFound($message, $code);
    }

    public function allows(string $identity, T $resource): bool {
        return $this->inspect($identity, $resource)->allowed();
    }

    public function denies(string $identity, T $resource): bool {
        return $this->inspect($identity, $resource)->denied();
    }

    public function inspect(string $identity, T $resource): Response {
        return $this->toResponse($this->evaluate($identity, $resource));
    }

    public function authorize(string $identity, T $resource): Response {
        $decision = $this->evaluate($identity, $resource);
        if ($decision === false) throw new HttpError(403, 'Forbidden');
        return $this->toResponse($decision)->authorize();
    }

    public function raw(string $identity, T $resource): AuthorizationDecision {
        $policy = $this->policy;
        return $policy($identity, $resource);
    }

    private function evaluate(
        string $identity,
        T $resource,
    ): AuthorizationDecision {
        try {
            return $this->raw($identity, $resource);
        } catch (AuthorizationException $error) {
            return $error->toResponse();
        }
    }

    private function toResponse(AuthorizationDecision $decision): Response {
        if ($decision is Response) return $decision;
        return $decision ? Response::allow() : Response::deny('Forbidden');
    }
}
